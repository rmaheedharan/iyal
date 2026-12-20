// M1-17: copied unchanged (apart from `public` and this header) from the SPK-MD spike tiling layer
// (spike/md-01 dd3efc3, Spikes/SPK-MD/Sources/SPKMD/Scanner.swift). TEST ORACLE ONLY: it builds the tiles the
// position mapper needs in these tests. The product tiling layer is M1-19 (source-aware model).

// SPK-MD-01/02 spike: minimal byte-span block scanner.
// Every line (CR, LF or CRLF terminated) belongs to exactly one block, so the
// top-level spans tile [0, n) by construction. No String is used anywhere.
// Inline syntax is NOT analysed. This is a block skeleton, not a CommonMark
// conformant parser (see REPORT.md, "Scanner limits").

enum BlockKind: String, Sendable, CaseIterable {
    case bom, frontMatter, blank, atxHeading, setextHeading, paragraph
    case footnoteDefinition, fencedCode, indentedCode, blockQuote
    case list, listItem, htmlBlock, thematicBreak, table
}

struct Span: Sendable, Equatable {
    var start: Int
    var end: Int
    var kind: BlockKind
    var children: [Span]
    init(start: Int, end: Int, kind: BlockKind, children: [Span] = []) {
        self.start = start; self.end = end; self.kind = kind; self.children = children
    }
    var range: Range<Int> { start..<end }
}

struct SourceDocument: Sendable {
    let bytes: [UInt8]
    let blocks: [Span]

    init(bytes: [UInt8]) {
        self.bytes = bytes
        self.blocks = bytes.withUnsafeBufferPointer { var s = BlockScanner(bytes: $0); return s.scan() }
    }

    /// Serializer: emits each span's bytes verbatim, in order. It does NOT return
    /// `bytes` wholesale, so INV-1 genuinely exercises the tiling.
    func serialize() -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        for b in blocks { out.append(contentsOf: bytes[b.start..<b.end]) }
        return out
    }

    /// Span replacement (the only edit primitive in ADR-007). Result is re-parsed.
    func replacing(_ range: Range<Int>, with new: [UInt8]) -> SourceDocument {
        var nb = [UInt8]()
        nb.reserveCapacity(bytes.count - range.count + new.count)
        nb.append(contentsOf: bytes[0..<range.lowerBound])
        nb.append(contentsOf: new)
        nb.append(contentsOf: bytes[range.upperBound...])
        return SourceDocument(bytes: nb)
    }
}

// MARK: - Scanner

struct Line { var start: Int; var contentEnd: Int; var end: Int }

struct ListMarker {
    var indent: Int          // column of marker
    var kind: UInt8          // bullet char, or '.' / ')' for ordered
    var ordered: Bool
    var number: Int
    var contentIndent: Int   // column where item content starts
    var empty: Bool          // nothing after the marker
}

struct BlockScanner {
    let b: UnsafeBufferPointer<UInt8>
    var lines: [Line] = []
    var bodyStart = 0

    init(bytes: UnsafeBufferPointer<UInt8>) { self.b = bytes }

    // character constants
    static let sp: UInt8 = 0x20, tab: UInt8 = 0x09, lf: UInt8 = 0x0A, cr: UInt8 = 0x0D
    static let gt = UInt8(ascii: ">"), hash = UInt8(ascii: "#"), dash = UInt8(ascii: "-")
    static let star = UInt8(ascii: "*"), under = UInt8(ascii: "_"), plus = UInt8(ascii: "+")
    static let eq = UInt8(ascii: "="), tick = UInt8(ascii: "`"), tilde = UInt8(ascii: "~")
    static let lt = UInt8(ascii: "<"), pipe = UInt8(ascii: "|"), colon = UInt8(ascii: ":")

    mutating func scan() -> [Span] {
        let n = b.count
        var out = [Span]()
        if n == 0 { return out }
        if n >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF {
            bodyStart = 3
            out.append(Span(start: 0, end: 3, kind: .bom))
        }
        buildLines()
        var i = 0
        // YAML front matter at the first body line.
        if lines.count > 1, isDashesLine(0, "---") {
            var j = 1
            while j < lines.count {
                if isDashesLine(j, "---") || isDashesLine(j, "...") { break }
                j += 1
            }
            if j < lines.count {
                out.append(Span(start: lines[0].start, end: lines[j].end, kind: .frontMatter))
                i = j + 1
            }
        }
        while i < lines.count {
            let (span, next) = block(at: i)
            out.append(span)
            i = next
        }
        return out
    }

