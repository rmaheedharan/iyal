// M1-21 (medium step, owner choice): styles the Markdown SOURCE while the user types. The symbols stay visible
// (`#`, `**`, backticks, `>`); only fonts, colours and underline change. No symbol is hidden, nothing is drawn in
// place of text, and the text bytes are never touched: styling is attributes only, and it is never part of undo.
//
// How it works:
//   1. `ParseService` (through `StructureTracker`) gives the top-level blocks with exact byte spans.
//   2. `MarkdownStyler.spans` turns the blocks into style spans. It runs off the main thread. Block kind comes from
//      the parser. Inside a paragraph, quote, list or table a small scanner finds `**bold**`, `*italic*`,
//      `~~strike~~`, `` `code` ``, `[links](url)` and `<https://autolinks>`. It is deliberately simple: it only decides
//      colours, so a wrong guess looks odd but never changes a byte.
//   3. `MarkdownStyler.apply` writes the attributes on the main thread, only if the text is still exactly the text
//      that was parsed (the caller checks), and never while an input method holds marked text.
// Blocks the parser could not place exactly (opaque spans) and block kinds that are not styled stay plain.
import AppKit
import MarkdownParser

enum StyleKind: Equatable, Sendable {
    case heading(level: Int)
    /// Markdown symbols: `#`, `>`, `**`, backticks, fences, table bars, link brackets and the URL part.
    case marker
    case listMarker
    case bold, italic, strike
    case inlineCode
    case codeBlock
    case link
    case quote
    case rule
}

/// A style over a range of UTF-16 units of the editor text.
struct StyleSpan: Equatable, Sendable {
    var range: NSRange
    var kind: StyleKind
}

enum MarkdownStyler {
    /// Larger texts stay plain (the parser refuses over 2 MiB; styling a huge text is not worth a pause).
    static let maxBytes = 300_000
    /// How far an opener looks for its closer. Keeps the scan linear on odd text such as 100 000 unclosed `*`.
    static let window = 200
    /// A link address may be longer; it is only looked for after a `](` was found, so it cannot pile up.
    static let urlWindow = 2_000

    private struct ByteSpan { var start: Int; var end: Int; var kind: StyleKind }

    // MARK: spans (off the main thread)

    static func spans(for text: String, document: MappedDocument) -> [StyleSpan] {
        let bytes = Array(text.utf8)
        guard bytes.count <= maxBytes else { return [] }
        var found: [ByteSpan] = []
        for node in document.nodes where node.depth == 1 {
            if Task.isCancelled { return [] }
            guard case .exact(let start, let rawEnd) = node.span, start >= 0, rawEnd <= bytes.count else { continue }
            let end = contentEnd(bytes, start, rawEnd)
            guard start < end else { continue }
            switch node.type {
            case "heading": heading(bytes, start, end, &found)
            case "code_block": codeBlock(bytes, start, end, &found)
            case "thematic_break": found.append(ByteSpan(start: start, end: end, kind: .rule))
            case "paragraph": scanInline(bytes, start, end, &found)
            case "block_quote", "list": containerLines(bytes, start, end, quote: node.type == "block_quote", &found)
            case "table": table(bytes, start, end, &found)
            default: break   // html blocks, footnotes and anything else stay plain
            }
        }
        return convert(found, text: text, byteCount: bytes.count)
    }

    /// Byte offsets to UTF-16 ranges. A span that does not start and end on a character boundary is dropped.
    private static func convert(_ spans: [ByteSpan], text: String, byteCount: Int) -> [StyleSpan] {
        var table = [Int32](repeating: -1, count: byteCount + 1)
        var utf16 = 0, index = 0
        for scalar in text.unicodeScalars {
            table[index] = Int32(utf16)
            index += scalar.utf8.count
            utf16 += scalar.utf16.count
        }
        table[byteCount] = Int32(utf16)
        var out: [StyleSpan] = []
        out.reserveCapacity(spans.count)
        for s in spans where s.start >= 0 && s.start < s.end && s.end <= byteCount {
            let a = table[s.start], b = table[s.end]
            guard a >= 0, b > a else { continue }
            out.append(StyleSpan(range: NSRange(location: Int(a), length: Int(b - a)), kind: s.kind))
        }
        return out
    }

