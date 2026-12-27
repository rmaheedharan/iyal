import Foundation

/// Inline Markdown for the DOCX export reader (see `MarkdownStructure`). Not a full CommonMark inline parser: it
/// reads code spans, escapes, emphasis, strong, strike, links, images, autolinks and line breaks, and keeps all
/// else as text. A work budget keeps hostile input linear; when it is used up the rest of the text stays plain.
enum MarkdownInlines {
    static let maxDepth = 6
    static let maxLength = 200_000

    private final class Budget {
        var left: Int
        /// Link reference definitions: folded label to destination.
        var definitions: [String: String] = [:]
        init(_ n: Int) { left = n }
    }

    /// The label of a link reference in one spelling: lower case, runs of white space as one space, trimmed.
    static func foldLabel(_ s: String) -> String {
        var out = ""
        var space = false
        for ch in s.lowercased() {
            if isSpace(ch) { space = true; continue }
            if space, !out.isEmpty { out.append(" ") }
            space = false
            out.append(ch)
        }
        return out
    }

    static func parse(_ text: String, report: inout ExportReport, definitions: [String: String] = [:]) -> [Inline] {
        var chars = Array(text)
        if chars.count > maxLength { chars = Array(chars[0..<maxLength]); report.cutOff = true }
        let budget = Budget(chars.count * 24 + 2000)
        budget.definitions = definitions
        return parse(chars[...], depth: 0, budget: budget, report: &report)
    }