    mutating func buildLines() {
        let n = b.count
        var s = bodyStart
        var i = bodyStart
        lines.reserveCapacity(n / 40 + 4)
        while i < n {
            let c = b[i]
            if c == Self.lf {
                lines.append(Line(start: s, contentEnd: i, end: i + 1)); i += 1; s = i
            } else if c == Self.cr {
                if i + 1 < n && b[i + 1] == Self.lf {
                    lines.append(Line(start: s, contentEnd: i, end: i + 2)); i += 2
                } else {
                    lines.append(Line(start: s, contentEnd: i, end: i + 1)); i += 1
                }
                s = i
            } else { i += 1 }
        }
        if s < n { lines.append(Line(start: s, contentEnd: n, end: n)) }
    }

    // MARK: line helpers

    /// (column of first non-ws byte, index of it). Tabs advance to multiples of 4.
    func indent(_ li: Int) -> (col: Int, pos: Int) {
        let l = lines[li]
        var col = 0, p = l.start
        while p < l.contentEnd {
            let c = b[p]
            if c == Self.sp { col += 1 } else if c == Self.tab { col += 4 - col % 4 } else { break }
            p += 1
        }
        return (col, p)
    }
    func isBlank(_ li: Int) -> Bool { indent(li).pos == lines[li].contentEnd }

    func restIsWS(from p: Int, _ li: Int) -> Bool {
        var q = p
        while q < lines[li].contentEnd {
            if b[q] != Self.sp && b[q] != Self.tab { return false }
            q += 1
        }
        return true
    }

    func isDashesLine(_ li: Int, _ s: StaticString) -> Bool {
        let l = lines[li]
        let len = s.utf8CodeUnitCount
        guard l.contentEnd - l.start >= len else { return false }
        let p = s.utf8Start
        for k in 0..<len where b[l.start + k] != p[k] { return false }
        return restIsWS(from: l.start + len, li)
    }

    func fenceOpen(_ li: Int) -> (ch: UInt8, len: Int)? {
        let (col, p) = indent(li)
        guard col < 4, p < lines[li].contentEnd else { return nil }
        let ch = b[p]
        guard ch == Self.tick || ch == Self.tilde else { return nil }
        var q = p
        while q < lines[li].contentEnd && b[q] == ch { q += 1 }
        let len = q - p
        guard len >= 3 else { return nil }
        if ch == Self.tick { // info string may not contain a backtick
            var r = q
            while r < lines[li].contentEnd { if b[r] == Self.tick { return nil }; r += 1 }
        }
        return (ch, len)
    }

    func fenceClose(_ li: Int, _ ch: UInt8, _ len: Int) -> Bool {
        let (col, p) = indent(li)
        guard col < 4 else { return false }
        var q = p
        while q < lines[li].contentEnd && b[q] == ch { q += 1 }
        return q - p >= len && restIsWS(from: q, li)
    }

    func isATX(_ li: Int) -> Bool {
        let (col, p) = indent(li)
        guard col < 4, p < lines[li].contentEnd, b[p] == Self.hash else { return false }
        var q = p
        while q < lines[li].contentEnd && b[q] == Self.hash { q += 1 }
        guard q - p <= 6 else { return false }
        return q == lines[li].contentEnd || b[q] == Self.sp || b[q] == Self.tab
    }

    func isThematic(_ li: Int) -> Bool {
        let (col, p) = indent(li)
        guard col < 4, p < lines[li].contentEnd else { return false }
        let ch = b[p]
        guard ch == Self.dash || ch == Self.star || ch == Self.under else { return false }
        var count = 0
        var q = p
        while q < lines[li].contentEnd {
            let c = b[q]
            if c == ch { count += 1 } else if c != Self.sp && c != Self.tab { return false }
            q += 1
        }
        return count >= 3
    }

    func isSetextUnderline(_ li: Int) -> Bool {
        let (col, p) = indent(li)
        guard col < 4, p < lines[li].contentEnd else { return false }
        let ch = b[p]
        guard ch == Self.eq || ch == Self.dash else { return false }
        var q = p
        while q < lines[li].contentEnd && b[q] == ch { q += 1 }
        return restIsWS(from: q, li)
    }

