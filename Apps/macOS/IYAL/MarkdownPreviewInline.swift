// PREVIEW-1: inline Markdown of the preview pane as styled text (Apple Foundation; the block reader is in
// `MarkdownPreviewModel.swift` and is portable).
import Foundation

enum PreviewInline {
    /// Only these link kinds stay clickable. Everything else is shown as plain text (nothing is opened by surprise).
    static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    /// Inline Markdown (bold, italic, code, links, strikethrough) as styled text. Never fails: the plain text is the
    /// fallback. Links to other schemes (`file:`, `javascript:`, custom schemes) lose their link.
    static func attributed(_ markdown: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        guard var result = try? AttributedString(markdown: markdown, options: options) else {
            return AttributedString(markdown)
        }
        for run in result.runs {
            if let link = run.link, !allowedSchemes.contains((link.scheme ?? "").lowercased()) {
                result[run.range].link = nil
            }
        }
        return result
    }
}

