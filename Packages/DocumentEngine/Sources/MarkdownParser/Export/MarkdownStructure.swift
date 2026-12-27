import Foundation

// A small reader of the Markdown structure for the DOCX export (TD018-DOCX-001, fidelity level F1).
//
// It is a second reader next to cmark-gfm: the cmark wrapper reports node types and positions only (no heading
// level, list kind, link address or table cells). When the shim reports those facts, this file can be replaced by a
// reader that walks the cmark tree (owner/lead decision 2026-12-27: Arul chose this reader first because it is
// testable on Linux and needs no parser file change). It reads only what the export needs and keeps everything it
// does not understand as plain text, counted in `ExportReport`. It never changes the source.

public indirect enum Inline: Equatable, Sendable {
    case text(String)
    case code(String)
    case emphasis([Inline])
    case strong([Inline])
    case strike([Inline])
    case link([Inline], destination: String)
    case image(alt: String, destination: String)
    case lineBreak
}

public struct ListItem: Equatable, Sendable {
    /// nil: an ordinary item. true / false: a task item that is done / not done.
    public var checked: Bool?
    public var blocks: [Block]
}

public enum TableAlignment: Equatable, Sendable { case none, left, center, right }

public indirect enum Block: Equatable, Sendable {
    case paragraph([Inline])
    case heading(level: Int, [Inline])
    case code(language: String?, text: String)
    case quote([Block])
    case list(ordered: Bool, start: Int, items: [ListItem])
    case table(alignments: [TableAlignment], header: [[Inline]], rows: [[[Inline]]])
    case rule
}

/// What the export kept only as text, so the user can be told (FR-EXP-005 wording style).
public struct ExportReport: Equatable, Sendable {
    public var diagrams = 0
    public var math = 0
    public var footnotes = 0
    public var html = 0
    public var remoteImages = 0
    public var missingImages = 0
    public var relativeLinks = 0
    public var cutOff = false

    public init() {}

    /// Short lines for the user, in the order above. Empty when everything was exported fully.
    public var lines: [String] {
        var l: [String] = []
        if diagrams > 0 { l.append("\(diagrams) diagram(s) (Mermaid) are shown as text.") }
        if math > 0 { l.append("\(math) math block(s) are shown as text.") }
        if footnotes > 0 { l.append("\(footnotes) footnote(s) are shown as text.") }
        if html > 0 { l.append("\(html) piece(s) of HTML are shown as text.") }
        if remoteImages > 0 { l.append("\(remoteImages) image(s) on the web were not loaded; their description is shown.") }
        if missingImages > 0 { l.append("\(missingImages) image(s) could not be used (missing, too big or not PNG, JPEG or GIF); their description is shown.") }
        if relativeLinks > 0 { l.append("\(relativeLinks) link(s) to other files are shown as text with the path.") }
        if cutOff { l.append("The document is very large or very deep; the rest was left out.") }
        return l
    }
}

public enum MarkdownStructure {
    public static let maxBytes = 5 * 1024 * 1024
    public static let maxDepth = 24
    public static let maxBlocks = 200_000

    /// Reads the document. Input over `maxBytes` is cut (and said in the report).
    public static func read(_ bytes: [UInt8], report: inout ExportReport) -> [Block] {
        var b = bytes
        if b.count > maxBytes { b = Array(b[0..<maxBytes]); report.cutOff = true }
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { b.removeFirst(3) }
        let text = String(decoding: b, as: UTF8.self)
        // split on scalars: "\r\n" is one Character in Swift, so a split on Characters would not see the "\n"
        var lines = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { l -> String in
            var u = l
            if u.last == "\r" { u = u.dropLast() }
            return String(String.UnicodeScalarView(u))
        }
        lines = skipFrontMatter(lines)
        let (rest, definitions) = takeDefinitions(lines)
        var reader = Reader(report: report)
        reader.definitions = definitions
        lines = rest
        let blocks = reader.blocks(lines, depth: 0)
        report = reader.report
        return blocks
    }

    static let maxDefinitions = 10_000

