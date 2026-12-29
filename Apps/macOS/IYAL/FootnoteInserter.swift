// FR-DOC-002 / AC-DOC-009: Insert > Footnote. Puts a numbered reference `[^n]` after the selection (or at the caret) and
// a new definition line `[^n]: ` at the end of the document, with the caret after it, ready to type the note. The
// number is one more than the largest numbered footnote already in the text. Pure text in, one edit out (`FormatEdit`).
// Plain Markdown (GFM footnotes) only. Nothing happens inside fenced code, Mermaid or front matter.
//
// The definition goes below the other definitions when the text already ends with some, and below a blank line
// otherwise. The one edit spans from the reference to the end of the text, so it is one undo step.
import Foundation

enum FootnoteInserter {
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
            lineStart += line.content.count + line.ending.count
        }
        // A footnote reference inside a footnote definition line or a heading's mark would be odd; keep it simple:
        // only the code and front matter guard applies.
        var position = selection.location + selection.length
        // A triple-click selection ends with the line break: the reference goes before it, not at the next line.
        if selection.length > 0 {
            if position > selection.location, ns.character(at: position - 1) == F.lf { position -= 1 }
            if position > selection.location, ns.character(at: position - 1) == F.cr { position -= 1 }
        }
        let number = nextNumber(in: ns)
        let reference = "[^\(number)]"

        let tail = ns.substring(from: position)
        // The text as it will be with the reference in place: the new definition is judged against its end.
        let result = (ns.substring(to: position) + reference + tail) as NSString
        var addition = ""
        if result.length == 0 || ![F.lf, F.cr].contains(result.character(at: result.length - 1)) { addition += lineBreak }
        if !lastNonBlankLineIsDefinition(result) && !endsWithBlank(result) { addition += lineBreak }
        // The text ends inside an open fence or math block: the definition would land inside it, so nothing happens.
        let probe = (result as String + "\nx") as NSString
        guard let probeGuard = AutomaticTextGuard.blockGuardedLineStarts(probe, in: NSRange(location: 0, length: probe.length)),
              !probeGuard.contains(result.length + 1) else { return nil }
        let definition = "[^\(number)]: "
        addition += definition
        let replacement = reference + tail + addition
        let caret = position + replacement.utf16.count
        return FormatEdit(range: NSRange(location: position, length: ns.length - position), replacement: replacement,
                          selection: NSRange(location: caret, length: 0))
    }

    /// One more than the largest `[^N]` (N digits) in the text, or 1.
    static func nextNumber(in ns: NSString) -> Int {
        var largest = 0
        let length = ns.length
        var index = 0
        while index + 3 < length {
            if ns.character(at: index) == 0x5B, ns.character(at: index + 1) == 0x5E {
                var end = index + 2
                var value = 0
                var digits = 0
                while end < length, let digit = digitValue(ns.character(at: end)), digits < 9 {
                    value = value * 10 + digit
                    digits += 1
                    end += 1
                }
                if digits > 0, end < length, ns.character(at: end) == 0x5D { largest = max(largest, value) }
                index = max(index + 1, end)
            } else {
                index += 1
            }
        }
        return largest + 1
    }

    private static func digitValue(_ unit: UInt16) -> Int? {
        (0x30...0x39).contains(unit) ? Int(unit) - 0x30 : nil
    }

    /// True when the text ends with an empty line (two line breaks in a row, possibly with blanks between).
    private static func endsWithBlank(_ ns: NSString) -> Bool {
        var breaks = 0
        var index = ns.length - 1
        while index >= 0 {
            let unit = ns.character(at: index)
            if unit == F.lf { breaks += 1; if breaks == 2 { return true } }
            else if unit == F.cr { if index + 1 < ns.length, ns.character(at: index + 1) == F.lf { index -= 1; continue }; breaks += 1; if breaks == 2 { return true } }
            else if !F.isBlank(unit) { return false }
            index -= 1
        }
        return breaks >= 2
    }

    private static func lastNonBlankLineIsDefinition(_ ns: NSString) -> Bool {
        var end = ns.length
        while end > 0 {
            let line = F.selectedLines(ns, NSRange(location: end - 1, length: 0))
            let content = line.lines.first?.content ?? []
            if !F.isEmptyOrBlank(content) {
                let body = F.splitIndent(content).body
                guard body.count >= 5, body[0] == 0x5B, body[1] == 0x5E else { return false }
                var index = 2
                while index < body.count, body[index] != 0x5D { index += 1 }
                return index + 1 < body.count && index > 2 && body[index + 1] == 0x3A
            }
            if line.range.location == 0 { return false }
            end = line.range.location
        }
        return false
    }
}
