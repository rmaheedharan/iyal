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
        let mathLines = mathBlockLineStarts(ns, upTo: selected.range.location + selected.range.length)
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
            guard let blocks, !blocks.contains(lineStart), !mathLines.contains(lineStart) else { continue }
            lines[index].content = Array(cleared.utf16)
            changed = true
        }
        guard changed else { return nil }
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let length = max(0, replacement.utf16.count - (lines.last?.ending.count ?? 0))
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: selected.range.location, length: length)).minimized(in: ns)
    }

    /// The start of every line that is inside a `$$` block, or is a `$$` line itself, before `end`. A block opens and closes on a line that is only `$$`.
    private static func mathBlockLineStarts(_ ns: NSString, upTo end: Int) -> Set<Int> {
        var result = Set<Int>()
        var inside = false
        var position = 0
        let limit = min(end, ns.length)
        while position <= limit, position < ns.length {
            let range = ns.lineRange(for: NSRange(location: position, length: 0))
            let text = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            if text == "$$" { result.insert(range.location); inside.toggle() } else if inside { result.insert(range.location) }
            if range.length == 0 { break }
            position = NSMaxRange(range)
        }
        return result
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
            case "$":
                // Maths ($x_{i}$, $$x$$) is copied as it is, marks and all.
                var n = 0
                while i + n < c.count, c[i + n] == "$" { n += 1 }
                let after = i + n < c.count ? c[i + n] : nil
                if n <= 2, after != nil, after != " ", let close = closingMath(c, from: i + n, length: n) {
                    out += String(c[i..<(close + n)])
                    i = close + n
                } else {
                    out += String(repeating: "$", count: n)
                    i += n
                }
            case "*", "~", "_":
                // A mark is taken out only when it has a partner on the same line: an opener (not inside a word, followed by a
                // non-blank) and a closer of the same kind and length (after a non-blank). A lone `*` (2*3, a * b) stays.
                var n = 0
                while i + n < c.count, c[i + n] == ch { n += 1 }
                let before = i > 0 ? c[i - 1] : nil, after = i + n < c.count ? c[i + n] : nil
                let kindOK = ch == "~" ? n == 2 : n <= 3
                if kindOK, !isWord(before), after != nil, after != " ", after != "\t",
                   let close = closingMark(c, from: i + n, mark: ch, length: n) {
                    out += inline(Array(c[(i + n)..<close]))
                    i = close + n
                } else {
                    out += String(repeating: ch, count: n)
                    i += n
                }
            default:
                out.append(ch)
                i += 1
            }
        }
        return out
    }

    /// The start of the run of `length` `mark` characters that closes a mark opened before `from`: after a non-blank, and for `_` not
    /// followed by a letter or digit. Escapes and code spans are skipped.
    private static func closingMark(_ c: [Character], from: Int, mark: Character, length: Int) -> Int? {
        var i = from
        while i < c.count {
            if c[i] == "\\" { i += 2; continue }
            if c[i] == "`" {
                var n = 0
                while i + n < c.count, c[i + n] == "`" { n += 1 }
                if let close = closingRun(c, from: i + n, length: n) { i = close + n } else { i += n }
                continue
            }
            if c[i] == mark {
                var n = 0
                while i + n < c.count, c[i + n] == mark { n += 1 }
                let before = i > 0 ? c[i - 1] : nil, after = i + n < c.count ? c[i + n] : nil
                if n == length, i > from, before != " ", before != "\t", !(mark == "_" && isWord(after)) { return i }
                i += n
                continue
            }
            i += 1
        }
        return nil
    }

    /// The closing `$` run of an inline maths span: the same length, after a non-blank, not followed by a digit.
    private static func closingMath(_ c: [Character], from: Int, length: Int) -> Int? {
        var i = from
        while i < c.count {
            if c[i] == "\\" { i += 2; continue }
            if c[i] == "$" {
                var n = 0
                while i + n < c.count, c[i + n] == "$" { n += 1 }
                let before = i > 0 ? c[i - 1] : nil, after = i + n < c.count ? c[i + n] : nil
                if n == length, i > from, before != " ", !(after?.isNumber ?? false) { return i }
                i += n
                continue
            }
            i += 1
        }
        return nil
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