    /// Link reference definitions (`[id]: address "title"`): taken out of the text and kept by their folded label.
    /// Only at the top level (not in quotes or lists), only where a paragraph does not run on, never in a code fence,
    /// a `$$` math block or an indented (4 or more spaces) code block.
    /// The first definition of a label wins. A title on the next line is not read (the line stays text).
    static func takeDefinitions(_ lines: [String]) -> ([String], [String: String]) {
        var kept: [String] = []
        var defs: [String: String] = [:]
        var fence: Reader.Fence?
        var inMath = false          // inside a "$$" block
        var afterBlank = true       // the line before is blank, a definition, or there is none
        for line in lines {
            let ind = indent(line)
            let body = trimmed(line)
            if inMath {
                if body == "$$" { inMath = false }
                kept.append(line); afterBlank = false; continue
            }
            if ind < 4, body == "$$" { inMath = true; kept.append(line); afterBlank = false; continue }
            if let f = fence {
                if ind < 4, Reader.fenceCloses(body, f) { fence = nil }
                kept.append(line); afterBlank = false; continue
            }
            if ind < 4, let f = Reader.fenceOpen(body) { fence = f; kept.append(line); afterBlank = false; continue }
            if isBlank(line) { kept.append(line); afterBlank = true; continue }
            if afterBlank, ind < 4, let (label, dest) = definition(body) {
                if defs.count < maxDefinitions, defs[MarkdownInlines.foldLabel(label)] == nil {
                    defs[MarkdownInlines.foldLabel(label)] = dest
                }
                continue   // a definition leaves `afterBlank` as it was: another may follow
            }
            kept.append(line); afterBlank = false
        }
        return (kept, defs)
    }

    /// `[label]: destination "title"` on one line, or nil.
    static func definition(_ body: String) -> (String, String)? {
        guard body.hasPrefix("["), let close = body.range(of: "]:") else { return nil }
        let label = String(body[body.index(after: body.startIndex)..<close.lowerBound])
        guard !label.isEmpty, label.count <= 999, !label.hasPrefix("^"), !label.contains("["), !label.contains("]"),
              !label.contains("\\"), label.contains(where: { $0 != " " && $0 != "\t" }) else { return nil }
        var rest = Substring(body[close.upperBound...]).drop(while: { $0 == " " || $0 == "\t" })
        var dest = ""
        if rest.first == "<" {
            guard let end = rest.firstIndex(of: ">") else { return nil }
            dest = String(rest[rest.index(after: rest.startIndex)..<end])
            if dest.contains("<") { return nil }
            rest = rest[rest.index(after: end)...]
        } else {
            let token = rest.prefix(while: { $0 != " " && $0 != "\t" })
            dest = String(token)
            rest = rest.dropFirst(token.count)
        }
        guard !dest.isEmpty, dest.count <= 4096 else { return nil }
        let tail = trimmed(String(rest))
        if !tail.isEmpty {
            guard let open = tail.first, let closeChar: Character = open == "\"" ? "\"" : open == "'" ? "'" : open == "(" ? ")" : nil,
                  tail.count >= 2, tail.last == closeChar else { return nil }
            guard rest.first == " " || rest.first == "\t" else { return nil }
        }
        return (label, dest)
    }

    private static func skipFrontMatter(_ lines: [String]) -> [String] {
        guard lines.first == "---" else { return lines }
        for i in 1..<lines.count where lines[i] == "---" || lines[i] == "..." { return Array(lines[(i + 1)...]) }
        return lines
    }

    // MARK: line helpers

    static func indent(_ s: String) -> Int {
        var n = 0
        for c in s { if c == " " { n += 1 } else if c == "\t" { n += 4 - n % 4 } else { break } }
        return n
    }

    static func isBlank(_ s: String) -> Bool { s.allSatisfy { $0 == " " || $0 == "\t" } }

    /// Takes `n` columns of leading white space off a line.
    static func dropIndent(_ s: String, _ n: Int) -> String {
        var cols = 0
        var idx = s.startIndex
        while idx < s.endIndex, cols < n {
            let c = s[idx]
            if c == " " { cols += 1 } else if c == "\t" {
                let w = 4 - cols % 4
                if cols + w > n { break }
                cols += w
            } else { break }
            idx = s.index(after: idx)
        }
        return String(s[idx...])
    }

    static func trimmed(_ s: String) -> String {
        var a = Substring(s)
        while let f = a.first, f == " " || f == "\t" { a = a.dropFirst() }
        while let l = a.last, l == " " || l == "\t" { a = a.dropLast() }
        return String(a)
    }

    struct Reader {
        var report: ExportReport
        var definitions: [String: String] = [:]
        var made = 0

