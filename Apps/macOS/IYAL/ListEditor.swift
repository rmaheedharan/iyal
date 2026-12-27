// FR-DOC-002 / AC-DOC-009: smart Return and Tab in lists and quotes.
//   - Return at the end of a list item starts the next item (same bullet, next number, a new empty task box) and
//     Return in a quote starts another quote line. Return on an empty item ends the list (the marker goes away).
//   - Tab and Shift+Tab on list lines indent and outdent them by the width of the marker.
//
// Pure text in, one edit out (`FormatEdit`); the editor applies it as an ordinary typed change, so undo, the Edited
// mark and autosave see it like typing. It reads text only and never rewrites other lines: later numbers are not
// renumbered (the Markdown reader numbers them anyway). Nothing happens inside front matter or fenced code, or while
// an input method composes (the editor checks that), and Opt+Return always gives a plain line break.
import Foundation

enum ListEditor {
    /// The marker of a list item.
    enum Marker: Equatable {
        case bullet(UInt16)
        case number(Int, delimiter: UInt16)
    }

    /// The start of a list or quote line: what stands in front of the text.
    struct Prefix: Equatable {
        /// Indent and quote marks in front of the list marker, as written. Ends where the marker starts.
        var leadEnd: Int
        /// Where the blanks in front of the marker start (after the quote marks, if any).
        var indentStart = 0
        var marker: Marker?
        /// True when a task box (`[ ]`, `[x]`) follows the marker.
        var task: Bool
        /// Where the text starts (after the marker, the blanks and a task box; after `> ` for a quote).
        var textStart: Int
        /// Width of the marker and the blank after it (the indent step of a nested item).
        var markerWidth: Int
        var hasQuote: Bool
    }

    private typealias F = MarkdownFormatter

    /// Reads the start of one line. nil for a line that is neither a list item nor a quote.
    static func parse(_ line: [UInt16]) -> Prefix? {
        var p = 0
        var hasQuote = false
        var quoteEnd = 0
        while p < line.count {
            while p < line.count, F.isBlank(line[p]) { p += 1 }
            if p < line.count, line[p] == 0x3E {
                hasQuote = true
                p += 1
                if p < line.count, line[p] == F.space { p += 1 }
                quoteEnd = p
            } else {
                break
            }
        }
        // `p` is now past the quote marks. The indent in front of a marker belongs to the lead.
        let indentStart = quoteEnd
        var leadEnd = p
        while leadEnd < line.count, F.isBlank(line[leadEnd]) { leadEnd += 1 }
        var q = leadEnd
        var marker: Marker?
        var width = 0
        if q < line.count, line[q] == 0x2D || line[q] == 0x2A || line[q] == 0x2B,
           q + 1 < line.count, F.isBlank(line[q + 1]),
           !isRule(line[q...]) {
            marker = .bullet(line[q])
            q += 1
            width = 2
        } else {
            var digits = 0
            var value = 0
            while q + digits < line.count, line[q + digits] >= 0x30, line[q + digits] <= 0x39, digits < 9 {
                value = value * 10 + Int(line[q + digits] - 0x30)
                digits += 1
            }
            if digits > 0, q + digits + 1 < line.count, line[q + digits] == 0x2E || line[q + digits] == 0x29,
               F.isBlank(line[q + digits + 1]) {
                marker = .number(value, delimiter: line[q + digits])
                q += digits + 1
                width = digits + 2
            }
        }
        guard marker != nil else {
            return hasQuote ? Prefix(leadEnd: p, indentStart: quoteEnd, marker: nil, task: false, textStart: p, markerWidth: 0, hasQuote: true) : nil
        }
        while q < line.count, F.isBlank(line[q]) { q += 1 }
        var task = false
        if q + 2 < line.count, line[q] == 0x5B, line[q + 1] == F.space || line[q + 1] == 0x78 || line[q + 1] == 0x58,
           line[q + 2] == 0x5D, q + 3 == line.count || F.isBlank(line[q + 3]) {
            task = true
            q += 3
            while q < line.count, F.isBlank(line[q]) { q += 1 }
        }
        return Prefix(leadEnd: leadEnd, indentStart: indentStart, marker: marker, task: task, textStart: q, markerWidth: width, hasQuote: hasQuote)
    }

    /// A line of three or more of the same mark (`-`, `*` or `_`) with blanks between is a horizontal rule, not a list item.
    private static func isRule(_ rest: ArraySlice<UInt16>) -> Bool {
        guard let mark = rest.first, mark == 0x2D || mark == 0x2A else { return false }
        var count = 0
        for u in rest {
            if u == mark { count += 1 } else if !F.isBlank(u) { return false }
        }
        return count >= 3
    }

    private static func text(_ units: ArraySlice<UInt16>) -> String { String(decoding: units, as: UTF16.self) }

    // MARK: Return

