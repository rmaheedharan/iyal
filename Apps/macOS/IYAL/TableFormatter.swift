// FR-DOC-002 / AC-DOC-009 (FR-DOC-005 source side): Format > Align Table. Lines up the columns of the pipe table the
// caret is in, so the Markdown source stays easy to read. Pure text in, one edit out (`FormatEdit`).
//
// A table is a header row, a delimiter row (`| --- | :-: |`) and body rows, in lines next to each other. Cells keep their
// text, their escaped pipes (`\|`) and their pipes inside code spans. Alignment marks (`:--`, `:-:`, `--:`) are kept.
// Rows with fewer cells get empty cells; rows with more cells make every row that wide (nothing is dropped). Widths count
// characters as the user sees them, with wide East Asian characters as two. The table's own line endings stay.
import Foundation

enum TableFormatter {
    private typealias F = MarkdownFormatter

    /// nil when the caret is not in a table, the table is already aligned, or it is in front matter or fenced code.
    static func alignEdit(in ns: NSString, caret: Int) -> FormatEdit? {
        guard caret >= 0, caret <= ns.length else { return nil }
        // The block of neighbouring lines that hold a pipe.
        let here = F.selectedLines(ns, NSRange(location: caret, length: 0))
        guard here.lines.count == 1, isCandidate(here.lines[0].content) else { return nil }
        var first = here.range
        var firstLines = here.lines
        while first.location > 0 {
            var at = first.location - 1             // the break that ends the line above
            if ns.character(at: at) == F.lf, at > 0, ns.character(at: at - 1) == F.cr { at -= 1 }
            let up = F.selectedLines(ns, NSRange(location: at, length: 0))
            guard up.lines.count == 1, isCandidate(up.lines[0].content) else { break }
            first = NSRange(location: up.range.location, length: first.length + up.range.length)
            firstLines = up.lines + firstLines
        }
        var end = first.location + first.length
        while end < ns.length {
            let down = F.selectedLines(ns, NSRange(location: end, length: 0))
            guard down.lines.count == 1, isCandidate(down.lines[0].content) else { break }
            firstLines += down.lines
            first = NSRange(location: first.location, length: first.length + down.range.length)
            end = first.location + first.length
        }
        let lines = firstLines
        guard lines.count >= 2, isDelimiterRow(cells(of: lines[1].content)) else { return nil }
        guard !AutomaticTextGuard.isGuarded(ns, caret: first.location) else { return nil }

        var rows = lines.map { cells(of: $0.content) }
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return nil }
        for index in rows.indices {
            while rows[index].count < columns { rows[index].append(index == 1 ? "---" : "") }
        }
        let aligns = rows[1].map(alignment)
        var widths = [Int](repeating: 3, count: columns)
        for (r, row) in rows.enumerated() where r != 1 {
            for (c, cell) in row.enumerated() { widths[c] = max(widths[c], displayWidth(cell)) }
        }
        let indent = String(decoding: lines[0].content.prefix { $0 == F.space }.prefix(3), as: UTF16.self)
        var out = ""
        for (r, row) in rows.enumerated() {
            var line = indent + "|"
            for c in 0..<columns {
                if r == 1 {
                    line += " " + delimiter(aligns[c], widths[c]) + " |"
                } else {
                    let cell = row[c]
                    let pad = String(repeating: " ", count: widths[c] - displayWidth(cell))
                    switch aligns[c] {
                    case .right: line += " " + pad + cell + " |"
                    case .center:
                        let left = String(repeating: " ", count: (widths[c] - displayWidth(cell)) / 2)
                        let right = String(repeating: " ", count: widths[c] - displayWidth(cell) - left.count)
                        line += " " + left + cell + right + " |"
                    default: line += " " + cell + pad + " |"
                    }
                }
            }
            out += line + String(decoding: lines[r].ending, as: UTF16.self)
        }
        let old = ns.substring(with: first)
        guard out != old else { return nil }
        let minimal = FormatEdit(range: first, replacement: out, selection: NSRange(location: caret, length: 0)).minimized(in: ns)
        // The caret goes to the end of its row's text: cell positions move when the padding changes.
        return FormatEdit(range: minimal.range, replacement: minimal.replacement,
                          selection: NSRange(location: newCaret(caret, first, lines, out), length: 0))
    }

    /// The caret moves to the end of its row's text.
    private static func newCaret(_ caret: Int, _ range: NSRange, _ lines: [F.Line], _ out: String) -> Int {
        var position = range.location
        var oldPosition = range.location
        let newLines = out.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }
        for (index, line) in lines.enumerated() {
            let oldLength = line.content.count + line.ending.count
            let rowLength = index < newLines.count ? newLines[index].utf16.count : 0
            if caret < oldPosition + oldLength || index == lines.count - 1 { return position + rowLength }
            oldPosition += oldLength
            position += rowLength + line.ending.count
        }
        return position
    }

    // MARK: Parsing

    private static func isCandidate(_ line: [UInt16]) -> Bool { line.contains(0x7C) && !F.isEmptyOrBlank(line) }

    /// The cells of a row, trimmed. A leading and a trailing pipe are not cells. `\|` and pipes in code spans stay.
    static func cells(of line: [UInt16]) -> [String] {
        var units = line
        while let last = units.last, F.isBlank(last) { units.removeLast() }
        var start = 0
        while start < units.count, F.isBlank(units[start]) { start += 1 }
        if start < units.count, units[start] == 0x7C { start += 1 }
        var parts: [[UInt16]] = [[]]
        var i = start
        var backticks = 0           // length of the open code span's fence, 0 outside
        while i < units.count {
            let u = units[i]
            if u == 0x5C, i + 1 < units.count {                   // an escape: keep both units
                parts[parts.count - 1] += [u, units[i + 1]]
                i += 2
                continue
            }
            if u == 0x60 {
                var run = 0
                while i + run < units.count, units[i + run] == 0x60 { run += 1 }
                if backticks == 0 { backticks = run } else if backticks == run { backticks = 0 }
                parts[parts.count - 1] += Array(units[i..<(i + run)])
                i += run
                continue
            }
            if u == 0x7C, backticks == 0 { parts.append([]) } else { parts[parts.count - 1].append(u) }
            i += 1
        }
        // A trailing pipe leaves an empty last part.
        if parts.count > 1, parts.last?.allSatisfy(F.isBlank) == true, units.last == 0x7C { parts.removeLast() }
        return parts.map { String(decoding: $0, as: UTF16.self).trimmingCharacters(in: .whitespaces) }
    }

    private enum Align { case none, left, center, right }

    private static func isDelimiterRow(_ cells: [String]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { cell in
            let body = cell.drop { $0 == ":" }.reversed().drop { $0 == ":" }
            return !body.isEmpty && body.allSatisfy { $0 == "-" } && cell.filter({ $0 == ":" }).count <= 2
        }
    }

    private static func alignment(_ cell: String) -> Align {
        switch (cell.hasPrefix(":"), cell.hasSuffix(":")) {
        case (true, true): return .center
        case (true, false): return .left
        case (false, true): return .right
        default: return .none
        }
    }

    private static func delimiter(_ align: Align, _ width: Int) -> String {
        switch align {
        case .center: return ":" + String(repeating: "-", count: width - 2) + ":"
        case .left: return ":" + String(repeating: "-", count: width - 1)
        case .right: return String(repeating: "-", count: width - 1) + ":"
        case .none: return String(repeating: "-", count: width)
        }
    }

    /// Characters as the user sees them; East Asian wide and fullwidth characters and emoji count two.
    static func displayWidth(_ text: String) -> Int {
        // Tamil syllables are one unit each (TAMIL-EDIT-1, `TamilText`); the clusters க்ஷ and ஸ்ரீ count as one.
        TamilText.units(text).reduce(0) { total, character in
            guard let scalar = character.unicodeScalars.first else { return total }
            let v = scalar.value
            let wide = (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v)
                || (0xF900...0xFAFF).contains(v) || (0xFE30...0xFE6F).contains(v) || (0xFF00...0xFF60).contains(v)
                || (0xFFE0...0xFFE6).contains(v) || (0x1F300...0x1FAFF).contains(v)
            return total + (wide ? 2 : 1)
        }
    }
}