    func isQuote(_ li: Int) -> Bool {
        let (col, p) = indent(li)
        return col < 4 && p < lines[li].contentEnd && b[p] == Self.gt
    }

    func listMarker(_ li: Int) -> ListMarker? {
        let (col, p) = indent(li)
        let l = lines[li]
        guard col < 4, p < l.contentEnd else { return nil }
        var q = p
        var kind: UInt8
        var ordered = false
        var number = 0
        let c = b[p]
        if c == Self.dash || c == Self.star || c == Self.plus {
            kind = c; q = p + 1
        } else if c >= 0x30 && c <= 0x39 {
            while q < l.contentEnd && b[q] >= 0x30 && b[q] <= 0x39 && q - p < 10 {
                number = number &* 10 &+ Int(b[q] - 0x30); q += 1
            }
            guard q - p <= 9, q < l.contentEnd, b[q] == UInt8(ascii: ".") || b[q] == UInt8(ascii: ")") else { return nil }
            kind = b[q]; ordered = true; q += 1
        } else { return nil }
        let width = q - p
        if q == l.contentEnd {
            return ListMarker(indent: col, kind: kind, ordered: ordered, number: number,
                              contentIndent: col + width + 1, empty: true)
        }
        guard b[q] == Self.sp || b[q] == Self.tab else { return nil }
        var spaces = 0, cc = col + width, r = q
        while r < l.contentEnd && (b[r] == Self.sp || b[r] == Self.tab) {
            let adv = b[r] == Self.tab ? 4 - cc % 4 : 1
            spaces += adv; cc += adv; r += 1
        }
        if r == l.contentEnd {
            return ListMarker(indent: col, kind: kind, ordered: ordered, number: number,
                              contentIndent: col + width + 1, empty: true)
        }
        let ci = spaces >= 5 ? col + width + 1 : col + width + spaces
        return ListMarker(indent: col, kind: kind, ordered: ordered, number: number, contentIndent: ci, empty: false)
    }

    // HTML block start types 1...7 (nil if none).
    func htmlStart(_ li: Int) -> Int? {
        let (col, p) = indent(li)
        let e = lines[li].contentEnd
        guard col < 4, p < e, b[p] == Self.lt else { return nil }
        func lower(_ x: UInt8) -> UInt8 { (x >= 0x41 && x <= 0x5A) ? x + 32 : x }
        func hasPrefix(_ s: StaticString, at q: Int) -> Bool {
            let n = s.utf8CodeUnitCount; let sp = s.utf8Start
            guard q + n <= e else { return false }
            for k in 0..<n where lower(b[q + k]) != sp[k] { return false }
            return true
        }
        func tagEnds(at q: Int) -> Bool { q >= e || b[q] == Self.sp || b[q] == Self.tab || b[q] == UInt8(ascii: ">") }
        for t: StaticString in ["script", "pre", "style", "textarea"] {
            if hasPrefix("<", at: p), hasPrefix(t, at: p + 1), tagEnds(at: p + 1 + t.utf8CodeUnitCount) { return 1 }
        }
        if hasPrefix("<!--", at: p) { return 2 }
        if hasPrefix("<?", at: p) { return 3 }
        if hasPrefix("<![cdata[", at: p) { return 5 }
        if p + 2 < e, b[p + 1] == UInt8(ascii: "!"), lower(b[p + 2]) >= 0x61, lower(b[p + 2]) <= 0x7A { return 4 }
        // tag name
        var q = p + 1
        if q < e && b[q] == UInt8(ascii: "/") { q += 1 }
        let nameStart = q
        while q < e, (lower(b[q]) >= 0x61 && lower(b[q]) <= 0x7A) || (b[q] >= 0x30 && b[q] <= 0x39) || b[q] == Self.dash { q += 1 }
        guard q > nameStart, lower(b[nameStart]) >= 0x61, lower(b[nameStart]) <= 0x7A else { return nil }
        var name = [UInt8]()
        for k in nameStart..<q { name.append(lower(b[k])) }
        if Self.blockTags.contains(name) {
            if tagEnds(at: q) || (q + 1 < e && b[q] == UInt8(ascii: "/") && b[q + 1] == UInt8(ascii: ">")) { return 6 }
        }
        // type 7: a whole line that is one complete-looking tag
        var last = e - 1
        while last > p, b[last] == Self.sp || b[last] == Self.tab { last -= 1 }
        if b[last] == UInt8(ascii: ">") {
            var k = q, ok = true
            while k < last { if b[k] == Self.lt { ok = false; break }; k += 1 }
            if ok { return 7 }
        }
        return nil
    }