    private static func isSpace(_ c: Character) -> Bool { c == " " || c == "\t" || c == "\n" }
    private static func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber }

    private static func parse(_ c: ArraySlice<Character>, depth: Int, budget: Budget, report: inout ExportReport) -> [Inline] {
        var out: [Inline] = []
        var text = ""
        func flush() {
            guard !text.isEmpty else { return }
            if case .text(let prev)? = out.last { out[out.count - 1] = .text(prev + text) } else { out.append(.text(text)) }
            text = ""
        }
        var i = c.startIndex
        let end = c.endIndex
        while i < end {
            budget.left -= 1
            if budget.left <= 0 { text.append(contentsOf: String(c[i..<end])); break }
            let ch = c[i]
            switch ch {
            case "\\":
                if i + 1 < end {
                    let n = c[i + 1]
                    if n == "\n" { flush(); out.append(.lineBreak); i += 2; continue }
                    if n.isASCII, n.isPunctuation || n.isSymbol { text.append(n); i += 2; continue }
                }
                text.append(ch); i += 1
            case "\n":
                // two spaces before the break make a hard break; otherwise a soft break is one space
                var trailing = 0
                while text.last == " " { text.removeLast(); trailing += 1 }
                flush()
                if trailing >= 2 { out.append(.lineBreak) } else { text = " " }
                i += 1
            case "`":
                var n = 0
                while i + n < end, c[i + n] == "`" { n += 1 }
                if let close = findRun(c, "`", n, from: i + n, end: end, budget: budget) {
                    flush()
                    var code = String(c[(i + n)..<close]).replacingOccurrences(of: "\n", with: " ")
                    if code.count >= 2, code.hasPrefix(" "), code.hasSuffix(" "), code.contains(where: { $0 != " " }) { code = String(code.dropFirst().dropLast()) }
                    out.append(.code(code))
                    i = close + n
                } else { text.append(String(repeating: "`", count: n)); i += n }
            case "!":
                if i + 1 < end, c[i + 1] == "[", depth < maxDepth, let l = link(c, at: i + 1, end: end, budget: budget) {
                    flush()
                    let alt = plain(parse(c[l.labelStart..<l.labelEnd], depth: depth + 1, budget: budget, report: &report))
                    out.append(.image(alt: alt, destination: l.destination))
                    i = l.next
                } else { text.append(ch); i += 1 }
            case "[":
                if depth < maxDepth, i + 1 < end, c[i + 1] == "^" { text.append(ch); i += 1; continue }   // footnote reference
                if depth < maxDepth, let l = link(c, at: i, end: end, budget: budget) {
                    flush()
                    out.append(.link(parse(c[l.labelStart..<l.labelEnd], depth: depth + 1, budget: budget, report: &report), destination: l.destination))
                    i = l.next
                } else { text.append(ch); i += 1 }
            case "<":
                // look for ">" only a short way ahead, and charge the budget for it
                var close: Int?
                var k = i + 1
                while k < end, k - i <= 2000 {
                    budget.left -= 1
                    if budget.left <= 0 { break }
                    if c[k] == ">" { close = k; break }
                    k += 1
                }
                if let close, close > i + 1 {
                    let inner = String(c[(i + 1)..<close])
                    if isAutolink(inner) {
                        flush(); out.append(.link([.text(inner)], destination: inner)); i = close + 1; continue
                    }
                    if let f = inner.first, f.isLetter || f == "/" || f == "!" { report.html += 1 }
                }
                text.append(ch); i += 1
            case "~":
                if i + 1 < end, c[i + 1] == "~", depth < maxDepth, i + 2 < end, !isSpace(c[i + 2]),
                   let close = findRun(c, "~", 2, from: i + 2, end: end, budget: budget), close > i + 2, !isSpace(c[close - 1]) {
                    flush()
                    out.append(.strike(parse(c[(i + 2)..<close], depth: depth + 1, budget: budget, report: &report)))
                    i = close + 2
                } else { text.append(ch); i += 1 }
            case "*", "_":
                var n = 0
                while i + n < end, c[i + n] == ch { n += 1 }
                let before: Character? = i > c.startIndex ? c[i - 1] : nil
                let after: Character? = i + n < end ? c[i + n] : nil
                let canOpen = after.map { !isSpace($0) } ?? false
                let intraword = ch == "_" && before.map(isWord) == true
                if canOpen, !intraword, depth < maxDepth, n <= 3,
                   let close = closer(c, ch, n, from: i + n, end: end, budget: budget) {
                    flush()
                    let inner = parse(c[(i + n)..<close], depth: depth + 1, budget: budget, report: &report)
                    out.append(n == 1 ? .emphasis(inner) : n == 2 ? .strong(inner) : .emphasis([.strong(inner)]))
                    i = close + n
                } else { text.append(String(repeating: ch, count: n)); i += n }
            case "h":
                if (before(c, i).map { !isWord($0) } ?? true), let url = bareURL(c, at: i, end: end) {
                    flush(); out.append(.link([.text(url.text)], destination: url.text)); i = url.next
                } else { text.append(ch); i += 1 }
            default:
                text.append(ch); i += 1
            }
        }
        flush()
        return out
    }

    private static func before(_ c: ArraySlice<Character>, _ i: Int) -> Character? { i > c.startIndex ? c[i - 1] : nil }

    /// The start of the next run of exactly `n` of `ch` (not part of a longer run), or nil.
    private static func findRun(_ c: ArraySlice<Character>, _ ch: Character, _ n: Int, from: Int, end: Int, budget: Budget) -> Int? {
        var i = from
        while i < end {
            budget.left -= 1
            if budget.left <= 0 { return nil }
            if c[i] == ch {
                var m = 0
                while i + m < end, c[i + m] == ch { m += 1 }
                if m == n { return i }
                i += m
            } else { i += 1 }
        }
        return nil
    }

    /// The closing run for emphasis: same character, run length >= n, not preceded by a space (and for `_` not
    /// followed by a letter or digit). Code spans inside are skipped.
    private static func closer(_ c: ArraySlice<Character>, _ ch: Character, _ n: Int, from: Int, end: Int, budget: Budget) -> Int? {
        var i = from
        while i < end {
            budget.left -= 1
            if budget.left <= 0 { return nil }
            let x = c[i]
            if x == "\\" { i += 2; continue }
            if x == "`" {
                var m = 0
                while i + m < end, c[i + m] == "`" { m += 1 }
                if let close = findRun(c, "`", m, from: i + m, end: end, budget: budget) { i = close + m } else { i += m }
                continue
            }
            if x == ch {
                var m = 0
                while i + m < end, c[i + m] == ch { m += 1 }
                let prev = c[i - 1]
                let next: Character? = i + m < end ? c[i + m] : nil
                if m >= n, i > from, !isSpace(prev), !(ch == "_" && next.map(isWord) == true) { return i + (m - n) }
                i += m
                continue
            }
            i += 1
        }
        return nil
    }

    struct LinkParts { let labelStart: Int; let labelEnd: Int; let destination: String; let next: Int }

    /// `[label](destination "title")` starting at the `[` at `at`.
    private static func link(_ c: ArraySlice<Character>, at: Int, end: Int, budget: Budget) -> LinkParts? {
        var depth = 0
        var i = at
        var closeLabel: Int?
        while i < end {
            budget.left -= 1
            if budget.left <= 0 { return nil }
            let x = c[i]
            if x == "\\" { i += 2; continue }
            if x == "`" {
                var m = 0
                while i + m < end, c[i + m] == "`" { m += 1 }
                if let close = findRun(c, "`", m, from: i + m, end: end, budget: budget) { i = close + m; continue }
                i += m; continue
            }
            if x == "[" { depth += 1 } else if x == "]" { depth -= 1; if depth == 0 { closeLabel = i; break } }
            i += 1
        }
        guard let cl = closeLabel else { return nil }
        guard cl + 1 < end, c[cl + 1] == "(" else {
            return reference(c, labelStart: at + 1, labelEnd: cl, end: end, budget: budget)
        }
        var j = cl + 2
        while j < end, c[j] == " " || c[j] == "\n" { j += 1 }
        var dest = ""
        let destStart = j
        if j < end, c[j] == "<" {
            j += 1
            while j < end, c[j] != ">", c[j] != "\n" {
                budget.left -= 1
                if budget.left <= 0 || j - destStart > 4096 { return nil }
                dest.append(c[j]); j += 1
            }
            guard j < end, c[j] == ">" else { return nil }
            j += 1
        } else {
            var parens = 0
            while j < end {
                budget.left -= 1
                if budget.left <= 0 || j - destStart > 4096 { return nil }
                let x = c[j]
                if isSpace(x) { break }
                if x == "\\", j + 1 < end { dest.append(c[j + 1]); j += 2; continue }
                if x == "(" { parens += 1 } else if x == ")" { if parens == 0 { break }; parens -= 1 }
                dest.append(x); j += 1
            }
        }
        while j < end, isSpace(c[j]) { j += 1 }
        if j < end, c[j] == "\"" || c[j] == "'" {              // title: skipped
            let q = c[j]; j += 1
            while j < end, c[j] != q {
                budget.left -= 1
                if budget.left <= 0 { return nil }
                j += 1
            }
            guard j < end else { return nil }
            j += 1
            while j < end, isSpace(c[j]) { j += 1 }
        }
        guard j < end, c[j] == ")" else { return nil }
        return LinkParts(labelStart: at + 1, labelEnd: cl, destination: dest, next: j + 1)
    }

    /// A reference link: `[label][id]`, `[label][]` or just `[label]`, when the id has a definition (`[id]: address`).
    /// Without a definition it stays text, as on GitHub.
    private static func reference(_ c: ArraySlice<Character>, labelStart: Int, labelEnd: Int, end: Int, budget: Budget) -> LinkParts? {
        guard !budget.definitions.isEmpty else { return nil }
        var key = String(c[labelStart..<labelEnd])
        var next = labelEnd + 1
        if next < end, c[next] == "[" {
            var j = next + 1
            while j < end, c[j] != "]", c[j] != "[", j - next <= 1000 {
                budget.left -= 1
                if budget.left <= 0 { return nil }
                j += 1
            }
            guard j < end, c[j] == "]" else { return nil }
            let id = String(c[(next + 1)..<j])
            if !id.isEmpty { key = id }
            next = j + 1
        }
        guard key.count <= 999, let destination = budget.definitions[foldLabel(key)] else { return nil }
        return LinkParts(labelStart: labelStart, labelEnd: labelEnd, destination: destination, next: next)
    }

    static func isAutolink(_ s: String) -> Bool {
        guard !s.contains(where: { $0 == " " || $0 == "<" }), let colon = s.firstIndex(of: ":") else {
            return s.contains("@") && !s.contains(" ") && !s.contains("<") && s.split(separator: "@").count == 2
        }
        let scheme = s[s.startIndex..<colon]
        return scheme.count >= 2 && scheme.first!.isLetter && scheme.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "." || $0 == "-") }
    }

    private static func bareURL(_ c: ArraySlice<Character>, at: Int, end: Int) -> (text: String, next: Int)? {
        for prefix in ["https://", "http://"] {
            let p = Array(prefix)
            guard at + p.count < end, Array(c[at..<(at + p.count)]) == p else { continue }
            var j = at + p.count
            while j < end, !isSpace(c[j]), c[j] != "<" { j += 1 }
            while j > at + p.count, ".,:;!?)\"'".contains(c[j - 1]) { j -= 1 }
            guard j > at + p.count else { return nil }
            return (String(c[at..<j]), j)
        }
        return nil
    }

    /// The text of inlines without marks (an image's description).
    static func plain(_ inlines: [Inline]) -> String {
        var s = ""
        for i in inlines {
            switch i {
            case .text(let t), .code(let t): s += t
            case .emphasis(let x), .strong(let x), .strike(let x): s += plain(x)
            case .link(let x, _): s += plain(x)
            case .image(let alt, _): s += alt
            case .lineBreak: s += " "
            }
        }
        return s
    }
}
