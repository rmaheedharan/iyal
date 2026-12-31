// R6-15 (FR-EXP-003, AC-IO-004): File > Export > Plain Text. Turns the preview's block model into plain text: the marks of
// headings and emphasis are dropped, a link keeps its address in brackets (`[b](u)` gives `b (u)`), an image gives its alt
// text, a table row is tab separated, a code block keeps its text, and one blank line separates the blocks.
// Pure and Foundation only: it reads the text, it never writes anything.
import Foundation

enum PlainTextExporter {
    /// The plain text of a Markdown document.
    static func text(fromMarkdown markdown: String) -> String {
        text(from: MarkdownPreviewModel.document(from: markdown).blocks)
    }

    static func text(from blocks: [PreviewBlock]) -> String {
        let parts = blocks.map(render).filter { !$0.isEmpty }
        return parts.isEmpty ? "" : parts.joined(separator: "\n\n") + "\n"
    }

    // MARK: Blocks

    private static func render(_ block: PreviewBlock) -> String {
        switch block {
        case .heading(_, let text): return inline(text)
        case .paragraph(let text): return inline(text)
        case .image(let alt, _, _): return alt
        case .list(let items):
            return items.map { item in
                let indent = String(repeating: "  ", count: item.depth)
                let marker = item.marker == "\u{2022}" ? "-" : item.marker
                let box = item.checked.map { $0 ? "[x] " : "[ ] " } ?? ""
                return "\(indent)\(marker) \(box)\(inline(item.text))"
            }.joined(separator: "\n")
        case .quote(let blocks):
            return prefixed(text(from: blocks).trimmingCharacters(in: .newlines), with: "> ")
        case .callout(let kind, let blocks):
            return prefixed("\(kind.rawValue): " + text(from: blocks).trimmingCharacters(in: .newlines), with: "> ")
        case .code(_, let text): return text.trimmingCharacters(in: CharacterSet.newlines)
        case .diagram(let source): return source.trimmingCharacters(in: .newlines)
        case .rule: return "* * *"
        case .footnotes(let items):
            return items.map { "[\($0.number)] \(inline($0.text))" }.joined(separator: "\n")
        case .table(let header, _, let rows):
            return ([header] + rows).map { $0.map(inline).joined(separator: "\t") }.joined(separator: "\n")
        case .tableOfContents(let entries, _):
            return entries.map { String(repeating: "  ", count: $0.depth) + $0.title }.joined(separator: "\n")
        case .source(_, let text): return text.trimmingCharacters(in: .newlines)
        }
    }

    private static func prefixed(_ text: String, with prefix: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { prefix + $0 }.joined(separator: "\n")
    }

    // MARK: Inline

    /// Inline Markdown as plain words.
    static func inline(_ source: String) -> String {
        let c = Array(source)
        var out = ""
        var i = 0
        func isWordChar(_ ch: Character?) -> Bool { ch.map { $0.isLetter || $0.isNumber } ?? false }
        while i < c.count {
            let ch = c[i]
            // A backslash escape: the next mark is plain text.
            if ch == "\\", i + 1 < c.count, c[i + 1].isPunctuation || c[i + 1].isSymbol {
                out.append(c[i + 1])
                i += 2
                continue
            }
            // Inline code: the text between the same number of backticks.
            if ch == "`" {
                var n = 0
                while i + n < c.count, c[i + n] == "`" { n += 1 }
                if let end = find(run: n, of: "`", in: c, from: i + n) {
                    out += String(c[(i + n)..<end]).trimmingCharacters(in: .whitespaces)
                    i = end + n
                    continue
                }
            }
            // An image or a link: `![alt](src)` gives alt; `[text](url)` gives `text (url)`.
            if ch == "[" || (ch == "!" && i + 1 < c.count && c[i + 1] == "[") {
                let isImage = ch == "!"
                let open = isImage ? i + 1 : i
                if let close = matching(c, open: open), close + 1 < c.count, c[close + 1] == "(",
                   let end = c[(close + 2)...].firstIndex(of: ")") {
                    let label = inline(String(c[(open + 1)..<close]))
                    var url = String(c[(close + 2)..<end]).trimmingCharacters(in: .whitespaces)
                    if let space = url.firstIndex(of: " ") { url = String(url[..<space]) }  // drop an optional title
                    if isImage {
                        out += label
                    } else {
                        out += url.isEmpty || url == label ? label : "\(label) (\(url))"
                    }
                    i = end + 1
                    continue
                }
            }
            // An autolink `<https://x>`.
            if ch == "<", let end = c[(i + 1)...].firstIndex(of: ">"), end > i + 1 {
                let inside = String(c[(i + 1)..<end])
                if !inside.contains(" "), inside.contains(":") || inside.contains("@") {
                    out += inside
                    i = end + 1
                    continue
                }
            }
            // Emphasis marks.
            // A `*` run is a mark unless spaces (or the ends) are on both sides (`a * b` keeps its star).
            // `~~` is strikethrough; a single `~` is plain text (`~5 minutes`).
            if ch == "*" || ch == "~" {
                var n = 0
                while i + n < c.count, c[i + n] == ch { n += 1 }
                let before: Character? = i > 0 ? c[i - 1] : nil
                let after: Character? = i + n < c.count ? c[i + n] : nil
                let spaceBefore = before.map { $0.isWhitespace } ?? true
                let spaceAfter = after.map { $0.isWhitespace } ?? true
                let isMark = ch == "*" ? !(spaceBefore && spaceAfter) : n >= 2
                if !isMark { out += String(repeating: String(ch), count: n) }
                i += n
                continue
            }
            if ch == "_" {
                let before: Character? = i > 0 ? c[i - 1] : nil
                let after: Character? = i + 1 < c.count ? c[i + 1] : nil
                // Inside a word (snake_case) it stays; at the edge of a word it is a mark.
                if isWordChar(before) && isWordChar(after) { out.append(ch) }
                i += 1
                continue
            }
            out.append(ch)
            i += 1
        }
        return out
    }

    /// The index of the `]` that closes the `[` at `open` (nested brackets counted), or nil.
    private static func matching(_ c: [Character], open: Int) -> Int? {
        var depth = 0
        var i = open
        while i < c.count {
            if c[i] == "\\" { i += 2; continue }
            if c[i] == "[" { depth += 1 }
            if c[i] == "]" {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return nil
    }

    private static func find(run length: Int, of mark: Character, in c: [Character], from start: Int) -> Int? {
        var i = start
        while i < c.count {
            if c[i] == mark {
                var n = 0
                while i + n < c.count, c[i + n] == mark { n += 1 }
                if n == length { return i }
                i += n
            } else {
                i += 1
            }
        }
        return nil
    }
}
