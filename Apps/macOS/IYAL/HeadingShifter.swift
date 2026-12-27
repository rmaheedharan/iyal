// FR-DOC-002 / AC-DOC-009: Format > Promote Heading and Demote Heading. Moves every heading line in the selection one
// level up (`##` to `#`) or down (`#` to `##`). Other lines are not touched. Levels stay between 1 and 6. Pure text in,
// one edit out (`FormatEdit`). Nothing happens inside fenced code, Mermaid or front matter.
import Foundation

enum HeadingShifter {
    private typealias F = MarkdownFormatter

    /// `promote` moves toward level 1 (fewer marks). nil when no heading line in the selection can move.
    static func edit(in ns: NSString, selection: NSRange, promote: Bool) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        var lines = selected.lines
        var changed = false
        // Code and front matter are found in one pass over the text, not once per line.
        var blocks: Set<Int>?
        var scanned = false
        var lineStart = selected.range.location
        for index in lines.indices {
            // The offsets are those of the text before the edit, so the length is taken before the line changes.
            let lineLength = lines[index].content.count + lines[index].ending.count
            defer { lineStart += lineLength }
            guard let shifted = shift(lines[index].content, promote: promote) else { continue }
            if !scanned {
                blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range)
                scanned = true
            }
            guard let blocks, !blocks.contains(lineStart) else { continue }
            lines[index].content = shifted
            changed = true
        }
        guard changed else { return nil }
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let length = max(0, replacement.utf16.count - (lines.last?.ending.count ?? 0))
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location, length: length)).minimized(in: ns)
    }

    /// The line one level up or down, or nil when it is not a heading or is already at the end of the range.
    static func shift(_ line: [UInt16], promote: Bool) -> [UInt16]? {
        var p = 0
        while p < line.count, p < 3, line[p] == F.space { p += 1 }
        let markStart = p
        while p < line.count, line[p] == 0x23 { p += 1 }
        let level = p - markStart
        guard level >= 1, level <= 6, p == line.count || F.isBlank(line[p]) else { return nil }
        if promote {
            guard level > 1 else { return nil }
            return Array(line[..<markStart]) + Array(line[(markStart + 1)...])
        }
        guard level < 6 else { return nil }
        // An empty heading (`#` alone) gets the blank back after its marks, as typed.
        return Array(line[..<markStart]) + [0x23] + Array(line[markStart...])
    }
}
