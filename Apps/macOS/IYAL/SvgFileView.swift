// R5-17 (FR-PREVIEW-006, SVG-ALLOW-001): shows an `.svg` file picked in the sidebar. The picture is drawn from the
// allow-listed safe copy only; the file on disk is never changed. Reading and checking is pure Foundation (`SvgFileLoader`).
import Foundation
import SwiftUI
import AppKit

enum SvgFileLoader {
    /// Files over this size are not read at all (the sanitizer has its own limits on top).
    static let maxFileBytes = SvgSanitizer.maxBytes

    enum Outcome: Equatable, Sendable {
        case picture(safeSvg: String, caption: String?)
        case note(String)
    }

    /// `data` is what was read from the file (at most `maxFileBytes + 1` bytes, so a bigger file can be told apart).
    static func check(_ data: Data) -> Outcome {
        guard data.count <= maxFileBytes else { return .note("This SVG is too big to show.") }
        guard let text = String(data: data, encoding: .utf8) else { return .note("This SVG can\u{2019}t be read.") }
        let result = SvgSanitizer.sanitize(text)
        guard let safe = result.svg else { return .note(SvgSanitizer.refusalText(result.refusal ?? .notSVG)) }
        return .picture(safeSvg: safe, caption: SvgSanitizer.caption(for: result))
    }

    static func load(_ url: URL) -> Outcome {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .note("This SVG can\u{2019}t be read.") }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: maxFileBytes + 1)) ?? nil
        guard let data else { return .note("This SVG can\u{2019}t be read.") }
        return check(data)
    }

    static func isSvg(_ url: URL) -> Bool { url.pathExtension.lowercased() == "svg" }
}

struct SvgFileView: View {
    let url: URL
    @State private var outcome: SvgFileLoader.Outcome?

    var body: some View {
        Group {
            switch outcome {
            case .none:
                ProgressView().controlSize(.small)
            case .note(let text):
                ContentUnavailableView(url.lastPathComponent, systemImage: "photo", description: Text(text))
            case .picture(let safe, let caption):
                VStack(spacing: 8) {
                    if let picture = NSImage(data: Data(safe.utf8)), picture.size.width > 0, picture.size.height > 0 {
                        Image(nsImage: picture)
                            .resizable()
                            .scaledToFit()
                            .padding()
                            .accessibilityLabel(url.lastPathComponent)
                    } else {
                        ContentUnavailableView(url.lastPathComponent, systemImage: "photo",
                                               description: Text("This SVG can\u{2019}t be shown."))
                    }
                    if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).padding(.bottom, 8) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            outcome = nil
            let target = url
            outcome = await Task.detached(priority: .userInitiated) { SvgFileLoader.load(target) }.value
        }
    }
}