        mutating func blocks(_ lines: [String], depth: Int) -> [Block] {
            var out: [Block] = []
            if depth > MarkdownStructure.maxDepth {
                report.cutOff = true
                let t = lines.joined(separator: "\n")
                if !MarkdownStructure.isBlank(t) { out.append(.paragraph([.text(t)])) }
                return out
            }
            var para: [String] = []
            var i = 0
            func flush(_ me: inout Reader) {
                guard !para.isEmpty else { return }
                let text = para.map { MarkdownStructure.trimmed($0) }.joined(separator: "\n")
                para = []
                if text.hasPrefix("[^"), let close = text.range(of: "]:"), close.lowerBound > text.index(text.startIndex, offsetBy: 2) {
                    me.report.footnotes += 1
                }
                out.append(.paragraph(MarkdownInlines.parse(text, report: &me.report, definitions: me.definitions)))
            }
            while i < lines.count {
                made += 1
                if made > MarkdownStructure.maxBlocks { report.cutOff = true; break }
                let line = lines[i]
                if MarkdownStructure.isBlank(line) { flush(&self); i += 1; continue }
                let ind = MarkdownStructure.indent(line)
                let body = MarkdownStructure.trimmed(line)

                // setext underline turns the paragraph above into a heading
                if !para.isEmpty, ind < 4, let level = Self.setext(body) {
                    let text = para.map { MarkdownStructure.trimmed($0) }.joined(separator: "\n")
                    para = []
                    out.append(.heading(level: level, MarkdownInlines.parse(text, report: &report, definitions: definitions)))
                    i += 1; continue
                }
                if ind >= 4, para.isEmpty {
                    var code: [String] = []
                    var j = i
                    while j < lines.count, MarkdownStructure.isBlank(lines[j]) || MarkdownStructure.indent(lines[j]) >= 4 {
                        code.append(MarkdownStructure.dropIndent(lines[j], 4)); j += 1
                    }
                    while let l = code.last, MarkdownStructure.isBlank(l) { code.removeLast() }
                    out.append(.code(language: nil, text: code.joined(separator: "\n")))
                    i = j; continue
                }
                if ind < 4 {
                    if let fence = Self.fenceOpen(body) {
                        flush(&self)
                        var code: [String] = []
                        var j = i + 1
                        while j < lines.count {
                            let t = MarkdownStructure.trimmed(lines[j])
                            if MarkdownStructure.indent(lines[j]) < 4, Self.fenceCloses(t, fence) { break }
                            code.append(MarkdownStructure.dropIndent(lines[j], ind)); j += 1
                        }
                        if fence.language?.lowercased() == "mermaid" { report.diagrams += 1 }
                        out.append(.code(language: fence.language, text: code.joined(separator: "\n")))
                        i = min(j + 1, lines.count); continue
                    }
                    if let (level, text) = Self.atx(body) {
                        flush(&self)
                        out.append(.heading(level: level, MarkdownInlines.parse(text, report: &report, definitions: definitions)))
                        i += 1; continue
                    }
                    if Self.isRule(body) { flush(&self); out.append(.rule); i += 1; continue }
                    if body == "$$" || (body.hasPrefix("$$") && body.hasSuffix("$$") && body.count > 4) {
                        flush(&self)
                        var math: [String] = []
                        var j = i + 1
                        if body == "$$" {
                            while j < lines.count, MarkdownStructure.trimmed(lines[j]) != "$$" { math.append(lines[j]); j += 1 }
                            j += 1
                        } else { math.append(String(body.dropFirst(2).dropLast(2))); }
                        report.math += 1
                        out.append(.code(language: nil, text: math.joined(separator: "\n")))
                        i = body == "$$" ? min(j, lines.count) : i + 1; continue
                    }
                    if body.hasPrefix(">") {
                        flush(&self)
                        var inner: [String] = []
                        var j = i
                        while j < lines.count {
                            let l = lines[j]
                            let t = MarkdownStructure.trimmed(l)
                            if MarkdownStructure.indent(l) < 4, t.hasPrefix(">") {
                                var s = Substring(MarkdownStructure.dropIndent(l, MarkdownStructure.indent(l)))
                                s = s.dropFirst()
                                if s.first == " " { s = s.dropFirst() }
                                inner.append(String(s))
                            } else if !t.isEmpty, !inner.isEmpty, !MarkdownStructure.isBlank(inner.last!), Self.continuesParagraph(l) {
                                inner.append(l)
                            } else { break }
                            j += 1
                        }
                        out.append(.quote(blocks(inner, depth: depth + 1)))
                        i = j; continue
                    }
                    if let marker = Self.listMarker(line) {
                        flush(&self)
                        let (block, next) = list(lines, from: i, first: marker, depth: depth)
                        out.append(block)
                        i = next; continue
                    }
                    if body.hasPrefix("<"), Self.startsHTML(body) {
                        flush(&self)
                        var html: [String] = []
                        var j = i
                        let comment = body.hasPrefix("<!--")
                        while j < lines.count {
                            if !comment, MarkdownStructure.isBlank(lines[j]) { break }
                            html.append(lines[j]); j += 1
                            if comment, html.last!.contains("-->") { break }
                        }
                        report.html += 1
                        out.append(.paragraph([.text(html.joined(separator: "\n"))]))
                        i = j; continue
                    }
                    if para.isEmpty, body.contains("|"), i + 1 < lines.count, let t = table(lines, at: i) {
                        out.append(t.0); i = t.1; continue
                    }
                }
                para.append(line)
                i += 1
            }
            flush(&self)
            return out
        }