    // MARK: lines

    private static func isSpace(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }
    private static func isWord(_ c: UInt8) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c >= 0x80
    }

    /// The end of a block without its trailing line break(s).
    private static func contentEnd(_ b: [UInt8], _ start: Int, _ end: Int) -> Int {
        var e = end
        while e > start, b[e - 1] == 0x0A || b[e - 1] == 0x0D { e -= 1 }
        return e
    }

    /// Lines of [start, end) as (lineStart, lineContentEnd). CR, LF and CRLF all end a line.
    private static func lines(_ b: [UInt8], _ start: Int, _ end: Int) -> [(Int, Int)] {
        var out: [(Int, Int)] = []
        var s = start, i = start
        while i < end {
            if b[i] == 0x0A || b[i] == 0x0D {
                out.append((s, i))
                if b[i] == 0x0D, i + 1 < end, b[i + 1] == 0x0A { i += 1 }
                i += 1
                s = i
            } else { i += 1 }
        }
        if s < end { out.append((s, end)) }
        return out
    }

    // MARK: blocks

    private static func heading(_ b: [UInt8], _ start: Int, _ end: Int, _ out: inout [ByteSpan]) {
        var i = start
        while i < end, i - start < 3, b[i] == 0x20 { i += 1 }
        if i < end, b[i] == 0x23 {   // ATX: # to ######
            var n = 0
            while i + n < end, b[i + n] == 0x23 { n += 1 }
            guard n <= 6 else { return }
            out.append(ByteSpan(start: start, end: end, kind: .heading(level: n)))
            out.append(ByteSpan(start: i, end: i + n, kind: .marker))
            // An optional closing run of # is a symbol too.
            var e = end
            while e > i + n, b[e - 1] == 0x20 || b[e - 1] == 0x09 { e -= 1 }
            var c = e
            while c > i + n, b[c - 1] == 0x23 { c -= 1 }
            var inlineEnd = end
            if c < e, c > i + n, b[c - 1] == 0x20 || b[c - 1] == 0x09 {
                out.append(ByteSpan(start: c, end: e, kind: .marker))
                inlineEnd = c
            }
            scanInline(b, i + n, inlineEnd, &out)
            return
        }
        // Setext: the text lines, then a line of = or -.
        let all = lines(b, start, end)
        guard all.count >= 2, let last = all.last, last.0 < last.1 else { return }
        let level = b[last.0...].first(where: { $0 != 0x20 }) == 0x3D ? 1 : 2
        out.append(ByteSpan(start: start, end: all[all.count - 2].1, kind: .heading(level: level)))
        out.append(ByteSpan(start: last.0, end: last.1, kind: .marker))
    }

    private static func codeBlock(_ b: [UInt8], _ start: Int, _ end: Int, _ out: inout [ByteSpan]) {
        out.append(ByteSpan(start: start, end: end, kind: .codeBlock))
        let all = lines(b, start, end)
        guard let first = all.first, fenceLength(b, first.0, first.1) != nil else { return }   // indented code: no fences
        out.append(ByteSpan(start: first.0, end: first.1, kind: .marker))
        if all.count > 1, let last = all.last, fenceLength(b, last.0, last.1) != nil {
            out.append(ByteSpan(start: last.0, end: last.1, kind: .marker))
        }
    }

    /// The length of a code fence (three or more backticks or tildes) that starts this line, after up to 3 spaces.
    private static func fenceLength(_ b: [UInt8], _ start: Int, _ end: Int) -> Int? {
        var i = start
        while i < end, i - start < 3, b[i] == 0x20 { i += 1 }
        guard i < end, b[i] == 0x60 || b[i] == 0x7E else { return nil }
        let c = b[i]
        var n = 0
        while i + n < end, b[i + n] == c { n += 1 }
        return n >= 3 ? n : nil
    }

    /// Block quotes and lists: per line, dim the `>` marks, colour list bullets, keep fenced code plain-coloured,
    /// scan the rest for inline styles.
    private static func containerLines(_ b: [UInt8], _ start: Int, _ end: Int, quote: Bool, _ out: inout [ByteSpan]) {
        if quote { out.append(ByteSpan(start: start, end: end, kind: .quote)) }
        var inFence = false
        for (ls, le) in lines(b, start, end) {
            var i = ls
            // Markers can repeat on one line ("> - item", "1. > quote").
            markers: while i < le {
                while i < le, b[i] == 0x20 || b[i] == 0x09 { i += 1 }
                guard i < le else { break }
                if b[i] == 0x3E {
                    out.append(ByteSpan(start: i, end: i + 1, kind: .marker))
                    i += 1
                    if i < le, b[i] == 0x20 { i += 1 }
                } else if (b[i] == 0x2D || b[i] == 0x2A || b[i] == 0x2B), i + 1 < le, b[i + 1] == 0x20 || b[i + 1] == 0x09 {
                    out.append(ByteSpan(start: i, end: i + 1, kind: .listMarker))
                    i += 2
                } else if b[i] >= 0x30, b[i] <= 0x39 {
                    var j = i
                    while j < le, j - i < 9, b[j] >= 0x30, b[j] <= 0x39 { j += 1 }
                    if j < le, b[j] == 0x2E || b[j] == 0x29, j + 1 < le, b[j + 1] == 0x20 || b[j + 1] == 0x09 {
                        out.append(ByteSpan(start: i, end: j + 1, kind: .listMarker))
                        i = j + 2
                    } else { break markers }
                } else { break markers }
            }
            guard i < le else { continue }
            if fenceLength(b, i, le) != nil {
                inFence.toggle()
                out.append(ByteSpan(start: i, end: le, kind: .codeBlock))
                out.append(ByteSpan(start: i, end: le, kind: .marker))
            } else if inFence {
                out.append(ByteSpan(start: i, end: le, kind: .codeBlock))
            } else {
                scanInline(b, i, le, &out)
            }
        }
    }

    private static func table(_ b: [UInt8], _ start: Int, _ end: Int, _ out: inout [ByteSpan]) {
        for (n, line) in lines(b, start, end).enumerated() {
            if n == 1 { out.append(ByteSpan(start: line.0, end: line.1, kind: .marker)); continue }   // the --- row
            scanInline(b, line.0, line.1, &out)
            var i = line.0
            while i < line.1 {
                if b[i] == 0x5C { i += 2; continue }
                if b[i] == 0x7C { out.append(ByteSpan(start: i, end: i + 1, kind: .marker)) }
                i += 1
            }
        }
    }

    // MARK: inline

    private static func scanInline(_ b: [UInt8], _ from: Int, _ to: Int, _ out: inout [ByteSpan]) {
        var skip = Set<Int>()   // closing marks and link URLs that were already used
        // A search that found no closer up to some byte is not repeated by a later opener of the same kind: the scan
        // stays linear on text such as 100 000 unclosed `*`.
        var noCloserBefore: [Int: Int] = [:]
        var i = from
        while i < to {
            if skip.contains(i) { i += 1; continue }
            switch b[i] {
            case 0x5C:   // backslash: the next byte is plain
                i += 2
            case 0x60:   // `code`
                var n = 0
                while i + n < to, b[i + n] == 0x60 { n += 1 }
                let memoKey = 1000 + n
                var j = max(i + n, noCloserBefore[memoKey] ?? 0), close = -1
                let reach = min(to, i + window)
                while j < reach {
                    if b[j] == 0x60 {
                        var m = 0
                        while j + m < reach, b[j + m] == 0x60 { m += 1 }
                        if m == n { close = j; break }
                        j += m
                    } else { j += 1 }
                }
                if close >= 0 {
                    out.append(ByteSpan(start: i, end: close + n, kind: .inlineCode))
                    out.append(ByteSpan(start: i, end: i + n, kind: .marker))
                    out.append(ByteSpan(start: close, end: close + n, kind: .marker))
                    i = close + n
                } else {
                    noCloserBefore[memoKey] = max(reach, noCloserBefore[memoKey] ?? 0)
                    i += n
                }
            case 0x2A, 0x5F, 0x7E:   // * _ ~
                let c = b[i]
                var n = 0
                while i + n < to, b[i + n] == c { n += 1 }
                let len = (c == 0x7E) ? (n >= 2 ? 2 : 0) : (n >= 2 ? 2 : 1)
                let after = i + len
                guard len > 0, after < to, !isSpace(b[after]), !(c == 0x5F && i > from && isWord(b[i - 1])) else {
                    i += max(n, 1)
                    continue
                }
                let memoKey = Int(c) * 4 + len
                let reach = min(to, after + window)
                if let close = findClose(b, c, len, from: max(after + 1, noCloserBefore[memoKey] ?? 0), to: reach) {
                    let kind: StyleKind = c == 0x7E ? .strike : (len == 2 ? .bold : .italic)
                    out.append(ByteSpan(start: i, end: close + len, kind: kind))
                    out.append(ByteSpan(start: i, end: after, kind: .marker))
                    out.append(ByteSpan(start: close, end: close + len, kind: .marker))
                    skip.insert(close)
                    if len == 2 { skip.insert(close + 1) }
                    i = after
                } else {
                    noCloserBefore[memoKey] = max(reach, noCloserBefore[memoKey] ?? 0)
                    i += n
                }
            case 0x5B, 0x21:   // [text](url) and ![alt](url)
                var open = i
                if b[i] == 0x21 {
                    guard i + 1 < to, b[i + 1] == 0x5B else { i += 1; continue }
                    open = i + 1
                }
                var j = open + 1, depth = 1
                let reach = min(to, open + window)
                while j < reach {
                    if b[j] == 0x5C { j += 2; continue }
                    if b[j] == 0x5B { depth += 1 } else if b[j] == 0x5D { depth -= 1; if depth == 0 { break } }
                    j += 1
                }
                guard j < reach, depth == 0, j + 1 < to, b[j + 1] == 0x28 else { i += 1; continue }
                var k = j + 2, parens = 1
                let urlReach = min(to, j + urlWindow)
                while k < urlReach {
                    if b[k] == 0x5C { k += 2; continue }
                    if b[k] == 0x28 { parens += 1 } else if b[k] == 0x29 { parens -= 1; if parens == 0 { break } }
                    else if b[k] == 0x0A || b[k] == 0x0D { break }
                    k += 1
                }
                guard k < urlReach, parens == 0 else { i += 1; continue }
                if open + 1 < j { out.append(ByteSpan(start: open + 1, end: j, kind: .link)) }
                out.append(ByteSpan(start: i, end: open + 1, kind: .marker))
                out.append(ByteSpan(start: j, end: k + 1, kind: .marker))
                for p in j...k { skip.insert(p) }
                i = open + 1
            case 0x3C:   // <https://autolink>
                var k = i + 1
                while k < min(to, i + window), b[k] != 0x3E, !isSpace(b[k]), b[k] != 0x3C { k += 1 }
                if k < to, b[k] == 0x3E, hasLinkPrefix(b, i + 1, k) {
                    out.append(ByteSpan(start: i, end: k + 1, kind: .link))
                    i = k + 1
                } else { i += 1 }
            default:
                i += 1
            }
        }
    }

    private static func hasLinkPrefix(_ b: [UInt8], _ from: Int, _ to: Int) -> Bool {
        for prefix in ["http://", "https://", "mailto:"] {
            let p = Array(prefix.utf8)
            if to - from > p.count, Array(b[from..<(from + p.count)]) == p { return true }
        }
        return false
    }

    /// The closing mark of an emphasis that opened with `len` copies of `c`. A closer follows a non-space byte;
    /// an underscore closer is not followed by a letter or digit. A longer run inside a single-mark emphasis is nested.
    private static func findClose(_ b: [UInt8], _ c: UInt8, _ len: Int, from: Int, to: Int) -> Int? {
        var j = from
        while j < to {
            if b[j] == 0x5C { j += 2; continue }
            if b[j] == 0x60 {   // a code span inside: step over it
                var n = 0
                while j + n < to, b[j + n] == 0x60 { n += 1 }
                var k = j + n
                var jumped = false
                while k < to {
                    if b[k] == 0x60 {
                        var m = 0
                        while k + m < to, b[k + m] == 0x60 { m += 1 }
                        if m == n { j = k + m; jumped = true; break }
                        k += m
                    } else { k += 1 }
                }
                if !jumped { j += n }
                continue
            }
            if b[j] == c {
                var m = 0
                while j + m < to, b[j + m] == c { m += 1 }
                let closes = len == 2 ? m >= 2 : m == 1
                if closes, !isSpace(b[j - 1]), !(c == 0x5F && j + len < to && isWord(b[j + len])) { return j }
                j += m
                continue
            }
            j += 1
        }
        return nil
    }

    // MARK: apply (main thread)

    static var baseFont: NSFont { NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular) }
    static var baseAttributes: [NSAttributedString.Key: Any] { [.font: baseFont, .foregroundColor: NSColor.textColor] }

    private static func headingScale(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 1.6
        case 2: return 1.4
        case 3: return 1.2
        default: return 1.1
        }
    }

    /// Writes the style attributes. Only attributes change: the characters, the selection and the undo history stay
    /// as they are. Spans outside the storage are ignored.
    @MainActor
    static func apply(_ spans: [StyleSpan], to storage: NSTextStorage) {
        let length = storage.length
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: NSRange(location: 0, length: length))
        for span in spans where NSMaxRange(span.range) <= length {
            let r = span.range
            switch span.kind {
            case .heading(let level):
                let size = NSFont.systemFontSize * headingScale(level)
                storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size, weight: .bold), range: r)
            case .marker, .rule:
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: r)
            case .listMarker:
                storage.addAttribute(.foregroundColor, value: NSColor.controlAccentColor, range: r)
            case .bold:
                storage.enumerateAttribute(.font, in: r, options: []) { value, sub, _ in
                    let size = (value as? NSFont)?.pointSize ?? NSFont.systemFontSize
                    storage.addAttribute(.font, value: NSFont.monospacedSystemFont(ofSize: size, weight: .bold), range: sub)
                }
            case .italic:
                storage.addAttribute(.obliqueness, value: 0.2, range: r)
            case .strike:
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            case .inlineCode:
                storage.addAttribute(.foregroundColor, value: NSColor.systemPink, range: r)
                storage.addAttribute(.backgroundColor, value: NSColor.quaternarySystemFill, range: r)
            case .codeBlock:
                storage.addAttribute(.foregroundColor, value: NSColor.systemTeal, range: r)
                storage.addAttribute(.backgroundColor, value: NSColor.quaternarySystemFill, range: r)
            case .link:
                storage.addAttribute(.foregroundColor, value: NSColor.linkColor, range: r)
                storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: r)
            case .quote:
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: r)
            }
        }
        storage.endEditing()
    }

    /// Back to plain (no structure, for example a document the parser refused).
    @MainActor
    static func clear(_ storage: NSTextStorage) { apply([], to: storage) }
}
