// R4-UI-4 (FR-DOC-002, AC-DOC-009): the HTML fragment for Copy as HTML. Pure: it turns Markdown text into HTML text and reads no file.
// The menu command that puts it on the pasteboard (next to the plain Markdown, which stays the main copy) is a follow-up.
//
// Rules:
//   - It uses the preview's own reader and the HTML exporter, so a copied fragment looks like an exported page's body.
//   - Raw HTML in the Markdown is not passed on: the exporter shows it as escaped text (`<script>` becomes `&lt;script&gt;`), and only
//     http, https and mailto addresses become links.
//   - It is a fragment (no `<html>`, no `<style>`, no script). Headings carry the anchor ids the preview gives them; the ids hold only
//     letters, digits, `-` and `_`.
//   - Nothing selected (or only blanks) gives nil, so nothing is put on the pasteboard.
import Foundation

enum CopyAsHTML {
    /// The most Markdown text that is converted (the same budget the preview and the export keep).
    static let maxUTF16 = 1_000_000

    static func fragment(from markdown: String) -> String? {
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, markdown.utf16.count <= maxUTF16 else { return nil }
        let blocks = MarkdownPreviewModel.document(from: markdown).blocks
        guard !blocks.isEmpty else { return nil }
        let html = PreviewHTML.body(for: blocks)
        return html.isEmpty ? nil : html
    }
}