        // MARK: pieces

        static func setext(_ body: String) -> Int? {
            guard let f = body.first, f == "=" || f == "-", body.allSatisfy({ $0 == f }) else { return nil }
            return f == "=" ? 1 : 2
        }

        static func atx(_ body: String) -> (Int, String)? {
            var n = 0
            for c in body { if c == "#" { n += 1 } else { break } }
            guard (1...6).contains(n) else { return nil }
            let rest = body.dropFirst(n)
            guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
            var text = MarkdownStructure.trimmed(String(rest))
            // closing hashes need a space before them (or be the whole text)
            if let r = text.range(of: #"(^|[ \t])#+$"#, options: .regularExpression) { text.removeSubrange(r) }
            return (n, MarkdownStructure.trimmed(text))
        }

        static func isRule(_ body: String) -> Bool {
            let chars = body.filter { $0 != " " && $0 != "\t" }
            guard chars.count >= 3, let f = chars.first, f == "-" || f == "*" || f == "_" else { return false }
            return chars.allSatisfy { $0 == f }
        }

        struct Fence { let char: Character; let count: Int; let language: String? }

        static func fenceOpen(_ body: String) -> Fence? {
            guard let f = body.first, f == "`" || f == "~" else { return nil }
            var n = 0
            for c in body { if c == f { n += 1 } else { break } }
            guard n >= 3 else { return nil }
            let info = MarkdownStructure.trimmed(String(body.dropFirst(n)))
            if f == "`", info.contains("`") { return nil }
            let lang = info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init)
            return Fence(char: f, count: n, language: lang)
        }

        static func fenceCloses(_ t: String, _ f: Fence) -> Bool {
            guard t.count >= f.count, t.allSatisfy({ $0 == f.char }) else { return false }
            return true
        }

        static func startsHTML(_ body: String) -> Bool {
            let rest = body.dropFirst()
            guard let c = rest.first else { return false }
            // `<https://x.y>` at the start of a line is an autolink in a paragraph, not an HTML block
            if let close = body.firstIndex(of: ">"), MarkdownInlines.isAutolink(String(body[body.index(after: body.startIndex)..<close])) { return false }
            return c.isLetter || c == "/" || c == "!" || c == "?"
        }

        /// A line that may continue the paragraph above it (not the start of another block).
        static func continuesParagraph(_ line: String) -> Bool {
            let body = MarkdownStructure.trimmed(line)
            if body.isEmpty { return false }
            if fenceOpen(body) != nil || atx(body) != nil || isRule(body) || body.hasPrefix(">") || listMarker(line) != nil { return false }
            return true
        }

        struct Marker {
            let indent: Int
            let contentOffset: Int
            let ordered: Bool
            let number: Int
            let char: Character
            let rest: String
        }

        static func listMarker(_ line: String) -> Marker? {
            let ind = MarkdownStructure.indent(line)
            guard ind < 4 else { return nil }
            let body = Array(MarkdownStructure.dropIndent(line, ind))
            guard let f = body.first else { return nil }
            var markerLen = 0
            var ordered = false
            var number = 0
            if f == "-" || f == "*" || f == "+" { markerLen = 1 } else if f.isASCII, f.isNumber {
                var d = 0
                while d < body.count, body[d].isASCII, body[d].isNumber, d < 9 { d += 1 }
                guard d < body.count, body[d] == "." || body[d] == ")" else { return nil }
                number = Int(String(body[0..<d])) ?? 0
                markerLen = d + 1
                ordered = true
            } else { return nil }
            if isRule(String(body)) { return nil }
            var spaces = 0
            var k = markerLen
            while k < body.count, body[k] == " " || body[k] == "\t" { spaces += body[k] == "\t" ? 4 : 1; k += 1 }
            if k < body.count, spaces == 0 { return nil }            // "-text" is not a list
            let content = k >= body.count ? "" : String(body[k...])
            let offset = ind + markerLen + (k >= body.count || spaces > 4 ? 1 : spaces)
            return Marker(indent: ind, contentOffset: offset, ordered: ordered, number: number, char: ordered ? body[markerLen - 1] : f, rest: content)
        }

