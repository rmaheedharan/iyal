// FR-DOC-008, AC-WORK-007 (UXC-FILEOPS-01-L05): finds the links, images and link definitions of a Markdown document,
// with the byte range of each destination in the source. It reads bytes only and never changes them. Text inside
// front matter, fenced code blocks and code spans is not a link. Links broken over several lines of one paragraph
// are found; a destination must sit on one line.
//
// Not covered on purpose: indented code blocks (a 4-space line can also be a list continuation, so it is read as text
// and may give a false link), autolinks `<https://...>` and bare URLs (always external), and HTML `<a href>`.

/// One link, image or link definition found in a document.
public struct LinkReference: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable { case link, image, definition }
    public let kind: Kind
    /// The destination exactly as written, without the `<` `>` around it and without a title.
    public let destination: String
    /// Byte range of `destination` in the source.
    public let range: Range<Int>
    /// Line number in the source, counting from 1.
    public let line: Int
    /// The destination was written inside `<...>`.
    public let angleBrackets: Bool

    public init(kind: Kind, destination: String, range: Range<Int>, line: Int, angleBrackets: Bool) {
        self.kind = kind; self.destination = destination; self.range = range; self.line = line; self.angleBrackets = angleBrackets
    }
}

public enum LinkScanner {
    /// A document bigger than this is not scanned (the caller reports it as skipped).
    public static let maxBytes = 5 * 1024 * 1024
    /// Link text and code spans longer than this are not matched (keeps the scan linear on hostile input).
    static let maxSpan = 4096

    /// Counts the bytes looked at while matching brackets and code spans. A document gets a fixed amount per byte,
    /// so hostile text (millions of `[`) ends in linear time; when it is used up, the rest is read as plain text.
    final class Budget {
        var remaining: Int
        init(bytes: Int) { remaining = 16 * bytes + 200_000 }
        func spend(_ n: Int) -> Bool { remaining -= n; return remaining >= 0 }
    }

    public static func scan(_ source: [UInt8]) -> [LinkReference] {
        guard source.count <= maxBytes else { return [] }
        let budget = Budget(bytes: source.count)
        let text = mask(source, budget: budget)
        var out: [LinkReference] = []
        var lineStarts = [0]
        for (i, b) in source.enumerated() where b == 0x0A { lineStarts.append(i + 1) }
        func lineOf(_ offset: Int) -> Int {
            var lo = 0, hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
            }
            return lo + 1
        }
        // Link definitions: `[label]: destination "title"` at the start of a line (up to 3 spaces).
        for (n, start) in lineStarts.enumerated() {
            let end = n + 1 < lineStarts.count ? lineStarts[n + 1] : text.count
            if let d = definition(text, lineStart: start, lineEnd: end) {
                out.append(LinkReference(kind: .definition, destination: String(decoding: source[d.range], as: UTF8.self),
                                         range: d.range, line: n + 1, angleBrackets: d.angle))
            }
        }
        // Inline links and images: `[text](destination "title")`.
        var i = 0
        while i < text.count {
            let c = text[i]
            if c == 0x5C { i += 2; continue }  // backslash escape
            if c == 0x5B, let close = matchingBracket(text, open: i, budget: budget), close + 1 < text.count, text[close + 1] == 0x28,
               let dest = destination(text, from: close + 2) {
                let isImage = i > 0 && text[i - 1] == 0x21 && !(i > 1 && text[i - 2] == 0x5C)
                out.append(LinkReference(kind: isImage ? .image : .link,
                                         destination: String(decoding: source[dest.range], as: UTF8.self),
                                         range: dest.range, line: lineOf(dest.range.lowerBound), angleBrackets: dest.angle))
            }
            i += 1  // not past the `[`: a nested image inside the link text is found too
        }
        return out.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    // MARK: masking

