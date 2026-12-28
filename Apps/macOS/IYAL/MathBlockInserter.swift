// FR-DOC-002 / AC-DOC-009: Insert > Math Block. Puts the selected lines between two `$$` lines (a display math block, as
// GitHub and most Markdown readers show it), or takes the two `$$` lines away when the selection is exactly such a
// block. On an empty line it makes an empty block with the caret on the line between the marks. Pure text in, one edit
// out (`FormatEdit`). Plain Markdown only.
//
// Nothing happens inside fenced code, Mermaid or front matter, on a line that is part of a quote or a table, inside a
// math block that began on an earlier line, or when the selection holds a `$$` line that is not the first and last one.
import Foundation

enum MathBlockInserter {
    private typealias F = MarkdownFormatter

    static func edit(in ns: NSString, selection: NSRange, lineBreak: String) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        guard let blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range) else { return nil }
        if AutomaticTextGuard.isEmptyFinalLineGuarded(ns, at: selected.range.location) { return nil }
        var lineStart = selected.range.location
        for line in selected.lines {
            if blocks.contains(lineStart) { return nil }
            let first = F.splitIndent(line.content).body.first
            if first == 0x3E || first == 0x7C { return nil }   // quote or table
            lineStart += line.content.count + line.ending.count
        }
        if isInsideOpenMathBlock(ns, before: selected.range.location) { return nil }

        let lines = selected.lines
        let filled = lines.indices.filter { !F.isEmptyOrBlank(lines[$0].content) }
        let fences = filled.filter { isFence(lines[$0].content) }
        let lastEnding = lines.last?.ending ?? []

        // A whole block selected: the two mark lines go away.
        if fences.count == 2, filled.first == fences[0], filled.last == fences[1] {
            let keptIndices = lines.indices.filter { $0 != fences[0] && $0 != fences[1] }
            var units: [UInt16] = []
            var lastKeptEnding = 0
            for index in keptIndices {
                // The text ends where the block did: when the last mark line had no line ending, the last kept line gets none.
                let ending = (index == keptIndices.last && lastEnding.isEmpty) ? [] : lines[index].ending
                units += lines[index].content + ending
                lastKeptEnding = ending.count
            }
            let replacement = String(decoding: units, as: UTF16.self)
            let selectedLength = max(0, replacement.utf16.count - lastKeptEnding)
            return FormatEdit(range: selected.range, replacement: replacement,
                              selection: NSRange(location: selected.range.location, length: selectedLength))
        }
        if !fences.isEmpty { return nil }
        // A blank line between the lines ends the math for GitHub, so the block would not show.
        if let first = filled.first, let last = filled.last,
           (first...last).contains(where: { F.isEmptyOrBlank(lines[$0].content) }) { return nil }

        let mark = "$$"
        let allBlank = filled.isEmpty
        let text = ns.substring(with: selected.range)
        let core = String(decoding: Array(text.utf16).dropLast(lastEnding.count), as: UTF16.self)
        let open = mark + lineBreak
        let replacement = allBlank
            ? open + lineBreak + mark + String(decoding: lastEnding, as: UTF16.self)
            : open + core + lineBreak + mark + String(decoding: lastEnding, as: UTF16.self)
        let contentLength = allBlank ? 0 : core.utf16.count
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location + open.utf16.count, length: contentLength))
    }

    private static func isFence(_ line: [UInt16]) -> Bool {
        var body = F.splitIndent(line).body
        while let last = body.last, F.isBlank(last) { body.removeLast() }
        return body == [0x24, 0x24]
    }

    /// True when a `$$` line before `position` (outside code and front matter) opened a block that no line has closed
    /// yet. A block opened by a line of `$$` alone is also closed by a line that ends in `$$` (`x = 1$$`). Also true when
    /// the text is too long to scan, so that nothing happens.
    private static func isInsideOpenMathBlock(_ ns: NSString, before position: Int) -> Bool {
        guard position > 0 else { return false }
        guard let skipped = AutomaticTextGuard.blockGuardedLineStarts(ns, in: NSRange(location: 0, length: position)) else { return true }
        var inside = false
        var lineStart = 0
        while lineStart < position {
            var end = 0
            var contentsEnd = 0
            ns.getLineStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: lineStart, length: 0))
            if !skipped.contains(lineStart) {
                let line = Array(ns.substring(with: NSRange(location: lineStart, length: contentsEnd - lineStart)).utf16)
                if isFence(line) { inside.toggle() } else if inside, endsWithMark(line) { inside = false }
            }
            if end <= lineStart { break }
            lineStart = end
        }
        return inside
    }

    private static func endsWithMark(_ line: [UInt16]) -> Bool {
        var body = line
        while let last = body.last, F.isBlank(last) { body.removeLast() }
        return body.count >= 2 && Array(body.suffix(2)) == [0x24, 0x24]
    }
}
