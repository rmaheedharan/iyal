// FR-DOC-002 / AC-DOC-009: line commands (Format > Lines): Move Line Up, Move Line Down, Duplicate Line, Delete Line.
// They act on the whole lines the selection touches. Pure text in, one edit out (`FormatEdit`); the editor applies it as
// an ordinary typed change. Line endings stay where they are: moving a line never gives the last line of the file an
// ending it did not have, and never takes one away. Nothing is rewritten outside the lines involved.
import Foundation

enum LineCommand: Equatable, Sendable {
    case moveUp, moveDown, duplicate, delete

    var undoTitle: String {
        switch self {
        case .moveUp: return "Move Line Up"
        case .moveDown: return "Move Line Down"
        case .duplicate: return "Duplicate Line"
        case .delete: return "Delete Line"
        }
    }
}

enum LineEditor {
    private typealias F = MarkdownFormatter

    /// nil when the command cannot apply (first line up, last line down, a bad selection).
    static func edit(_ command: LineCommand, in ns: NSString, selection: NSRange, lineBreak lb: String) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        let range = selected.range
        let lines = selected.lines
        func text(_ l: [F.Line]) -> String { String(decoding: l.flatMap { $0.content + $0.ending }, as: UTF16.self) }

        switch command {
        case .duplicate:
            var block = lines
            if let last = block.last, last.ending.isEmpty {
                // The last line of the file has no ending: the original gets one, the copy keeps none. Cut by UTF-16
                // units, not Characters (a CRLF is one Character; Vignesh PR 141, 2).
                block[block.count - 1] = F.Line(content: last.content, ending: Array(lb.utf16))
                let units = block.flatMap { $0.content + $0.ending }
                let body = String(decoding: units, as: UTF16.self)
                let dup = String(decoding: units.dropLast(lb.utf16.count), as: UTF16.self)
                return FormatEdit(range: range, replacement: body + dup,
                                  selection: NSRange(location: selection.location + body.utf16.count, length: selection.length))
                    .minimized(in: ns)
            }
            let once = text(block)
            return FormatEdit(range: range, replacement: once + once,
                              selection: NSRange(location: selection.location + once.utf16.count, length: selection.length))
                .minimized(in: ns)

        case .delete:
            var from = range.location
            var length = range.length
            // The last line of the file has no ending: take the break in front of it instead, so no empty line stays.
            if lines.last?.ending.isEmpty == true, from > 0 {
                var back = from - 1
                if ns.character(at: back) == F.lf, back > 0, ns.character(at: back - 1) == F.cr { back -= 1 }
                length += from - back
                from = back
            }
            return FormatEdit(range: NSRange(location: from, length: length), replacement: "",
                              selection: NSRange(location: from, length: 0)).minimized(in: ns)

        case .moveUp:
            guard range.location > 0 else { return nil }
            let prev = F.selectedLines(ns, NSRange(location: range.location - 1, length: 0))
            return swap(first: prev, second: (range, lines), ns: ns, selection: selection, movedUp: true)

        case .moveDown:
            let end = range.location + range.length
            guard end < ns.length else { return nil }
            let next = F.selectedLines(ns, NSRange(location: end, length: 0))
            return swap(first: (range, lines), second: next, ns: ns, selection: selection, movedUp: false)
        }
    }

    /// Puts `second` in front of `first`. The break after each line stays at its place, so the end of the file keeps
    /// its own state. `movedUp` says which of the two the selection belongs to.
    private static func swap(first: (range: NSRange, lines: [F.Line]), second: (range: NSRange, lines: [F.Line]),
                             ns: NSString, selection: NSRange, movedUp: Bool) -> FormatEdit? {
        let combined = first.lines + second.lines
        let order = second.lines + first.lines
        var rebuilt: [F.Line] = []
        for (index, line) in order.enumerated() { rebuilt.append(F.Line(content: line.content, ending: combined[index].ending)) }
        let replacement = String(decoding: rebuilt.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let range = NSRange(location: first.range.location, length: first.range.length + second.range.length)
        // The moved lines now start where the other block started.
        // Where the moved lines start now, against where they started.
        let shift = movedUp ? -first.range.length
            : rebuilt.prefix(second.lines.count).reduce(0) { $0 + $1.content.count + $1.ending.count }
        let newSelection = NSRange(location: max(0, selection.location + shift), length: selection.length)
        return FormatEdit(range: range, replacement: replacement, selection: newSelection).minimized(in: ns)
    }
}
