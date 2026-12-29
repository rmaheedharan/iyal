// FR-DOC-002 / AC-DOC-009 (FR-DOC-005 source side): Insert > Callout. Makes a GitHub alert, a quote whose first line is
// `[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]` or `[!CAUTION]`, so the preview shows it as a callout. Pure text in,
// one edit out (`FormatEdit`). Plain Markdown only.
//
// - An empty line (or the caret on blanks): `> [!NOTE]` and `> ` below it, the caret after the second mark.
// - Selected lines: a header line goes above them and each line gets `> ` (a blank line gets `>`; a line that is
//   already a quote keeps its marks and goes one level deeper only when it is not part of the alert).
// - Lines that already are an alert: only the kind in the header changes (the same kind does nothing).
// Nothing happens inside fenced code, Mermaid or front matter.
import Foundation

enum CalloutInserter {
    private typealias F = MarkdownFormatter

    static let kinds = ["NOTE", "TIP", "IMPORTANT", "WARNING", "CAUTION"]

    /// `kind` is one of `kinds` (upper case). `lineBreak` is used for the new header line.
    static func edit(kind: String, in ns: NSString, selection: NSRange, lineBreak: String) -> FormatEdit? {
        guard kinds.contains(kind),
              selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        guard let blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range) else { return nil }
        if AutomaticTextGuard.isEmptyFinalLineGuarded(ns, at: selected.range.location) { return nil }
        var lineStart = selected.range.location
        for line in selected.lines {
            if blocks.contains(lineStart) { return nil }
            lineStart += line.content.count + line.ending.count
        }
        var lines = selected.lines
        let header = "> [!\(kind)]"

        // Already an alert: change the kind in the header line.
        if let current = alertKind(lines[0].content) {
            guard current != kind else { return nil }
            let indent = F.splitIndent(lines[0].content).indent
            lines[0].content = indent + Array(header.utf16)
            return result(lines, selected.range, ns)
        }
        // The caret (or selection) inside the body of an alert: walk up to its header and change the kind there.
        if lines.allSatisfy({ F.splitIndent($0.content).body.first == 0x3E }) {
            var top = selected.range
            while top.location > 0 {
                var at = top.location - 1
                if ns.character(at: at) == F.lf, at > 0, ns.character(at: at - 1) == F.cr { at -= 1 }
                let up = F.selectedLines(ns, NSRange(location: at, length: 0))
                guard up.lines.count == 1, F.splitIndent(up.lines[0].content).body.first == 0x3E else { break }
                top = up.range
                if let current = alertKind(up.lines[0].content) {
                    // Only the header line changes; the alert block ends at the first line that is not quoted.
                    guard current != kind else { return nil }
                    let indent = F.splitIndent(up.lines[0].content).indent
                    let replacement = String(decoding: indent + Array(header.utf16), as: UTF16.self)
                    let headerRange = NSRange(location: up.range.location, length: up.lines[0].content.count)
                    // The selection is below the header, so it moves by the change in the header's length.
                    let delta = replacement.utf16.count - headerRange.length
                    return FormatEdit(range: headerRange, replacement: replacement,
                                      selection: NSRange(location: selection.location + delta, length: selection.length))
                        .minimized(in: ns)
                }
            }
            // A quote that is not an alert: fall through and make it one.
        }
        // A caret on an empty line: start an alert there.
        if lines.count == 1, F.isEmptyOrBlank(lines[0].content) {
            let ending = lines[0].ending
            let text = header + lineBreak + "> "
            let replacement = text + String(decoding: ending, as: UTF16.self)
            return FormatEdit(range: selected.range, replacement: replacement,
                              selection: NSRange(location: selected.range.location + text.utf16.count, length: 0))
        }
        // Selected lines: quote them and put the header on top.
        for index in lines.indices {
            let (indent, body) = F.splitIndent(lines[index].content)
            if body.isEmpty {
                lines[index].content = [0x3E]
            } else if body.first == 0x3E {
                continue                                  // already quoted: keeps its own marks
            } else {
                lines[index].content = indent + [0x3E, F.space] + body
            }
        }
        let headerLine = F.Line(content: Array(header.utf16), ending: Array(lineBreak.utf16))
        return result([headerLine] + lines, selected.range, ns)
    }

    private static func result(_ lines: [F.Line], _ range: NSRange, _ ns: NSString) -> FormatEdit {
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let length = max(0, replacement.utf16.count - (lines.last?.ending.count ?? 0))
        return FormatEdit(range: range, replacement: replacement,
                          selection: NSRange(location: range.location, length: length)).minimized(in: ns)
    }

    /// The kind of a header line `> [!KIND]` (blanks allowed, any case), or nil.
    static func alertKind(_ line: [UInt16]) -> String? {
        let text = String(decoding: line, as: UTF16.self).trimmingCharacters(in: .whitespaces)
        guard text.hasPrefix(">") else { return nil }
        let rest = text.dropFirst().trimmingCharacters(in: .whitespaces)
        guard rest.hasPrefix("[!"), rest.hasSuffix("]") else { return nil }
        let name = String(rest.dropFirst(2).dropLast()).uppercased()
        return kinds.contains(name) ? name : nil
    }
}
