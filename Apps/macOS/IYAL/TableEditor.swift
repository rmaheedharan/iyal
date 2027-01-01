// R6-07 (FR-DOC-002, AC-DOC-009): Insert > Table Column Right, Delete Table Column, and Format > Sort Table by Column
// (ascending or descending). They act on the pipe table the caret is in and work on the column the caret is in. Pure
// text in, one edit out (`FormatEdit`), built on `TableFormatter` (cell parsing and column alignment).
//
// Rules:
//   - Every command rewrites the whole table block as one edit, then lines the columns up (TableFormatter.alignEdit), so
//     the result is a neat table. Alignment marks of the delimiter row (`:--`, `:-:`, `--:`) are kept.
//   - Sort changes only the body rows. The header row and the delimiter row stay where they are. The sort is stable.
//     Cells that are both numbers sort as numbers (`2` before `10`); other cells sort by `localizedStandardCompare`.
//     Empty cells sort first when ascending.
//   - Delete Column does nothing on a table that has one column. Tables in code or front matter are never touched.
//   - nil means "no change" (not a table, already sorted, one column left); the caller beeps.
import Foundation

/// The table column commands of the Insert and Format menus.
enum TableColumnCommand { case insert, delete, sortAscending, sortDescending }

enum TableEditor {
    private typealias F = MarkdownFormatter

    private struct Block {
        var range: NSRange
        var lines: [F.Line]
        var row: Int          // the caret's row within the block
        var column: Int       // the caret's column
    }

    // MARK: Commands

    /// An empty column to the right of the caret's column.
    static func insertColumnEdit(in ns: NSString, caret: Int) -> FormatEdit? {
        guard let block = block(in: ns, caret: caret) else { return nil }
        var rows = padded(block)
        let at = min(block.column + 1, rows[0].count)
        for index in rows.indices { rows[index].insert(index == 1 ? "---" : "", at: at) }
        return finish(ns, block, rows, row: block.row)
    }

    /// Takes away the caret's column. nil when the table has only one column.
    static func deleteColumnEdit(in ns: NSString, caret: Int) -> FormatEdit? {
        guard let block = block(in: ns, caret: caret) else { return nil }
        var rows = padded(block)
        guard rows[0].count > 1 else { return nil }
        let at = min(block.column, rows[0].count - 1)
        for index in rows.indices { rows[index].remove(at: at) }
        return finish(ns, block, rows, row: block.row)
    }

    /// Sorts the body rows by the caret's column. nil when the rows are already in that order.
    static func sortEdit(in ns: NSString, caret: Int, descending: Bool) -> FormatEdit? {
        guard let block = block(in: ns, caret: caret) else { return nil }
        let rows = padded(block)
        guard rows.count > 3 else { return nil }
        let column = min(block.column, rows[0].count - 1)
        let body = Array(rows.indices.dropFirst(2))
        let sorted = body.enumerated().sorted { a, b in
            let order = compare(rows[a.element][column], rows[b.element][column])
            if order == .orderedSame { return a.offset < b.offset }            // stable
            return descending ? order == .orderedDescending : order == .orderedAscending
        }.map(\.element)
        guard sorted != body else { return nil }
        // Only the cells move; every row keeps its own line ending, so the last line keeps its (missing) break.
        var out = Array(rows.prefix(2))
        for index in sorted { out.append(rows[index]) }
        var caretRow = block.row
        if block.row >= 2, let position = sorted.firstIndex(of: block.row) { caretRow = position + 2 }
        return finish(ns, block, out, row: caretRow)
    }

