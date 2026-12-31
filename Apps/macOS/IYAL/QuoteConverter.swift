// R6-03 (FR-DOC-002, FR-DOC-004, AC-DOC-009): Format > Convert Quotes. Turns straight quotes into curly ones (" to “ ”, ' to ‘ ’) and a
// double hyphen (--) into an en dash (–) on the selected lines. Only when the user asks: never while typing.
// Left alone: code spans, fenced code, front matter, link addresses `](...)`, autolinks `<...>`, plain web addresses, inline HTML tags,
// escaped quotes (\"), table separator lines and runs of three or more hyphens (a rule). An apostrophe inside a word (don't) becomes ’.
// Pure text in, one edit out (`FormatEdit`).
import Foundation

enum QuoteConverter {
    private typealias F = MarkdownFormatter

    static func edit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        var lines = selected.lines
        var changed = false
        var blocks: Set<Int>?
        var scanned = false
        var lineStart = selected.range.location
        for index in lines.indices {
            let lineLength = lines[index].content.count + lines[index].ending.count
            defer { lineStart += lineLength }
            let original = String(decoding: lines[index].content, as: UTF16.self)
            let converted = convert(line: original)
            guard converted != original else { continue }
            if !scanned {
                blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range)
                scanned = true
            }
            guard let blocks, !blocks.contains(lineStart) else { continue }
            lines[index].content = Array(converted.utf16)
            changed = true
        }
        guard changed else { return nil }
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let length = max(0, replacement.utf16.count - (lines.last?.ending.count ?? 0))
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location, length: length)).minimized(in: ns)
    }

    static func convert(line: String) -> String {
        let c = Array(line)
        // A table separator line (|---|:--:|) and a rule are not text.
        if !c.isEmpty, c.allSatisfy({ "-|: \t".contains($0) }), line.contains("|") || line.contains("---") { return line }
        // A line of hyphens alone is a setext underline (or a rule), never an en dash.
        if !c.isEmpty, c.allSatisfy({ $0 == "-" || $0 == " " || $0 == "\t" }), c.contains("-") { return line }
        var out = ""
        var i = 0
        while i < c.count {
            let ch = c[i]
            switch ch {
            case "\\":
                out.append(ch)
                if i + 1 < c.count { out.append(c[i + 1]) }
                i += 2
            case "`":
                var n = 0
                while i + n < c.count, c[i + n] == "`" { n += 1 }
                if let close = closingRun(c, from: i + n, length: n) {
                    out += String(c[i..<(close + n)])
                    i = close + n
                } else {
                    out += String(repeating: "`", count: n)
                    i += n
                }
            case "]":
                out.append(ch)
                i += 1
                if i < c.count, c[i] == "(", let end = c[i...].firstIndex(of: ")") {
                    out += String(c[i...end])  // the address (and a title) of a link stays as typed
                    i = end + 1
                }
            case "<":
                if let end = c[i...].firstIndex(of: ">"), end > i + 1, c[i + 1] != " " {
                    out += String(c[i...end])
                    i = end + 1
                } else {
                    out.append(ch)
                    i += 1
                }
            case "h":
                if startsWithAddress(c, at: i) {
                    var j = i
                    while j < c.count, c[j] != " ", c[j] != "\t" { j += 1 }
                    out += String(c[i..<j])
                    i = j
                } else {
                    out.append(ch)
                    i += 1
                }
            case "-":
                var n = 0
                while i + n < c.count, c[i + n] == "-" { n += 1 }
                // `<!--` and `-->` (HTML comments) are not dashes.
                let opensComment = out.hasSuffix("<!")
                let closesComment = i + n < c.count && c[i + n] == ">"
                out += n == 2 && !opensComment && !closesComment ? "\u{2013}" : String(repeating: "-", count: n)
                i += n
            case "\"":
                out.append(isOpening(before: i > 0 ? c[i - 1] : nil, after: i + 1 < c.count ? c[i + 1] : nil) ? "\u{201C}" : "\u{201D}")
                i += 1
            case "'":
                let before = i > 0 ? c[i - 1] : nil
                out.append(isOpening(before: before, after: i + 1 < c.count ? c[i + 1] : nil) ? "\u{2018}" : "\u{2019}")
                i += 1
            default:
                out.append(ch)
                i += 1
            }
        }
        return out
    }

    /// A quote opens at the start of the line and after a blank, an opening bracket, a dash or another opening quote.
    /// After an emphasis mark (`**"Hello"**`) the next character decides: a quote followed by text opens, one at the end closes.
    private static func isOpening(before: Character?, after: Character?) -> Bool {
        guard let before else { return true }
        if before.isWhitespace { return true }
        if "*_~".contains(before) {
            guard let after else { return false }
            return !after.isWhitespace && !"*_~.,;:!?)".contains(after)
        }
        return "([{<>\u{2013}\u{2014}\u{201C}\u{2018}".contains(before)
    }

    private static func startsWithAddress(_ c: [Character], at i: Int) -> Bool {
        for prefix in ["http://", "https://"] {
            let p = Array(prefix)
            if i + p.count <= c.count, Array(c[i..<(i + p.count)]) == p, i == 0 || !(c[i - 1].isLetter || c[i - 1].isNumber) { return true }
        }
        return false
    }

    private static func closingRun(_ c: [Character], from: Int, length: Int) -> Int? {
        var i = from
        while i < c.count {
            if c[i] == "`" {
                var n = 0
                while i + n < c.count, c[i + n] == "`" { n += 1 }
                if n == length { return i }
                i += n
            } else { i += 1 }
        }
        return nil
    }
}
