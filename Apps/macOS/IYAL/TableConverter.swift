// FR-DOC-002 / AC-DOC-009: Insert > Convert Selection to Table. Turns the selected lines of tab-separated or
// comma-separated text (a paste from a spreadsheet or a CSV file) into a Markdown pipe table: the first line is the
// header, a delimiter row follows, and the columns are lined up (TableFormatter). Pure text in, one edit out.
//
// Tabs win when any selected line has one. Otherwise commas separate cells, and a cell in double quotes may hold commas
// and `""` for a quote. Blank lines are skipped. Pipes in a cell are escaped. Nothing happens inside fenced code,
// Mermaid or front matter, for text without a separator, or for more than `maxRows` lines.
import Foundation

enum TableConverter {
    private typealias F = MarkdownFormatter

    static let maxRows = 5_000

    static func edit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length, selection.length > 0 else { return nil }
        let selected = F.selectedLines(ns, selection)
        guard selected.lines.count <= maxRows else { return nil }
        guard let blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range) else { return nil }
        var lineStart = selected.range.location
        for line in selected.lines {
            if !F.isEmptyOrBlank(line.content), blocks.contains(lineStart) { return nil }
            lineStart += line.content.count + line.ending.count
        }
        let texts = selected.lines.map { String(decoding: $0.content, as: UTF16.self) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !texts.isEmpty else { return nil }
        let useTabs = texts.contains { $0.contains("\t") }
        let separator: Character = useTabs ? "\t" : ","
        guard texts.contains(where: { $0.contains(separator) }) else { return nil }

        var rows = texts.map { split($0, separator: separator) }
        let columns = rows.map(\.count).max() ?? 0
        for index in rows.indices { while rows[index].count < columns { rows[index].append("") } }
        let lb = String(decoding: selected.lines.first(where: { !$0.ending.isEmpty })?.ending ?? [F.lf], as: UTF16.self)
        func row(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        var lines = [row(rows[0]), row(Array(repeating: "---", count: columns))]
        lines += rows.dropFirst().map(row)
        var table = lines.joined(separator: lb)
        table += String(decoding: selected.lines.last?.ending ?? [], as: UTF16.self)

        // Line the columns up with the same code as Align Table.
        let temp = table as NSString
        if let aligned = TableFormatter.alignEdit(in: temp, caret: 0) {
            table = temp.replacingCharacters(in: aligned.range, with: aligned.replacement)
        }
        let endingLength = selected.lines.last?.ending.count ?? 0
        return FormatEdit(range: selected.range, replacement: table,
                          selection: NSRange(location: selected.range.location,
                                             length: max(0, table.utf16.count - endingLength))).minimized(in: ns)
    }

    /// One line into cells. Cells are trimmed and their pipes escaped.
    static func split(_ line: String, separator: Character) -> [String] {
        var cells: [String] = []
        var current = ""
        var quoted = false
        var wasQuoted = false
        var chars = Array(line)[...]
        while let c = chars.popFirst() {
            if quoted {
                if c == "\"" {
                    if chars.first == "\"" { current.append("\""); chars = chars.dropFirst() } else {
                        quoted = false
                        // Blanks between the closing quote and the next separator are not part of the cell.
                        while let next = chars.first, next == " " || next == "\t" { chars = chars.dropFirst() }
                    }
                } else { current.append(c) }
            } else if c == "\"" && separator == "," && current.trimmingCharacters(in: .whitespaces).isEmpty {
                quoted = true
                wasQuoted = true
                current = ""
            } else if c == separator {
                cells.append(finish(current, wasQuoted))
                current = ""
                wasQuoted = false
            } else {
                current.append(c)
            }
        }
        cells.append(finish(current, wasQuoted))
        return cells
    }

    private static func finish(_ cell: String, _ wasQuoted: Bool) -> String {
        let text = wasQuoted ? cell : cell.trimmingCharacters(in: .whitespaces)
        return text.replacingOccurrences(of: "|", with: "\\|")
    }
}
