// FR-DOC-002 / AC-DOC-009: Edit > Toggle Comment (Cmd+/). Turns the selected lines into HTML comments (`<!-- text -->`),
// which Markdown readers hide, or takes the comment marks away again. Pure text in, one edit out (`FormatEdit`).
//
// Each non-blank line is commented on its own, after its indent, so list items and quotes keep their place. When every
// non-blank line is already a one-line comment, the marks are removed instead. Blank lines stay as they are. Nothing
// happens inside fenced code, Mermaid or front matter (the marks would be text there), or when a line holds `-->` or
// `--` (a comment cannot hold them), or a line is a comment that does not end on the same line.
import Foundation

enum CommentToggler {
    private typealias F = MarkdownFormatter

    private static let open = Array("<!--".utf16)
    private static let close = Array("-->".utf16)

    static func edit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        guard !AutomaticTextGuard.isGuarded(ns, caret: selected.range.location) else { return nil }
        var lines = selected.lines
        let filled = lines.indices.filter { !F.isEmptyOrBlank(lines[$0].content) }
        guard !filled.isEmpty else { return nil }

        let allCommented = filled.allSatisfy { uncomment(lines[$0].content) != nil }
        if allCommented {
            for index in filled { lines[index].content = uncomment(lines[index].content) ?? lines[index].content }
        } else {
            // A line that already holds a comment mark or a double dash cannot be wrapped safely.
            for index in filled where contains(lines[index].content, close) || contains(lines[index].content, open)
                || contains(lines[index].content, [0x2D, 0x2D]) { return nil }
            for index in filled {
                let (indent, body) = F.splitIndent(lines[index].content)
                var trimmed = body
                while let last = trimmed.last, F.isBlank(last) { trimmed.removeLast() }
                lines[index].content = indent + open + [F.space] + trimmed + [F.space] + close
            }
        }
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let endingLength = lines.last?.ending.count ?? 0
        let selectedLength = max(0, replacement.utf16.count - endingLength)
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location, length: selectedLength))
            .minimized(in: ns)
    }

    /// The line without its comment marks (and one blank inside each mark), or nil when it is not a one-line comment.
    static func uncomment(_ line: [UInt16]) -> [UInt16]? {
        let (indent, body) = F.splitIndent(line)
        var rest = body
        while let last = rest.last, F.isBlank(last) { rest.removeLast() }
        guard rest.count >= open.count + close.count,
              Array(rest.prefix(open.count)) == open, Array(rest.suffix(close.count)) == close else { return nil }
        var inner = Array(rest.dropFirst(open.count).dropLast(close.count))
        if contains(inner, close) || contains(inner, open) { return nil }   // two comments on one line: leave it
        if inner.first == F.space { inner.removeFirst() }
        if inner.last == F.space { inner.removeLast() }
        return indent + inner
    }

    private static func contains(_ units: [UInt16], _ needle: [UInt16]) -> Bool {
        guard needle.count <= units.count else { return false }
        for start in 0...(units.count - needle.count) where Array(units[start..<start + needle.count]) == needle { return true }
        return false
    }
}
