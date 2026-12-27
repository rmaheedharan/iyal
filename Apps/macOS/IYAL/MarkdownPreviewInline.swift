// PREVIEW-1: inline Markdown of the preview pane as styled text (Apple Foundation; the block reader is in
// `MarkdownPreviewModel.swift` and is portable).
import Foundation

/// The place of the document that is shown, so relative links can be followed inside the open folder (FR-DOC-008).
struct PreviewLinkContext: Equatable, Sendable {
    let documentFolder: URL
    let workspaceRoot: URL

    init?(documentURL: URL?, workspaceRoot: URL?) {
        guard let documentURL, let workspaceRoot else { return nil }
        self.documentFolder = documentURL.deletingLastPathComponent()
        self.workspaceRoot = workspaceRoot
    }
}

enum PreviewInline {
    /// Only these link kinds stay clickable. Everything else is shown as plain text (nothing is opened by surprise).
    static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    /// Inline Markdown (bold, italic, code, links, strikethrough) as styled text. Never fails: the plain text is the
    /// fallback. Links to other schemes (`file:`, `javascript:`, custom schemes) lose their link.
    static func attributed(_ markdown: String, links: PreviewLinkContext? = nil) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        let shown = AutolinkLiterals.linking(EmojiShortcodes.replacing(in: markdown))  // PREVIEW-10, 11
        guard var result = try? AttributedString(markdown: shown, options: options) else {
            return AttributedString(shown)
        }
        for run in result.runs {
            guard let link = run.link else { continue }
            if let links {
                // Web links stay; a link to a file inside the open folder becomes a file link the pane opens itself.
                switch PreviewLinkTarget.resolve(link.relativeString, documentFolder: links.documentFolder,
                                                 workspaceRoot: links.workspaceRoot) {
                case .web(let url): result[run.range].link = url
                case .workspaceFile(let url): result[run.range].link = url
                case .anchor(let slug):
                    // The pane scrolls to the heading itself (see `PreviewAnchorURL`).
                    result[run.range].link = PreviewAnchorURL.make(slug)
                case .blocked: result[run.range].link = nil
                }
            } else if !allowedSchemes.contains((link.scheme ?? "").lowercased()) {
                result[run.range].link = nil
            }
        }
        return result
    }
}


/// The link of a `#section` reference inside the preview: `iyal-anchor://top/<slug>`. Only the preview pane reads it.
enum PreviewAnchorURL {
    static let scheme = "iyal-anchor"

    static func make(_ slug: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/")
        guard let encoded = slug.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "\(scheme)://top/\(encoded)")
    }

    /// The slug of such a link, or nil for any other URL.
    static func slug(of url: URL) -> String? {
        guard url.scheme == scheme else { return nil }
        let path = url.path.hasPrefix("/") ? String(url.path.dropFirst()) : url.path
        return path.removingPercentEncoding ?? path
    }
}