        mutating func list(_ lines: [String], from start: Int, first: Marker, depth: Int) -> (Block, Int) {
            var items: [ListItem] = []
            var i = start
            var marker = first
            while true {
                var itemLines = [marker.rest]
                var j = i + 1
                var blankBefore = false
                while j < lines.count {
                    let l = lines[j]
                    if MarkdownStructure.isBlank(l) { itemLines.append(""); blankBefore = true; j += 1; continue }
                    let ind = MarkdownStructure.indent(l)
                    if ind >= marker.contentOffset {
                        itemLines.append(MarkdownStructure.dropIndent(l, marker.contentOffset)); blankBefore = false; j += 1; continue
                    }
                    if !blankBefore, Self.continuesParagraph(l), !(itemLines.last.map { MarkdownStructure.isBlank($0) } ?? true) {
                        itemLines.append(MarkdownStructure.trimmed(l)); j += 1; continue
                    }
                    break
                }
                while let last = itemLines.last, MarkdownStructure.isBlank(last) { itemLines.removeLast(); j -= 1 }
                var checked: Bool?
                if let f = itemLines.first {
                    if f.hasPrefix("[ ] ") || f == "[ ]" { checked = false; itemLines[0] = String(f.dropFirst(3)) }
                    else if f.hasPrefix("[x] ") || f.hasPrefix("[X] ") || f == "[x]" || f == "[X]" { checked = true; itemLines[0] = String(f.dropFirst(3)) }
                }
                items.append(ListItem(checked: checked, blocks: blocks(itemLines, depth: depth + 1)))
                made += 1
                if made > MarkdownStructure.maxBlocks { report.cutOff = true; i = j; break }
                // the next line may start a sibling item
                var k = j
                while k < lines.count, MarkdownStructure.isBlank(lines[k]) { k += 1 }
                if k < lines.count, let m = Self.listMarker(lines[k]), m.ordered == first.ordered, m.char == first.char,
                   m.indent < marker.contentOffset, m.indent >= max(0, first.indent - 3) {
                    marker = m; i = k; continue
                }
                i = j
                break
            }
            return (.list(ordered: first.ordered, start: first.ordered ? first.number : 1, items: items), i)
        }

        mutating func table(_ lines: [String], at i: Int) -> (Block, Int)? {
            let header = Self.cells(lines[i])
            guard let aligns = Self.delimiterRow(lines[i + 1]), aligns.count == header.count, !header.isEmpty else { return nil }
            var rows: [[[Inline]]] = []
            var j = i + 2
            while j < lines.count {
                let l = lines[j]
                let body = MarkdownStructure.trimmed(l)
                if body.isEmpty || !body.contains("|") && Self.continuesParagraph(l) == false { break }
                if body.isEmpty { break }
                var cells = Self.cells(l)
                if cells.count > header.count { cells = Array(cells[0..<header.count]) }
                while cells.count < header.count { cells.append("") }
                rows.append(cells.map { MarkdownInlines.parse($0, report: &report, definitions: definitions) })
                j += 1
                if rows.count >= 10_000 { report.cutOff = true; break }
            }
            let head = header.map { MarkdownInlines.parse($0, report: &report, definitions: definitions) }
            return (.table(alignments: aligns, header: head, rows: rows), j)
        }

        static func cells(_ line: String) -> [String] {
            var body = MarkdownStructure.trimmed(line)
            if body.hasPrefix("|") { body.removeFirst() }
            var out: [String] = []
            var cur = ""
            var escaped = false
            for c in body {
                if escaped { cur.append(c); escaped = false; continue }
                if c == "\\" { escaped = true; cur.append(c); continue }
                if c == "|" { out.append(MarkdownStructure.trimmed(cur.replacingOccurrences(of: "\\|", with: "|"))); cur = ""; continue }
                cur.append(c)
            }
            if !MarkdownStructure.isBlank(cur) || out.isEmpty { out.append(MarkdownStructure.trimmed(cur.replacingOccurrences(of: "\\|", with: "|"))) }
            return out
        }

        static func delimiterRow(_ line: String) -> [TableAlignment]? {
            let body = MarkdownStructure.trimmed(line)
            guard body.contains("-"), body.allSatisfy({ "|:- \t".contains($0) }) else { return nil }
            let parts = cells(body)
            var out: [TableAlignment] = []
            for p in parts {
                guard p.contains("-"), p.allSatisfy({ $0 == "-" || $0 == ":" }) else { return nil }
                let l = p.hasPrefix(":"), r = p.hasSuffix(":")
                out.append(l && r ? .center : l ? .left : r ? .right : .none)
            }
            return out
        }
    }
}
