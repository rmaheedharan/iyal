// FR-DOC-002 / AC-DOC-009: Insert > Collapsible Section. Wraps the selected lines (or an empty line) in a GitHub
// `<details>` block with a `<summary>` line, and selects the word "Summary" so the user types the title over it. Plain
// Markdown plus HTML tags that GitHub and most readers show as a folding section. Pure text in, one edit out
// (`FormatEdit`).
//
// ```
// <details>
// <summary>Summary</summary>
//
// the selected lines
//
// </details>
// ```
//
// The blank lines inside the block are needed: without them Markdown inside `<details>` is shown as plain text.
// Nothing happens inside fenced code, Mermaid or front matter, or on a line that is part of a quote or a table.
import Foundation

enum DetailsInserter {
    private typealias F = MarkdownFormatter

    static let placeholder = "Summary"

    static func edit(in ns: NSString, selection: NSRange, lineBreak: String) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        guard let blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range) else { return nil }
        if AutomaticTextGuard.isEmptyFinalLineGuarded(ns, at: selected.range.location) { return nil }
        var lineStart = selected.range.location
        for line in selected.lines {
            if blocks.contains(lineStart) { return nil }
            lineStart += line.content.count + line.ending.count
        }
        // Inside a quote or a table the block would break it (the lines after it would be outside the quote or table).
        for line in selected.lines {
            let first = F.splitIndent(line.content).body.first
            if first == 0x3E || first == 0x7C { return nil }
        }
        let allBlank = selected.lines.allSatisfy { F.isEmptyOrBlank($0.content) }
        let lastEnding = selected.lines.last?.ending ?? []
        let text = ns.substring(with: selected.range)
        let core = String(decoding: Array(text.utf16).dropLast(lastEnding.count), as: UTF16.self)

        let open = "<details>" + lineBreak + "<summary>"
        let head = open + placeholder + "</summary>" + lineBreak + lineBreak
        var replacement = head
        if allBlank {
            replacement += "</details>"
        } else {
            replacement += core + lineBreak + lineBreak + "</details>"
        }
        replacement += String(decoding: lastEnding, as: UTF16.self)
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location + open.utf16.count,
                                             length: placeholder.utf16.count))
    }
}
