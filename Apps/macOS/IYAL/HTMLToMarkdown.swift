// R7-06 (FR-DOC-002, FR-DOC-003, AC-DOC-009): Edit > Paste as Markdown. Turns an HTML fragment (from the pasteboard) into Markdown text.
// The normal paste is not changed. Pure text in, text out.
//
// The HTML is untrusted, so this file reads it as plain text with its own small reader. It does not use WebKit or `NSAttributedString`'s HTML
// importer, so nothing is loaded and nothing runs: no network, no script, no style, no image fetch. What it keeps is text and structure.
//
// Safety rules:
//   - Input over `maxUnits` UTF-16 units, a table over `maxTableRows` x `maxTableColumns`, or output over `maxOutputUnits` gives nil (the
//     caller pastes plain text). Nodes (`maxNodes`) and nesting (`maxDepth`) are capped, and
//     the reader is one pass, so a very large or deeply nested page cannot hang the app. Unclosed or crossed tags are closed at the end.
//   - `script`, `style`, `head`, `template`, `iframe`, `object`, `embed`, `svg` and comments are dropped with everything inside.
//     Other unknown tags lose their tag and keep their text.
//   - A link keeps its address only for http, https, mailto, tel or no scheme at all (`javascript:`, `data:`, `file:`, `vbscript:` and any other
//     scheme give the plain text). Images keep their address under the same rule and no `data:` image is ever written. Control characters and
//     blanks inside a scheme are removed before the check (`java\tscript:`). Addresses are written with `( ) < >` and blanks percent-encoded.
//   - Text is escaped so it cannot become Markdown structure by accident (`*`, `_`, `` ` ``, `[`, `]`, `<`, `>`, `|`, `~`, `\`, and a line that
//     starts with `#`, `-`, `+` or `1.`). HTML entities are decoded once; a made-up entity stays as typed.
//   - Output never contains raw HTML: tags the reader does not turn into Markdown are gone, never copied.
import Foundation

enum HTMLToMarkdown {
    static let maxUnits = 2_000_000
    static let maxNodes = 200_000
    static let maxDepth = 64
    /// Tables and output are capped: a table is padded to its widest row, so unbounded rows and columns could use gigabytes.
    static let maxTableRows = 500
    static let maxTableColumns = 50
    static let maxOutputUnits = 2_000_000

    /// nil when the input is too long. An input without readable text gives "".
    static func convert(_ html: String) -> String? {
        guard html.utf16.count <= maxUnits else { return nil }
        var parser = Parser(Array(html.unicodeScalars))
        let root = parser.parse()
        var renderer = Renderer()
        let blocks = renderer.blocks(root.children, depth: 0)
        guard !renderer.overflow else { return nil }
        let result = blocks.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return result.utf16.count <= maxOutputUnits ? result : nil
    }

    // MARK: Tree

    final class Node {
        let tag: String            // "" for text
        var text: String
        var attributes: [String: String]
        var children: [Node] = []
        init(tag: String, text: String = "", attributes: [String: String] = [:]) {
            self.tag = tag; self.text = text; self.attributes = attributes
        }
    }

    private static let voidTags: Set<String> = ["br", "img", "hr", "input", "meta", "link", "wbr", "source", "area", "base", "col", "embed", "param", "track"]
    private static let dropTags: Set<String> = ["script", "style", "head", "template", "iframe", "object", "embed", "svg", "noscript", "title"]

    private struct Parser {
        let s: [Unicode.Scalar]
        var i = 0
        var nodes = 0
        init(_ s: [Unicode.Scalar]) { self.s = s }

