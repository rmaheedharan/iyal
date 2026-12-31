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
        var range = selection
        // Front matter stays the first thing in the file: a caret inside it, or before it, puts the list right after it.
        let front = frontMatterEnd(ns)
        if range.location < front { range = NSRange(location: front, length: 0) }
        let beforeChar: unichar? = range.location > 0 ? ns.character(at: range.location - 1) : nil
        let atLineStart = beforeChar == nil || beforeChar == 0x0A || beforeChar == 0x0D
        let end = NSMaxRange(range)
        let nextChar: unichar? = end < ns.length ? ns.character(at: end) : nil
        // A line right after the list would read as part of its last item: keep one blank line between them.
        let needsBlankAfter = nextChar != nil && nextChar != 0x0A && nextChar != 0x0D
        let replacement = (atLineStart ? "" : "\n") + toc + (needsBlankAfter ? "\n" : "")
        let caret = range.location + (atLineStart ? 0 : 1) + (toc as NSString).length
        return FormatEdit(range: range, replacement: replacement, selection: NSRange(location: caret, length: 0))
    }

    /// The offset just after the front matter block (`---` ... `---` or `...` at the very top), or 0 when there is none.
    static func frontMatterEnd(_ ns: NSString) -> Int {
        guard ns.length >= 4 else { return 0 }
        let first = ns.lineRange(for: NSRange(location: 0, length: 0))
        guard ns.substring(with: first).trimmingCharacters(in: .whitespacesAndNewlines) == "---" else { return 0 }
        var position = NSMaxRange(first)
        while position < ns.length {
            let line = ns.lineRange(for: NSRange(location: position, length: 0))
            let text = ns.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
            position = NSMaxRange(line)
            if text == "---" || text == "..." { return position }
            if line.length == 0 { break }
        }
        return 0
    }
}
