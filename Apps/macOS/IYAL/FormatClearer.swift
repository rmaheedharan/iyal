// R5-04 (FR-DOC-002, AC-DOC-009): Format > Clear Formatting. Takes bold, italic, strikethrough and code marks out of the selected lines,
// and turns a link `[text](url)` into `text`. Heading marks, list marks, task boxes, table bars, images and footnote marks stay.
// Pure text in, one edit out (`FormatEdit`). Lines inside fenced code, Mermaid or front matter are left alone, and a mark that is
// escaped with a backslash is left alone.
import Foundation

enum FormatClearer {
    private typealias F = MarkdownFormatter

    /// nil when nothing in the selection would change.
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
            let cleared = clear(original)
            guard cleared != original else { continue }
            if !scanned {
                blocks = AutomaticTextGuard.blockGuardedLineStarts(ns, in: selected.range)
                scanned = true
            }
            guard let blocks, !blocks.contains(lineStart) else { continue }
            lines[index].content = Array(cleared.utf16)
            changed = true
        }
        guard changed else { return nil }
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let length = max(0, replacement.utf16.count - (lines.last?.ending.count ?? 0))
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location, length: length)).minimized(in: ns)
    }

    /// One line without its inline marks. The start of the line (indent, `#` marks, `-`, `*`, `+`, `1.`, `>` and a task box) is kept as it is.
    static func clear(_ line: String) -> String {
        let chars = Array(line)
        var start = 0
        // Indent and quote marks.
        while start < chars.count, chars[start] == " " || chars[start] == "\t" || chars[start] == ">" { start += 1 }
        // A heading mark, or a list marker followed by a blank, stays.
        if start < chars.count, chars[start] == "#" {
            while start < chars.count, chars[start] == "#" { start += 1 }
        } else if start < chars.count, "-*+".contains(chars[start]), start + 1 < chars.count, chars[start + 1] == " " {
            start += 1
        } else {
            var p = start
            while p < chars.count, chars[p].isASCII, chars[p].isNumber { p += 1 }
            if p > start, p < chars.count, chars[p] == "." || chars[p] == ")", p + 1 < chars.count, chars[p + 1] == " " { start = p + 1 }
        }
        return String(chars[..<start]) + inline(Array(chars[start...]))
    }

    private static func isWord(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }

    private static func inline(_ c: [Character]) -> String {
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
                    out += String(c[(i + n)..<close])  // the code stays as it is, without its marks
                    i = close + n
                } else {
                    out += String(repeating: "`", count: n)
                    i += n
                }
            case "[":
                if let link = linkParts(c, open: i), !(i > 0 && c[i - 1] == "!") {
                    out += inline(Array(c[(i + 1)..<link.textEnd]))
                    i = link.next
                } else {
                    out.append(ch)
                    i += 1
                }
            case "*", "~":
                var n = 0
                while i + n < c.count, c[i + n] == ch { n += 1 }
                let before = i > 0 ? c[i - 1] : nil, after = i + n < c.count ? c[i + n] : nil
                let alone = (before == nil || before == " ") && (after == nil || after == " ")
                if alone || (ch == "~" && n < 2) { out += String(repeating: ch, count: n) } // `a * b`, a single `~`
                i += n
            case "_":
                var n = 0
                while i + n < c.count, c[i + n] == "_" { n += 1 }
                let before = i > 0 ? c[i - 1] : nil, after = i + n < c.count ? c[i + n] : nil
                if isWord(before) && isWord(after) { out += String(repeating: "_", count: n) }  // snake_case stays
                i += n
            default:
                out.append(ch)
                i += 1
            }
        }
        return out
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

    /// `[text](target)`: where the text ends and where the whole link ends. Nested brackets in the text and parentheses in the target are counted.
    private static func linkParts(_ c: [Character], open: Int) -> (textEnd: Int, next: Int)? {
        var depth = 0
        var i = open
        while i < c.count {
            if c[i] == "\\" { i += 2; continue }
            if c[i] == "[" { depth += 1 } else if c[i] == "]" {
                depth -= 1
                if depth == 0 { break }
            }
            i += 1
        }
        guard i < c.count, i + 1 < c.count, c[i + 1] == "(" else { return nil }
        var parens = 0
        var j = i + 1
        while j < c.count {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "(" { parens += 1 } else if c[j] == ")" {
                parens -= 1
                if parens == 0 { return (i, j + 1) }
            }
            j += 1
        }
        return nil
    }
}