// MARK: Insert Row

extension TableFormatter {
    /// Insert > Table Row Below: an empty row with the table's number of cells goes under the caret's row. On the header
    /// row or the delimiter row it goes under the delimiter row, so it is the first body row. The caret goes into the
    /// first cell of the new row. nil when the caret is not in a table row, or the table is in code or front matter.
    /// `lineBreak` is used when the row is the last line of the file and has no break of its own.
    static func insertRowEdit(in ns: NSString, caret: Int, lineBreak: String) -> FormatEdit? {
        typealias F = MarkdownFormatter
        guard caret >= 0, caret <= ns.length else { return nil }
        let here = F.selectedLines(ns, NSRange(location: caret, length: 0))
        guard here.lines.count == 1, isCandidate(here.lines[0].content) else { return nil }
        guard let blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: here.range),
              !blocks.contains(here.range.location) else { return nil }
        guard let second = delimiterRow(in: ns, above: here) else { return nil }
        var lines = here.lines
        var range = here.range
        // On the header or the delimiter row the new row goes under the delimiter row.
        if here.range.location <= second.range.location {
            lines = second.lines
            range = second.range
        }
        let rowCells = cells(of: second.lines[0].content)
        let columns = max(rowCells.count, 1)
        let indent = String(decoding: lines[0].content.prefix { $0 == F.space }.prefix(3), as: UTF16.self)
        let row = indent + "|" + String(repeating: "  |", count: columns)
        let ending = lines[0].ending
        let at = range.location + range.length
        if ending.isEmpty {
            // The last line of the file: the break goes in front of the new row.
            let text = lineBreak + row
            return FormatEdit(range: NSRange(location: at, length: 0), replacement: text,
                              selection: NSRange(location: at + lineBreak.utf16.count + indent.utf16.count + 2, length: 0))
        }
        let breakText = String(decoding: ending, as: UTF16.self)
        return FormatEdit(range: NSRange(location: at, length: 0), replacement: row + breakText,
                          selection: NSRange(location: at + indent.utf16.count + 2, length: 0))
    }
}