    static let blockTags: Set<[UInt8]> = Set([
        "address", "article", "aside", "base", "basefont", "blockquote", "body", "caption", "center", "col",
        "colgroup", "dd", "details", "dialog", "dir", "div", "dl", "dt", "fieldset", "figcaption", "figure",
        "footer", "form", "frame", "frameset", "h1", "h2", "h3", "h4", "h5", "h6", "head", "header", "hr",
        "html", "iframe", "legend", "li", "link", "main", "menu", "menuitem", "nav", "noframes", "ol",
        "optgroup", "option", "p", "param", "search", "section", "summary", "table", "tbody", "td", "tfoot",
        "th", "thead", "title", "tr", "track", "ul",
    ].map { Array($0.utf8) })

    func lineContains(_ li: Int, _ s: StaticString) -> Bool {
        let n = s.utf8CodeUnitCount, sp = s.utf8Start
        let l = lines[li]
        if l.contentEnd - l.start < n { return false }
        var q = l.start
        while q + n <= l.contentEnd {
            var m = true
            for k in 0..<n {
                var c = b[q + k]; if c >= 0x41 && c <= 0x5A { c += 32 }
                if c != sp[k] { m = false; break }
            }
            if m { return true }
            q += 1
        }
        return false
    }

    func isTableDelimiter(_ li: Int) -> Bool {
        let l = lines[li]
        var sawDash = false, sawPipe = false
        var p = l.start
        while p < l.contentEnd {
            let c = b[p]
            switch c {
            case Self.dash: sawDash = true
            case Self.pipe: sawPipe = true
            case Self.colon, Self.sp, Self.tab: break
            default: return false
            }
            p += 1
        }
        return sawDash && sawPipe
    }
    func hasPipe(_ li: Int) -> Bool {
        var p = lines[li].start
        while p < lines[li].contentEnd { if b[p] == Self.pipe { return true }; p += 1 }
        return false
    }

    func footnoteDefStart(_ li: Int) -> Bool {
        let (col, p) = indent(li)
        let e = lines[li].contentEnd
        guard col < 4, p + 4 < e, b[p] == UInt8(ascii: "["), b[p + 1] == UInt8(ascii: "^") else { return false }
        var q = p + 2
        while q < e, b[q] != UInt8(ascii: "]"), b[q] != Self.sp, b[q] != Self.tab { q += 1 }
        return q > p + 2 && q + 1 < e && b[q] == UInt8(ascii: "]") && b[q + 1] == Self.colon
    }

    /// Can line `li` interrupt a paragraph (or end a lazy continuation)?
    func interruptsParagraph(_ li: Int) -> Bool {
        if isATX(li) || fenceOpen(li) != nil || isThematic(li) || isQuote(li) { return true }
        if let h = htmlStart(li), h <= 6 { return true }
        if let m = listMarker(li), !m.empty, !m.ordered || m.number == 1 { return true }
        return false
    }

    func nextNonBlank(after li: Int) -> Int? {
        var k = li + 1
        while k < lines.count { if !isBlank(k) { return k }; k += 1 }
        return nil
    }

    // MARK: block dispatch