    /// A copy of `source` where front matter, fenced code and code spans are spaces (newlines stay), so offsets match.
    static func mask(_ source: [UInt8], codeSpans: Bool = true, budget: Budget? = nil) -> [UInt8] {
        let budget = budget ?? Budget(bytes: source.count)
        var m = source
        var lines: [(start: Int, end: Int)] = []
        var s = 0
        for (i, b) in source.enumerated() where b == 0x0A { lines.append((s, i)); s = i + 1 }
        lines.append((s, source.count))
        func blank(_ a: Int, _ b: Int) { for k in a..<b where m[k] != 0x0A && m[k] != 0x0D { m[k] = 0x20 } }
        func trimmed(_ l: (start: Int, end: Int)) -> ArraySlice<UInt8> {
            var e = l.end
            while e > l.start, source[e - 1] == 0x0D || source[e - 1] == 0x20 || source[e - 1] == 0x09 { e -= 1 }
            return source[l.start..<e]
        }
        var index = 0
        // Front matter: a first line of `---` up to the next `---` or `...`.
        let bom = source.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        if let first = lines.first, Array(source[min(bom, first.end)..<first.end]).trimmingTrailingWhitespace() == Array("---".utf8) {
            var j = 1
            while j < lines.count {
                let t = Array(trimmed(lines[j]))
                if t == Array("---".utf8) || t == Array("...".utf8) { break }
                j += 1
            }
            if j < lines.count { blank(0, lines[j].end); index = j + 1 }
        }
        var fence: (char: UInt8, length: Int)?
        while index < lines.count {
            let l = lines[index]
            var p = l.start
            var spaces = 0
            while p < l.end, source[p] == 0x20, spaces < 4 { p += 1; spaces += 1 }
            var run = 0
            let ch: UInt8 = p < l.end ? source[p] : 0
            if spaces < 4, ch == 0x60 || ch == 0x7E {
                while p + run < l.end, source[p + run] == ch { run += 1 }
            }
            if let f = fence {
                blank(l.start, l.end)
                // A closing fence: same character, at least as long, nothing else on the line.
                if run >= f.length, ch == f.char, source[(p + run)..<l.end].allSatisfy({ $0 == 0x20 || $0 == 0x09 || $0 == 0x0D }) { fence = nil }
            } else if run >= 3 {
                // A backtick fence's info string has no backtick.
                if ch == 0x7E || !source[(p + run)..<l.end].contains(0x60) {
                    fence = (ch, run)
                    blank(l.start, l.end)
                }
            }
            index += 1
        }
        if !codeSpans { return m }
        // Code spans: a run of N backticks to the next run of exactly N, inside one paragraph.
        var i = 0
        while i < m.count {
            if m[i] == 0x5C { i += 2; continue }
            if m[i] == 0x60 {
                var n = 0
                while i + n < m.count, m[i + n] == 0x60 { n += 1 }
                var j = i + n
                var found: Int?
                let limit = min(m.count, i + maxSpan)
                while j < limit, budget.spend(1) {
                    if m[j] == 0x0A, isBlankLine(m, after: j) { break }
                    if m[j] == 0x60 {
                        var k = 0
                        while j + k < m.count, m[j + k] == 0x60 { k += 1 }
                        if k == n { found = j; break }
                        j += k
                    } else { j += 1 }
                }
                if let f = found { blank(i, f + n); i = f + n } else { i += n }
                continue
            }
            i += 1
        }
        return m
    }

    /// True when the line that starts after the newline at `at` holds only spaces.
    static func isBlankLine(_ t: [UInt8], after at: Int) -> Bool {
        var k = at + 1
        while k < t.count, t[k] == 0x20 || t[k] == 0x09 || t[k] == 0x0D { k += 1 }
        return k >= t.count || t[k] == 0x0A
    }

    // MARK: pieces

    /// The `]` that closes the `[` at `open`, in the same paragraph, honouring nesting and escapes.
    static func matchingBracket(_ t: [UInt8], open: Int, budget: Budget) -> Int? {
        var depth = 0
        var i = open
        let limit = min(t.count, open + maxSpan)
        while i < limit, budget.spend(1) {
            switch t[i] {
            case 0x5C: i += 1
            case 0x5B: depth += 1
            case 0x5D:
                depth -= 1
                if depth == 0 { return i }
            case 0x0A: if isBlankLine(t, after: i) { return nil }
            default: break
            }
            i += 1
        }
        return nil
    }