    // MARK: Helpers

    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        if a.isEmpty || b.isEmpty { return a.isEmpty == b.isEmpty ? .orderedSame : (a.isEmpty ? .orderedAscending : .orderedDescending) }
        if isPlainNumber(a), isPlainNumber(b), let x = Double(a), let y = Double(b) { return x == y ? .orderedSame : (x < y ? .orderedAscending : .orderedDescending) }
        return a.localizedStandardCompare(b)
    }

    /// Only decimal numbers sort as numbers: `nan`, `inf`, `0x10` and `1_000` are text.
    static func isPlainNumber(_ cell: String) -> Bool {
        cell.range(of: #"^[+-]?(\d+(\.\d*)?|\.\d+)([eE][+-]?\d+)?$"#, options: .regularExpression) != nil
    }

    private static func padded(_ block: Block) -> [[String]] {
        var rows = block.lines.map { TableFormatter.cells(of: $0.content) }
        let columns = rows.map(\.count).max() ?? 1
        for index in rows.indices { while rows[index].count < columns { rows[index].append(index == 1 ? "---" : "") } }
        return rows
    }

    /// The table that holds the caret: a header row, a delimiter row and body rows. nil outside tables, in code or front matter.
    private static func block(in ns: NSString, caret: Int) -> Block? {
        guard caret >= 0, caret <= ns.length else { return nil }
        let here = F.selectedLines(ns, NSRange(location: caret, length: 0))
        guard here.lines.count == 1, isCandidate(here.lines[0].content) else { return nil }
        var range = here.range
        var lines = here.lines
        while range.location > 0 {
            var at = range.location - 1
            if ns.character(at: at) == F.lf, at > 0, ns.character(at: at - 1) == F.cr { at -= 1 }
            let up = F.selectedLines(ns, NSRange(location: at, length: 0))
            guard up.lines.count == 1, isCandidate(up.lines[0].content) else { break }
            range = NSRange(location: up.range.location, length: range.length + up.range.length)
            lines = up.lines + lines
        }
        var end = NSMaxRange(range)
        while end < ns.length {
            let down = F.selectedLines(ns, NSRange(location: end, length: 0))
            guard down.lines.count == 1, isCandidate(down.lines[0].content) else { break }
            lines += down.lines
            range = NSRange(location: range.location, length: range.length + down.range.length)
            end = NSMaxRange(range)
        }
        guard lines.count >= 2, isDelimiter(TableFormatter.cells(of: lines[1].content)) else { return nil }
        guard !AutomaticTextGuard.isGuarded(ns, caret: range.location) else { return nil }
        // The caret's row, and the column: the number of cell separators before the caret.
        var row = 0
        var position = range.location
        for (index, line) in lines.enumerated() {
            let length = line.content.count + line.ending.count
            if caret < position + length || index == lines.count - 1 { row = index; break }
            position += length
        }
        let column = columnIndex(lines[row].content, offset: max(0, min(caret - position, lines[row].content.count)))
        return Block(range: range, lines: lines, row: row, column: column)
    }

    private static func isCandidate(_ line: [UInt16]) -> Bool { line.contains(0x7C) && !F.isEmptyOrBlank(line) }

    private static func isDelimiter(_ cells: [String]) -> Bool {
        !cells.isEmpty && cells.allSatisfy { cell in
            let t = cell.trimmingCharacters(in: .whitespaces)
            return t.contains("-") && t.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }

    /// Which cell the offset is in: count the separator pipes before it (not escaped, not in a code span, not the leading one).
    private static func columnIndex(_ units: [UInt16], offset: Int) -> Int {
        var start = 0
        while start < units.count, F.isBlank(units[start]) { start += 1 }
        if start < units.count, units[start] == 0x7C { start += 1 }
        var column = 0
        var i = start
        var backticks = 0
        while i < min(offset, units.count) {
            let u = units[i]
            if u == 0x5C { i += 2; continue }
            if u == 0x60 {
                var run = 0
                while i + run < units.count, units[i + run] == 0x60 { run += 1 }
                if backticks == 0 { backticks = run } else if backticks == run { backticks = 0 }
                i += run
                continue
            }
            if u == 0x7C, backticks == 0 { column += 1 }
            i += 1
        }
        return column
    }

    /// Builds the new table text, lines the columns up, and returns it as one edit with the caret at the end of `row`.
    private static func finish(_ ns: NSString, _ block: Block, _ rows: [[String]], row: Int) -> FormatEdit? {
        let indent = String(decoding: block.lines[0].content.prefix { $0 == F.space }.prefix(3), as: UTF16.self)
        var out = ""
        var rowEnds: [Int] = []
        for (r, cells) in rows.enumerated() {
            out += indent + "| " + cells.joined(separator: " | ") + " |"
            rowEnds.append(out.utf16.count)
            out += String(decoding: block.lines[r].ending, as: UTF16.self)
        }
        // Line the columns up by running the aligner on the new document.
        let before = ns.substring(to: block.range.location)
        let after = ns.substring(from: NSMaxRange(block.range))
        var document = before + out + after
        var caret = block.range.location + rowEnds[min(row, rowEnds.count - 1)]
        if let align = TableFormatter.alignEdit(in: document as NSString, caret: caret) {
            document = (document as NSString).replacingCharacters(in: align.range, with: align.replacement)
            caret = align.selection.location
        }
        let tail = after.utf16.count
        let newLength = document.utf16.count - block.range.location - tail
        guard newLength >= 0 else { return nil }
        let replacement = (document as NSString).substring(with: NSRange(location: block.range.location, length: newLength))
        guard replacement != ns.substring(with: block.range) else { return nil }
        return FormatEdit(range: block.range, replacement: replacement, selection: NSRange(location: caret, length: 0))
            .minimized(in: ns)
    }
}