    func block(at i: Int) -> (Span, Int) {
        let l = lines[i]
        func span(_ kind: BlockKind, to endLine: Int, children: [Span] = []) -> (Span, Int) {
            (Span(start: l.start, end: lines[endLine].end, kind: kind, children: children), endLine + 1)
        }
        let (col, _) = indent(i)

        if isBlank(i) {
            var j = i
            while j + 1 < lines.count && isBlank(j + 1) { j += 1 }
            return span(.blank, to: j)
        }
        if col >= 4 {
            var j = i, lastCode = i
            while j + 1 < lines.count {
                if isBlank(j + 1) { j += 1; continue }
                if indent(j + 1).col >= 4 { j += 1; lastCode = j } else { break }
            }
            return span(.indentedCode, to: lastCode)
        }
        if let f = fenceOpen(i) {
            var j = i + 1
            while j < lines.count {
                if fenceClose(j, f.ch, f.len) { return span(.fencedCode, to: j) }
                j += 1
            }
            return span(.fencedCode, to: lines.count - 1) // unterminated: runs to EOF
        }
        if isATX(i) { return span(.atxHeading, to: i) }
        if isThematic(i) { return span(.thematicBreak, to: i) }
        if isQuote(i) {
            var j = i
            while j + 1 < lines.count {
                if isBlank(j + 1) { break }
                if isQuote(j + 1) || !interruptsParagraph(j + 1) { j += 1 } else { break }
            }
            return span(.blockQuote, to: j)
        }
        if let m = listMarker(i) { return parseList(i, m) }
        if let h = htmlStart(i) {
            var j = i
            switch h {
            case 1, 2, 3, 4, 5:
                let ends: StaticString = h == 2 ? "-->" : h == 3 ? "?>" : h == 5 ? "]]>" : ">"
                func closes(_ k: Int) -> Bool {
                    if h == 1 {
                        return lineContains(k, "</script>") || lineContains(k, "</pre>")
                            || lineContains(k, "</style>") || lineContains(k, "</textarea>")
                    }
                    return lineContains(k, ends)
                }
                // For types 2..5 the end marker may be on the start line itself; search from there.
                // (For type 2/3/5 the start marker overlaps neither end marker.)
                while j < lines.count && !closes(j) { j += 1 }
                if j >= lines.count { j = lines.count - 1 }
            default:
                while j + 1 < lines.count && !isBlank(j + 1) { j += 1 }
            }
            return span(.htmlBlock, to: j)
        }
        if hasPipe(i), i + 1 < lines.count, isTableDelimiter(i + 1) {
            var j = i + 1
            while j + 1 < lines.count && !isBlank(j + 1) && !interruptsParagraph(j + 1) { j += 1 }
            return span(.table, to: j)
        }
        if footnoteDefStart(i) {
            var j = i
            while j + 1 < lines.count {
                if isBlank(j + 1) {
                    if let k = nextNonBlank(after: j + 1), indent(k).col >= 4 { j = k } else { break }
                } else if !interruptsParagraph(j + 1) { j += 1 } else { break }
            }
            return span(.footnoteDefinition, to: j)
        }
        // paragraph / setext heading
        var j = i
        while j + 1 < lines.count {
            let k = j + 1
            if isBlank(k) { break }
            if isSetextUnderline(k) { return span(.setextHeading, to: k) }
            if interruptsParagraph(k) { break }
            j = k
        }
        return span(.paragraph, to: j)
    }

    func parseList(_ first: Int, _ firstMarker: ListMarker) -> (Span, Int) {
        var items = [Span]()
        var cur = first
        var m = firstMarker
        var lastLine = first
        while true {
            var j = cur + 1
            while j < lines.count {
                if isBlank(j) {
                    if m.empty && j == cur + 1 { break }
                    guard let k = nextNonBlank(after: j) else { break }
                    if indent(k).col >= m.contentIndent { j = k + 1; continue }
                    break
                }
                if indent(j).col >= m.contentIndent { j += 1; continue }
                if listMarker(j) != nil { break }
                if interruptsParagraph(j) { break }
                j += 1 // lazy continuation
            }
            // j is exclusive end of the item's non-trailing-blank content
            var lastNB = j - 1
            while lastNB > cur && isBlank(lastNB) { lastNB -= 1 }
            // sibling item?
            let k: Int? = j < lines.count ? (isBlank(j) ? nextNonBlank(after: j) : j) : nil
            if let k, let nm = listMarker(k), nm.kind == m.kind, nm.ordered == m.ordered, !isThematic(k) {
                items.append(Span(start: lines[cur].start, end: lines[k - 1].end, kind: .listItem))
                cur = k; m = nm; lastLine = k
                continue
            }
            items.append(Span(start: lines[cur].start, end: lines[lastNB].end, kind: .listItem))
            lastLine = lastNB
            break
        }
        return (Span(start: lines[first].start, end: lines[lastLine].end, kind: .list, children: items), lastLine + 1)
    }
}