    /// Parses what follows `](`: spaces, then `<dest>` or a bare destination with balanced parentheses, then an
    /// optional title, then `)`. Returns the destination range, or nil when it is not a valid inline link.
    static func destination(_ t: [UInt8], from: Int) -> (range: Range<Int>, angle: Bool)? {
        var i = from
        func skipSpaces() { while i < t.count, t[i] == 0x20 || t[i] == 0x09 || t[i] == 0x0A || t[i] == 0x0D { i += 1 } }
        skipSpaces()
        var range: Range<Int>
        var angle = false
        if i < t.count, t[i] == 0x3C {
            let s = i + 1
            var j = s
            while j < t.count, t[j] != 0x3E {
                if t[j] == 0x0A || t[j] == 0x3C { return nil }
                if t[j] == 0x5C { j += 1 }
                j += 1
            }
            guard j < t.count else { return nil }
            range = s..<j; angle = true; i = j + 1
        } else {
            let s = i
            var depth = 0
            while i < t.count {
                let c = t[i]
                if c == 0x5C { i += 2; continue }
                if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c < 0x20 { break }
                if c == 0x28 { depth += 1 } else if c == 0x29 { if depth == 0 { break }; depth -= 1 }
                i += 1
            }
            guard i <= t.count, depth == 0 else { return nil }
            range = s..<min(i, t.count)
        }
        skipSpaces()
        guard i < t.count else { return nil }
        if t[i] == 0x29 { return (range, angle) }
        // A title: "..." or '...' or (...).
        let open = t[i]
        let closer: UInt8 = open == 0x28 ? 0x29 : open
        guard open == 0x22 || open == 0x27 || open == 0x28 else { return nil }
        i += 1
        while i < t.count, t[i] != closer {
            if t[i] == 0x5C { i += 1 }
            i += 1
        }
        guard i < t.count else { return nil }
        i += 1
        skipSpaces()
        guard i < t.count, t[i] == 0x29 else { return nil }
        return (range, angle)
    }

    /// `[label]: destination` on one line.
    static func definition(_ t: [UInt8], lineStart: Int, lineEnd: Int) -> (range: Range<Int>, angle: Bool)? {
        var i = lineStart
        var spaces = 0
        while i < lineEnd, t[i] == 0x20, spaces < 4 { i += 1; spaces += 1 }
        guard spaces < 4, i < lineEnd, t[i] == 0x5B, i + 1 < lineEnd, t[i + 1] != 0x5E else { return nil }  // `[^note]:` is a footnote
        var j = i + 1
        while j < lineEnd, t[j] != 0x5D {
            if t[j] == 0x5C { j += 2; continue }
            if t[j] == 0x5B { return nil }
            j += 1
        }
        guard j + 1 < lineEnd, t[j] == 0x5D, t[j + 1] == 0x3A, j > i + 1 else { return nil }
        j += 2
        while j < lineEnd, t[j] == 0x20 || t[j] == 0x09 { j += 1 }
        guard j < lineEnd, t[j] != 0x0A, t[j] != 0x0D else { return nil }
        var angle = false
        var s = j, e = j
        if t[j] == 0x3C {
            s = j + 1; e = s
            while e < lineEnd, t[e] != 0x3E, t[e] != 0x0A { e += 1 }
            guard e < lineEnd, t[e] == 0x3E else { return nil }
            angle = true
        } else {
            while e < lineEnd, t[e] != 0x20, t[e] != 0x09, t[e] != 0x0A, t[e] != 0x0D { e += 1 }
        }
        guard e > s || angle else { return nil }
        return (s..<e, angle)
    }
}

private extension Array where Element == UInt8 {
    func trimmingTrailingWhitespace() -> [UInt8] {
        var a = self
        while let l = a.last, l == 0x20 || l == 0x09 || l == 0x0D { a.removeLast() }
        return a
    }
}
