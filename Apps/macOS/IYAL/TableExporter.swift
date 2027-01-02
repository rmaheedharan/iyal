// R7-03 (FR-DOC-005, AC-DOC-004, AC-DOC-009): Edit > Copy Table as CSV and Copy Table as TSV. Reads the pipe table the caret is in and returns
// its rows as text for the pasteboard. The document is not changed. Pure text in, text out.
//
// Rules:
//   - The header row is the first row. The delimiter row (`| --- | :-: |`) is not exported.
//   - CSV: a cell with a comma, a quote or a line break is put in quotes and its quotes are doubled. Rows end with a line feed.
//   - TSV: tabs and line breaks inside a cell become one space. No quotes.
//   - `\|` in a cell becomes `|`, and `<br>` becomes a line break (CSV) or a space (TSV). Other Markdown in a cell is copied as typed.
//   - Rows with fewer cells than the widest row get empty cells, so every row has the same number of columns.
//   - nil when the caret is not in a table, or the table is in fenced code or front matter.
import Foundation

enum TableExportFormat: Sendable { case csv, tsv }

enum TableExporter {
    private typealias F = MarkdownFormatter

    static func export(in ns: NSString, caret: Int, as format: TableExportFormat) -> String? {
        guard let rows = tableRows(in: ns, caret: caret) else { return nil }
        let columns = rows.map(\.count).max() ?? 0
        guard columns > 0 else { return nil }
        let lines = rows.map { row -> String in
            let padded = row + [String](repeating: "", count: columns - row.count)
            switch format {
            case .csv: return padded.map(csvField).joined(separator: ",")
            case .tsv: return padded.map(tsvField).joined(separator: "\t")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Fields

    private static func plain(_ cell: String) -> String {
        var text = cell.replacingOccurrences(of: "\\|", with: "|")
        for tag in ["<br>", "<br/>", "<br />", "<BR>", "<BR/>"] { text = text.replacingOccurrences(of: tag, with: "\n") }
        return text
    }

    static func csvField(_ cell: String) -> String {
        let text = plain(cell)
        guard text.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func tsvField(_ cell: String) -> String {
        plain(cell).map { $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\r\n" ? " " : String($0) }.joined()
    }

    // MARK: Table

    /// The rows of the table at the caret without the delimiter row. nil outside a table.
    private static func tableRows(in ns: NSString, caret: Int) -> [[String]]? {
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
        guard lines.count >= 2 else { return nil }
        let delimiter = TableFormatter.cells(of: lines[1].content)
        guard !delimiter.isEmpty, delimiter.allSatisfy({ cell in cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" } }) else { return nil }
        guard !AutomaticTextGuard.isGuarded(ns, caret: range.location) else { return nil }
        return lines.enumerated().filter { $0.offset != 1 }.map { TableFormatter.cells(of: $0.element.content) }
    }

    private static func isCandidate(_ line: [UInt16]) -> Bool { line.contains(0x7C) && !F.isEmptyOrBlank(line) }
}
