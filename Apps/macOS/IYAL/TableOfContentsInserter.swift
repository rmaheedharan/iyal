// R5-03 (FR-DOC-006, AC-DOC-009, AC-DOC-011): Insert > Table of Contents. Types the contents list (`TableOfContentsBuilder`: levels 2 to 4,
// links as on GitHub and in the preview) at the caret as one edit. It is not live: the user inserts it again to refresh.
// A selection is replaced. If the caret is in the middle of a line, the list starts on a new line. Nothing in the document is
// changed anywhere else. No headings in range: no edit.
import Foundation

enum TableOfContentsInserter {
    static func edit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let toc = TableOfContentsBuilder.build(from: ns as String)
        guard !toc.isEmpty else { return nil }
        let atLineStart = selection.location == 0 || ns.character(at: selection.location - 1) == 0x0A || ns.character(at: selection.location - 1) == 0x0D
        let replacement = (atLineStart ? "" : "\n") + toc
        return FormatEdit(range: selection, replacement: replacement,
                          selection: NSRange(location: selection.location + replacement.utf16.count, length: 0))
    }
}