    /// The edit for Return with the caret at `caret` (no selection), or nil when the editor should insert a plain line
    /// break: not on a list or quote line, the caret in front of the text, or the place is front matter or code.
    static func returnEdit(in ns: NSString, caret: Int, lineBreak: String) -> FormatEdit? {
        guard caret >= 0, caret <= ns.length else { return nil }
        var start = caret
        while start > 0, !F.isBreak(ns.character(at: start - 1)) { start -= 1 }
        var end = caret
        while end < ns.length, !F.isBreak(ns.character(at: end)) { end += 1 }
        var units = [UInt16](repeating: 0, count: end - start)
        if end > start { ns.getCharacters(&units, range: NSRange(location: start, length: end - start)) }
        guard let prefix = parse(units), caret - start >= prefix.textStart else { return nil }
        guard !AutomaticTextGuard.isGuarded(ns, caret: caret) else { return nil }

        // An item or quote line with no text, caret at its end: Return ends the list or the quote.
        if caret == end, F.isEmptyOrBlank(Array(units[prefix.textStart...])) {
            let from = prefix.marker != nil && prefix.hasQuote ? prefix.leadEnd : 0
            return FormatEdit(range: NSRange(location: start + from, length: units.count - from), replacement: "",
                              selection: NSRange(location: start + from, length: 0)).minimized(in: ns)
        }

        var next = units[..<prefix.leadEnd]
        var marker = ""
        switch prefix.marker {
        case .bullet(let c)?: marker = String(UnicodeScalar(c)!) + " "
        case .number(let n, let d)?: marker = "\(n + 1)\(String(UnicodeScalar(d)!)) "
        case nil: break
        }
        if prefix.hasQuote && prefix.marker == nil {
            next = units[..<prefix.textStart]   // `> ` or `>` as the user wrote it
        }
        if prefix.task { marker += "[ ] " }
        let insert = lineBreak + text(next) + marker
        return FormatEdit(range: NSRange(location: caret, length: 0), replacement: insert,
                          selection: NSRange(location: caret + insert.utf16.count, length: 0))
    }

    // MARK: Tab

    /// Indents or outdents the list items in the selection. nil when no line of the selection is a list item (or
    /// there is nothing to outdent), so the editor does its normal Tab.
    static func indentEdit(in ns: NSString, selection: NSRange, outdent: Bool) -> FormatEdit? {
        guard selection.location >= 0, selection.length >= 0, selection.location + selection.length <= ns.length else { return nil }
        if selection.length == 0, AutomaticTextGuard.isGuarded(ns, caret: selection.location) { return nil }
        let selected = F.selectedLines(ns, selection)
        var lines = selected.lines
        var delta = 0          // change of length of the line the caret is in (single line only)
        var origLeadEnd = 0
        var changed = false
        for index in lines.indices {
            let content = lines[index].content
            guard let prefix = parse(content), prefix.marker != nil else { continue }
            origLeadEnd = prefix.leadEnd
            if outdent {
                // The blanks just before the marker (after any quote marks), up to one marker width.
                var from = prefix.leadEnd
                while from > prefix.indentStart, F.isBlank(content[from - 1]) { from -= 1 }
                let blanks = prefix.leadEnd - from
                let remove = min(blanks, prefix.markerWidth)
                guard remove > 0 else { continue }
                lines[index].content = Array(content[..<(prefix.leadEnd - remove)]) + Array(content[prefix.leadEnd...])
                delta = -remove
            } else {
                let spaces = [UInt16](repeating: F.space, count: prefix.markerWidth)
                lines[index].content = Array(content[..<prefix.leadEnd]) + spaces + Array(content[prefix.leadEnd...])
                delta = prefix.markerWidth
            }
            changed = true
        }
        guard changed else { return nil }
        let replacement = lines.map { text(($0.content + $0.ending)[...]) }.joined()
        let range = selected.range
        let newSelection: NSRange
        if lines.count == 1 {
            let column = selection.location - range.location
            let moved = column >= origLeadEnd ? column + delta : min(column, origLeadEnd + delta)
            newSelection = NSRange(location: range.location + max(moved, 0), length: selection.length)
        } else {
            newSelection = NSRange(location: range.location,
                                   length: replacement.utf16.count - (lines.last?.ending.count ?? 0))
        }
        return FormatEdit(range: range, replacement: replacement, selection: newSelection).minimized(in: ns)
    }

    // MARK: Task boxes

    /// Toggles the task boxes of the list items in the selection. List items without a box get one (`[ ]`). When some
    /// box is open, every box gets checked; when all are checked, every box is cleared. nil when no line is a list item.
    static func taskEdit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard selection.location >= 0, selection.length >= 0, selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        var lines = selected.lines
        let items = lines.indices.compactMap { index -> (Int, Prefix)? in
            guard let prefix = parse(lines[index].content), prefix.marker != nil else { return nil }
            return (index, prefix)
        }
        guard !items.isEmpty else { return nil }
        func boxIndex(_ line: [UInt16], _ prefix: Prefix) -> Int {
            var p = prefix.leadEnd + prefix.markerWidth - 1
            while p < line.count, F.isBlank(line[p]) { p += 1 }
            return p
        }
        let boxed = items.filter { $0.1.task }
        let anyOpen = boxed.contains { lines[$0.0].content[boxIndex(lines[$0.0].content, $0.1) + 1] == F.space }
        let check = boxed.isEmpty ? false : anyOpen
        for (index, prefix) in items {
            var content = lines[index].content
            let at = boxIndex(content, prefix)
            let mark: UInt16 = check ? 0x78 : F.space
            if prefix.task {
                content[at + 1] = mark
            } else {
                content.insert(contentsOf: [0x5B, mark, 0x5D, F.space], at: at)
            }
            lines[index].content = content
        }
        let replacement = lines.map { text(($0.content + $0.ending)[...]) }.joined()
        let delta = replacement.utf16.count - selected.range.length
        let newSelection = selection.length == 0
            ? NSRange(location: selection.location + (items.first?.1.task == true ? 0 : max(delta, 0)), length: 0)
            : NSRange(location: selection.location, length: selection.length + delta)
        return FormatEdit(range: selected.range, replacement: replacement, selection: newSelection).minimized(in: ns)
    }
}