extension TableFormatter {
    /// The delimiter row of the table that holds `here` (one line): the table's header and delimiter rows are the first
    /// two lines of the block of pipe lines, so look up to the first line of the block and then down one line. nil when
    /// the block has no delimiter row, so it is not a table.
    fileprivate static func delimiterRow(in ns: NSString, above here: (range: NSRange, lines: [MarkdownFormatter.Line]))
        -> (range: NSRange, lines: [MarkdownFormatter.Line])? {
        typealias F = MarkdownFormatter
        var top = here
        while top.range.location > 0 {
            var at = top.range.location - 1
            if ns.character(at: at) == F.lf, at > 0, ns.character(at: at - 1) == F.cr { at -= 1 }
            let up = F.selectedLines(ns, NSRange(location: at, length: 0))
            guard up.lines.count == 1, isCandidate(up.lines[0].content) else { break }
            top = up
        }
        let afterTop = top.range.location + top.range.length
        guard afterTop < ns.length else { return nil }
        let second = F.selectedLines(ns, NSRange(location: afterTop, length: 0))
        guard second.lines.count == 1, isCandidate(second.lines[0].content),
              isDelimiterRow(cells(of: second.lines[0].content)) else { return nil }
        return second
    }

    /// Insert > Delete Table Row: takes away the caret's body row. The header row and the delimiter row stay (a table
    /// without them is not a table). The caret goes to the start of the row that moves up into the place, or to the end
    /// of the row above when the last row was deleted. nil when the caret is not in a body row of a table.
    static func deleteRowEdit(in ns: NSString, caret: Int) -> FormatEdit? {
        typealias F = MarkdownFormatter
        guard caret >= 0, caret <= ns.length else { return nil }
        let here = F.selectedLines(ns, NSRange(location: caret, length: 0))
        guard here.lines.count == 1, isCandidate(here.lines[0].content),
              let second = delimiterRow(in: ns, above: here),
              here.range.location > second.range.location,
              let blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: here.range),
              !blocks.contains(here.range.location) else { return nil }
        let end = here.range.location + here.range.length
        if !here.lines[0].ending.isEmpty {
            return FormatEdit(range: here.range, replacement: "", selection: NSRange(location: here.range.location, length: 0))
        }
        // The last line of the file has no break of its own: the break in front of it goes instead.
        var start = here.range.location
        if start > 0, ns.character(at: start - 1) == F.lf { start -= 1 }
        if start > 0, ns.character(at: start) == F.lf, ns.character(at: start - 1) == F.cr { start -= 1 }
        return FormatEdit(range: NSRange(location: start, length: end - start), replacement: "",
                          selection: NSRange(location: start, length: 0))
    }
}