        mutating func parse() -> Node {
            let root = Node(tag: "#root")
            var stack: [Node] = [root]
            var textStart = 0
            func flushText(_ end: Int, _ stack: [Node], _ s: [Unicode.Scalar], _ nodes: inout Int) {
                guard end > textStart else { return }
                let raw = String(String.UnicodeScalarView(s[textStart..<end]))
                stack.last!.children.append(Node(tag: "", text: decodeEntities(raw)))
                nodes += 1
            }
            while i < s.count, nodes < maxNodes {
                guard s[i] == "<" else { i += 1; continue }
                // A tag, a closing tag, a comment or a declaration starts here.
                if i + 1 < s.count, s[i + 1] == "!" || s[i + 1] == "?" {
                    flushText(i, stack, s, &nodes)
                    if matches("<!--", at: i) {
                        i = find("-->", from: i + 4).map { $0 + 3 } ?? s.count
                    } else {
                        i = find(">", from: i + 2).map { $0 + 1 } ?? s.count
                    }
                    textStart = i
                    continue
                }
                let closing = i + 1 < s.count && s[i + 1] == "/"
                var j = i + (closing ? 2 : 1)
                guard j < s.count, s[j].properties.isAlphabetic, s[j].isASCII else { i += 1; continue }
                let nameStart = j
                while j < s.count, s[j].isASCII, (s[j].properties.isAlphabetic || (s[j].value >= 0x30 && s[j].value <= 0x39)) { j += 1 }
                let name = String(String.UnicodeScalarView(s[nameStart..<j])).lowercased()
                // Attributes up to `>`, honouring quotes.
                var attributes: [String: String] = [:]
                var selfClosing = false
                while j < s.count, s[j] != ">" {
                    while j < s.count, s[j] == " " || s[j] == "\t" || s[j] == "\n" || s[j] == "\r" || s[j] == "/" {
                        if s[j] == "/" { selfClosing = true } else { selfClosing = false }
                        j += 1
                    }
                    if j >= s.count || s[j] == ">" { break }
                    let keyStart = j
                    while j < s.count, !(s[j] == "=" || s[j] == ">" || s[j] == " " || s[j] == "\t" || s[j] == "\n" || s[j] == "\r" || s[j] == "/") { j += 1 }
                    let key = String(String.UnicodeScalarView(s[keyStart..<j])).lowercased()
                    var value = ""
                    while j < s.count, s[j] == " " || s[j] == "\t" || s[j] == "\n" { j += 1 }
                    if j < s.count, s[j] == "=" {
                        j += 1
                        while j < s.count, s[j] == " " || s[j] == "\t" || s[j] == "\n" { j += 1 }
                        if j < s.count, s[j] == "\"" || s[j] == "'" {
                            let quote = s[j]; j += 1
                            let valueStart = j
                            while j < s.count, s[j] != quote { j += 1 }
                            value = String(String.UnicodeScalarView(s[valueStart..<min(j, s.count)]))
                            if j < s.count { j += 1 }
                        } else {
                            let valueStart = j
                            while j < s.count, !(s[j] == ">" || s[j] == " " || s[j] == "\t" || s[j] == "\n") { j += 1 }
                            value = String(String.UnicodeScalarView(s[valueStart..<j]))
                        }
                        selfClosing = false
                    }
                    if !key.isEmpty, attributes.count < 16, attributes[key] == nil { attributes[key] = decodeEntities(value) }
                }
                guard j < s.count else { flushText(i, stack, s, &nodes); i = s.count; textStart = i; break }   // `<a href="x` with no `>`: the rest is dropped
                flushText(i, stack, s, &nodes)
                i = j + 1
                textStart = i
                if closing {
                    if let index = stack.lastIndex(where: { $0.tag == name }), index > 0 { stack.removeLast(stack.count - index) }
                    continue
                }
                let node = Node(tag: name, attributes: attributes)
                nodes += 1
                stack.last!.children.append(node)
                if dropTags.contains(name) && !voidTags.contains(name) && !selfClosing {
                    // Everything up to the matching close tag is dropped without being read as markup. Without a close tag only a
                    // `script` or `style` (raw text to the end) takes the rest of the paste with it; any other tag is dropped alone.
                    let closer = "</" + name
                    if let at = findIgnoringCase(closer, from: i) {
                        i = find(">", from: at).map { $0 + 1 } ?? s.count
                        textStart = i
                        continue
                    } else if name == "script" || name == "style" {
                        i = s.count
                        textStart = i
                        continue
                    }
                    continue
                }
                if !voidTags.contains(name), !selfClosing, stack.count < maxDepth { stack.append(node) }
            }
            flushText(min(i, s.count), stack, s, &nodes)
            return root
        }

