// Compatibility Notes sheet (Edit > Check Compatibility..., Option+Shift+Cmd+C): lists the constructs of the open
// document that IYAL keeps as they are but GitHub shows differently, and image paths that only work on this computer
// (FR-EXP-005 first part, Markdown profile section 7). Read only: it never changes the file.
import MarkdownParser
import SwiftUI

struct CompatibilityView: View {
    @Bindable var model: WorkspaceModel
    /// Moves the editor's caret to a UTF-16 offset of the open document.
    let reveal: (Int) -> Void
    @State private var notes: [CompatibilityNote]?
    @State private var chosen: CompatibilityNote.ID?
    private let bytes: [UInt8]

    init(model: WorkspaceModel, reveal: @escaping (Int) -> Void) {
        self.model = model
        self.reveal = reveal
        bytes = Array(model.text.utf8)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Compatibility Notes").font(.headline)
                Spacer()
                Button("Done") { model.compatibilityShown = false }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            if let notes {
                if notes.isEmpty {
                    Text("Nothing here looks different on GitHub").foregroundStyle(.secondary).frame(maxHeight: .infinity)
                } else {
                    List(notes, selection: $chosen) { n in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(n.snippet).lineLimit(1).truncationMode(.tail)
                            Text("line \(n.line) \u{2013} \(CompatibilityScanner.explanation(n.kind))").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(n) }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(n.snippet), line \(n.line), \(CompatibilityScanner.explanation(n.kind))")
                    }
                    .onKeyPress(.return) { open(notes.first { $0.id == chosen }); return .handled }
                }
            } else {
                Text("Looking\u{2026}").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            }
            Divider()
            Text(status).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(width: 580, height: 400)
        .onAppear { start() }
        .onExitCommand { model.compatibilityShown = false }
    }

    private var status: String {
        guard let notes else { return "" }
        return notes.isEmpty ? "" : "\(notes.count) note\(notes.count == 1 ? "" : "s"). IYAL keeps all of these as written; the file is not changed."
    }

    private func start() {
        let copy = bytes
        Task {
            let found = await Task.detached(priority: .userInitiated) { CompatibilityScanner.scan(copy) }.value
            notes = found
            chosen = found.first?.id
        }
    }

    private func open(_ n: CompatibilityNote?) {
        guard let n else { return }
        model.compatibilityShown = false
        reveal(Self.utf16Offset(ofByte: n.offset, in: bytes))
    }

    /// UTF-16 offset in the text for a byte offset in its UTF-8 form.
    static func utf16Offset(ofByte offset: Int, in bytes: [UInt8]) -> Int {
        String(decoding: bytes[0..<min(offset, bytes.count)], as: UTF8.self).utf16.count
    }
}