        func matches(_ text: String, at index: Int) -> Bool {
            let t = Array(text.unicodeScalars)
            guard index + t.count <= s.count else { return false }
            for k in 0..<t.count where s[index + k] != t[k] { return false }
            return true
        }

        func find(_ text: String, from: Int) -> Int? {
            let t = Array(text.unicodeScalars)
            guard !t.isEmpty, from >= 0 else { return nil }
            var k = from
            while k + t.count <= s.count {
                if s[k] == t[0], matches(text, at: k) { return k }
                k += 1
            }
            return nil
        }

        func findIgnoringCase(_ text: String, from: Int) -> Int? {
            let t = Array(text.lowercased().unicodeScalars)
            var k = from
            while k + t.count <= s.count {
                var ok = true
                for m in 0..<t.count {
                    let c = s[k + m]
                    let lower = c.value < 128 ? Unicode.Scalar(UInt8(c.value)).properties.lowercaseMapping.unicodeScalars.first! : c
                    if lower != t[m] { ok = false; break }
                }
                if ok { return k }
                k += 1
            }
            return nil
        }
    }

    // MARK: Entities

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "ndash": "\u{2013}", "mdash": "\u{2014}",
        "hellip": "\u{2026}", "copy": "\u{00A9}", "reg": "\u{00AE}", "trade": "\u{2122}", "lsquo": "\u{2018}", "rsquo": "\u{2019}",
        "ldquo": "\u{201C}", "rdquo": "\u{201D}", "bull": "\u{2022}", "middot": "\u{00B7}", "euro": "\u{20AC}", "pound": "\u{00A3}",
        "yen": "\u{00A5}", "cent": "\u{00A2}", "deg": "\u{00B0}", "times": "\u{00D7}", "divide": "\u{00F7}", "laquo": "\u{00AB}", "raquo": "\u{00BB}",
    ]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        let c = Array(text)
        var i = 0
        while i < c.count {
            guard c[i] == "&" else { out.append(c[i]); i += 1; continue }
            var j = i + 1
            while j < c.count, j - i <= 10, c[j] != ";", c[j] != "&", c[j] != " " { j += 1 }
            if j < c.count, c[j] == ";", j > i + 1 {
                let body = String(c[(i + 1)..<j])
                if body.hasPrefix("#"), let value = body.dropFirst().first.flatMap({ $0 == "x" || $0 == "X" })
                    .flatMap({ $0 ? UInt32(body.dropFirst(2), radix: 16) : UInt32(body.dropFirst(1)) }),
                   let scalar = Unicode.Scalar(value), value != 0, !(value < 0x20 && value != 0x09 && value != 0x0A) {
                    out.unicodeScalars.append(scalar); i = j + 1; continue
                }
                if let named = namedEntities[body] { out += named; i = j + 1; continue }
            }
            out.append("&"); i += 1
        }
        return out
    }

    // MARK: Addresses

    /// The address when it is safe to write; nil for any scheme other than http, https, mailto and tel.
    static func safeAddress(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.utf16.count <= 2_000 else { return nil }
        let stripped = String(trimmed.unicodeScalars.filter { $0.value > 0x20 && $0.value != 0x7F })
        if let colon = stripped.firstIndex(of: ":") {
            let before = stripped[..<colon]
            if !before.contains(where: { $0 == "/" || $0 == "?" || $0 == "#" }) {
                guard ["http", "https", "mailto", "tel"].contains(before.lowercased()) else { return nil }
            }
        }
        var out = ""
        for ch in trimmed {
            switch ch {
            case " ": out += "%20"
            case "\\": out += "%5C"
            case "&": out += "&amp;"          // so `&name;` in an address can never be read as a character by the Markdown reader
            case "(": out += "%28"
            case ")": out += "%29"
            case "<": out += "%3C"
            case ">": out += "%3E"
            case "\n", "\r", "\t": break
            default: out.append(ch)
            }
        }
        return out
    }

    // MARK: Rendering

    private struct Renderer {
        var overflow = false
        private var produced = 0
        private static let blockTags: Set<String> = ["p", "div", "section", "article", "header", "footer", "main", "nav", "aside", "figure", "figcaption",
            "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "blockquote", "pre", "hr", "table", "thead", "tbody", "tfoot", "tr", "dl", "dt", "dd",
            "address", "details", "summary", "form", "fieldset", "center", "body", "html"]

        mutating func blocks(_ nodes: [Node], depth: Int) -> [String] {
            guard !overflow else { return [] }
            defer { if produced > HTMLToMarkdown.maxOutputUnits { overflow = true } }
            var result: [String] = []
            var inline = ""
            func flush() {
                let paragraph = Renderer.finishInline(inline)
                if !paragraph.isEmpty { result.append(paragraph); produced += paragraph.utf16.count }
                inline = ""
            }
            for node in nodes {
                if node.tag.isEmpty { inline += Renderer.escape(node.text); continue }
                if !Renderer.blockTags.contains(node.tag) { inline += self.inline(node, depth: depth + 1); continue }
                flush()
                if depth >= HTMLToMarkdown.maxDepth { let plain = Renderer.finishInline(Renderer.escape(Renderer.plainText(node))); if !plain.isEmpty { result.append(plain) }; continue }
                let made = block(node, depth: depth + 1)
                produced += made.reduce(0) { $0 + $1.utf16.count }
                result += made
                if overflow || produced > HTMLToMarkdown.maxOutputUnits { overflow = true; return [] }
            }
            flush()
            return result
        }

        private mutating func block(_ node: Node, depth: Int) -> [String] {
            switch node.tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = Int(node.tag.dropFirst()) ?? 1
                let text = Renderer.finishInline(inlineChildren(node, depth: depth)).replacingOccurrences(of: "\\\n", with: " ").replacingOccurrences(of: "\n", with: " ")
                return text.isEmpty ? [] : [String(repeating: "#", count: level) + " " + text]
            case "hr": return ["---"]
            case "ul", "ol": return [list(node, depth: depth)].filter { !$0.isEmpty }
            case "blockquote":
                let inner = blocks(node.children, depth: depth).joined(separator: "\n\n")
                guard !inner.isEmpty else { return [] }
                return [inner.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n")]
            case "pre": return Renderer.codeBlock(node).map { [$0] } ?? []
            case "table": return Renderer.table(node, renderer: &self, depth: depth).map { [$0] } ?? []
            case "li": return blocks(node.children, depth: depth)
            default: return blocks(node.children, depth: depth)
            }
        }

        private mutating func list(_ node: Node, depth: Int) -> String {
            var items: [String] = []
            var number = node.tag == "ol" ? (Int(node.attributes["start"] ?? "") ?? 1) : 0
            number = max(0, min(number, 1_000_000))
            for child in node.children where child.tag == "li" || child.tag.isEmpty {
                // Loose text directly in a list (also what is left when nesting is cut off at `maxDepth`) becomes an item of its own.
                let parts = blocks(child.tag.isEmpty ? [child] : child.children, depth: depth)
                guard !parts.isEmpty else { continue }
                let marker = node.tag == "ol" ? "\(number). " : "- "
                number += 1
                let pad = String(repeating: " ", count: marker.count)
                var text = ""
                for (index, part) in parts.enumerated() {
                    let lines = part.split(separator: "\n", omittingEmptySubsequences: false)
                    let joined = lines.enumerated().map { $0.offset == 0 && index == 0 ? marker + $0.element : ($0.element.isEmpty ? "" : pad + $0.element) }.joined(separator: "\n")
                    // A nested list follows its parent line directly; other blocks are separated by a blank line.
                    let isList = part.hasPrefix("- ") || part.range(of: #"^\d+\. "#, options: .regularExpression) != nil
                    text += index == 0 ? joined : (isList ? "\n" : "\n\n") + joined
                }
                items.append(text)
            }
            return items.joined(separator: "\n")
        }

        // MARK: Inline

        mutating func inline(_ node: Node, depth: Int) -> String {
            if node.tag.isEmpty { return Renderer.escape(node.text) }
            if depth >= HTMLToMarkdown.maxDepth { return Renderer.escape(Renderer.plainText(node)) }
            switch node.tag {
            case "br": return "\\\n"
            case "strong", "b": return wrap(node, "**", depth)
            case "em", "i", "cite", "dfn": return wrap(node, "*", depth)
            case "del", "s", "strike": return wrap(node, "~~", depth)
            case "code", "kbd", "samp", "tt":
                let text = Renderer.plainText(node).replacingOccurrences(of: "\n", with: " ")
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return "" }
                var longest = 0, run = 0
                for ch in text { if ch == "`" { run += 1; longest = max(longest, run) } else { run = 0 } }
                let fence = String(repeating: "`", count: longest + 1)
                let pad = text.hasPrefix("`") || text.hasSuffix("`") || text.hasPrefix(" ") && text.hasSuffix(" ") ? " " : ""
                return fence + pad + text + pad + fence
            case "a":
                let text = Renderer.finishInline(inlineChildren(node, depth: depth)).replacingOccurrences(of: "\n", with: " ")
                guard !text.isEmpty else { return "" }
                guard let href = node.attributes["href"], let address = HTMLToMarkdown.safeAddress(href) else { return text }
                return "[\(text)](\(address))"
            case "img":
                let alt = Renderer.escape(node.attributes["alt"] ?? "").replacingOccurrences(of: "\n", with: " ")
                guard let src = node.attributes["src"], let address = HTMLToMarkdown.safeAddress(src) else { return alt }
                return "![\(alt)](\(address))"
            default:
                return inlineChildren(node, depth: depth)
            }
        }

        private mutating func inlineChildren(_ node: Node, depth: Int) -> String {
            var out = ""
            for child in node.children {
                if Renderer.blockTags.contains(child.tag) { out += " " + inlineChildren(child, depth: depth + 1) + " " }
                else { out += inline(child, depth: depth + 1) }
            }
            return out
        }

        private mutating func wrap(_ node: Node, _ mark: String, _ depth: Int) -> String {
            let inner = inlineChildren(node, depth: depth)
            let core = inner.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !core.isEmpty else { return inner.isEmpty ? "" : " " }
            let lead = inner.prefix { $0.isWhitespace }
            let trail = String(inner.reversed().prefix { $0.isWhitespace }.reversed())
            return lead + mark + core + mark + trail
        }

        // MARK: Pieces

        static func plainText(_ node: Node) -> String {
            if node.tag.isEmpty { return node.text }
            if node.tag == "br" { return "\n" }
            return node.children.map(plainText).joined()
        }

        static func codeBlock(_ node: Node) -> String? {
            var text = plainText(node)
            if text.hasPrefix("\n") { text.removeFirst() }
            if text.hasSuffix("\n") { text.removeLast() }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            var longest = 0, run = 0
            for ch in text { if ch == "`" { run += 1; longest = max(longest, run) } else { run = 0 } }
            let fence = String(repeating: "`", count: max(3, longest + 1))
            var language = ""
            if let code = node.children.first(where: { $0.tag == "code" }), let cls = code.attributes["class"] {
                for word in cls.split(separator: " ") where word.hasPrefix("language-") {
                    let name = String(word.dropFirst(9))
                    if name.count <= 20, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "+") }) { language = name }
                }
            }
            return fence + language + "\n" + text + "\n" + fence
        }

        static func table(_ node: Node, renderer: inout Renderer, depth: Int) -> String? {
            var rows: [[String]] = []
            func collect(_ n: Node) {
                for child in n.children {
                    if rows.count > HTMLToMarkdown.maxTableRows { return }
                    if child.tag == "tr" {
                        let cells = child.children.filter { $0.tag == "td" || $0.tag == "th" }.map { cell -> String in
                            let text = finishInline(renderer.inlineChildren(cell, depth: depth + 1))
                            return text.replacingOccurrences(of: "\\\n", with: " ").replacingOccurrences(of: "\n", with: " ")
                        }
                        if !cells.isEmpty { rows.append(cells) }
                    } else if ["thead", "tbody", "tfoot"].contains(child.tag) { collect(child) }
                }
            }
            collect(node)
            guard let first = rows.first else { return nil }
            let columns = rows.map(\.count).max() ?? first.count
            guard rows.count <= HTMLToMarkdown.maxTableRows, columns <= HTMLToMarkdown.maxTableColumns else { renderer.overflow = true; return nil }
            func line(_ row: [String]) -> String { "| " + (row + [String](repeating: "", count: columns - row.count)).joined(separator: " | ") + " |" }
            var lines = [line(first), "| " + [String](repeating: "---", count: columns).joined(separator: " | ") + " |"]
            lines += rows.dropFirst().map(line)
            return lines.joined(separator: "\n")
        }

        // MARK: Text

        /// Characters that could become Markdown structure inside a line are escaped.
        static func escape(_ text: String) -> String {
            var out = ""
            let c = Array(text)
            for (index, ch) in c.enumerated() {
                switch ch {
                case "\\", "*", "_", "`", "[", "]", "<", ">", "|", "~": out.append("\\"); out.append(ch)
                case "&":
                    // `&amp;` typed in the text must stay those letters, not become `&` when the Markdown is read.
                    var end = index + 1
                    while end < c.count, end - index <= 32, c[end].isASCII, c[end].isLetter || c[end].isNumber || (end == index + 1 && c[end] == "#") { end += 1 }
                    if end < c.count, c[end] == ";", end > index + 1 { out.append("\\") }     // looks like `&name;` or `&#65;`
                    out.append(ch)
                default: out.append(ch)
                }
            }
            return out
        }

        /// Collapses blanks, trims the paragraph, and keeps a line start from turning into a heading, list or number.
        static func finishInline(_ raw: String) -> String {
            var text = ""
            var lastBlank = false
            for ch in raw {
                if ch == "\n" { text.append(ch); lastBlank = true; continue }
                if ch == " " || ch == "\t" || ch == "\r" || ch == "\u{00A0}" || ch == "\u{000C}" {
                    if !lastBlank { text.append(" "); lastBlank = true }
                } else { text.append(ch); lastBlank = false }
            }
            let split = text.split(separator: "\n", omittingEmptySubsequences: false)
            let lines = split.enumerated().map { entry -> String in
                var s = String(entry.element).trimmingCharacters(in: .whitespaces)
                if entry.offset == split.count - 1, s.hasSuffix("\\"), !s.hasSuffix("\\\\") { s.removeLast() }   // a break at the end of a paragraph
                if s.hasPrefix("#") || s.hasPrefix("+") || s.hasPrefix("-") || s.hasPrefix("=") { s = "\\" + s }
                else if let dot = s.firstIndex(where: { $0 == "." || $0 == ")" }), dot != s.startIndex,
                        s[..<dot].allSatisfy({ $0.isASCII && $0.isNumber }) { s.insert("\\", at: dot) }
                return s
            }
            return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
