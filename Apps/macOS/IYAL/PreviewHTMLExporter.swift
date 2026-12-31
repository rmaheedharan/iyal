// PREVIEW-9 (FR-EXP-003, HTML export): the formatted preview as one self contained HTML page.
//
// Reads the preview blocks only; nothing in the document changes. The page has no script, no remote file and no
// picture data: a Content-Security-Policy meta tag forbids everything except its own inline style. Every piece of
// text is escaped. Only web links (http, https, mailto) and `#section` links are kept; other links show as plain
// text. A picture is its alt text, unless the caller gives a `HTMLPictureEmbedder` (EXPORT-2): then a local picture is
// written into the page as data, within size limits. Foundation only, so the tests run on Linux.
import Foundation

enum PreviewHTML {
    // MARK: Page

    /// The whole page for a document. `title` is the file name.
    /// `pictures`: when given, local pictures are written into the page as data (EXPORT-2); otherwise a picture is its alt text.
    static func page(for document: PreviewDocument, title: String, pictures: HTMLPictureEmbedder? = nil) -> String {
        let content = body(for: document.blocks, pictures: pictures)
        // The page rule gets `img-src data:` only when a picture is really in the page.
        let imageRule = (pictures?.embedded ?? 0) > 0 ? "; img-src data:" : ""
        var out = "<!DOCTYPE html>\n<html lang=\"\(language(of: document.blocks))\">\n<head>\n<meta charset=\"utf-8\">\n"
        out += "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'\(imageRule)\">\n"
        out += "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
        out += "<title>\(escape(title))</title>\n<style>\n\(stylesheet)\n</style>\n</head>\n<body>\n<main>\n"
        out += content
        if let note = pictures?.summaryNote { out += "<p class=\"note\">\(escape(note))</p>\n" }
        if document.truncated {
            out += "<p class=\"note\">This document is longer than the export limit. The end is not shown.</p>\n"
        }
        out += "</main>\n</body>\n</html>\n"
        return out
    }

    /// The language of the page, for screen readers and hyphenation: `ta` when Tamil letters outnumber Latin letters in the
    /// first 20,000 characters of headings and paragraphs, otherwise `en`. A guess from the script only.
    static func language(of blocks: [PreviewBlock]) -> String {
        var tamil = 0, latin = 0, seen = 0
        for block in blocks {
            let text: String
            switch block {
            case .heading(_, let t), .paragraph(let t): text = t
            default: continue
            }
            for scalar in text.unicodeScalars {
                if (0x0B80...0x0BFF).contains(scalar.value) { tamil += 1 }
                else if scalar.isASCII, scalar.properties.isAlphabetic { latin += 1 }
            }
            seen += text.utf16.count
            if seen > 20_000 { break }
        }
        return tamil > latin ? "ta" : "en"
    }

    /// The HTML of a list of blocks. Top level headings get the same anchors as the preview and GitHub.
    static func body(for blocks: [PreviewBlock], pictures: HTMLPictureEmbedder? = nil) -> String {
        var ids: [Int: String] = [:]
        for (key, index) in PreviewAnchors.index(of: blocks) { ids[index] = key }
        var out = ""
        for (i, block) in blocks.enumerated() { out += render(block, id: ids[i], pictures: pictures) }
        return out
    }

    // MARK: Blocks

    private static func render(_ block: PreviewBlock, id: String? = nil, pictures: HTMLPictureEmbedder? = nil) -> String {
        switch block {
        case .heading(let level, let text):
            let n = min(max(level, 1), 6)
            guard let id, !id.isEmpty else { return "<h\(n)>\(inline(text))</h\(n)>\n" }
            // A small `#` link to the heading itself, so a reader can copy the address of a section (hidden when printed).
            let anchor = "<a class=\"anchor\" href=\"#\(escape(id))\" aria-label=\"Link to this section\">#</a>"
            return "<h\(n) id=\"\(escape(id))\">\(inline(text))\(anchor)</h\(n)>\n"
        case .paragraph(let text):
            return "<p>\(inline(text))</p>\n"
        case .image(let alt, let source, let title):
            if let pictures, case .success(let uri) = pictures.dataURI(for: source) {
                let titleAttribute = (title?.isEmpty == false) ? " title=\"\(escape(title ?? ""))\"" : ""
                return "<p class=\"image\"><img src=\"\(uri)\" alt=\"\(escape(alt))\"\(titleAttribute)></p>\n"
            }
            return "<p class=\"image\">[Picture: \(escape(alt.isEmpty ? "no description" : alt))]</p>\n"
        case .list(let items):
            return renderList(items)
        case .quote(let blocks):
            return "<blockquote>\n\(blocks.map { render($0, pictures: pictures) }.joined())</blockquote>\n"
        case .callout(let kind, let blocks):
            let name = kind.rawValue.capitalized
            return "<div class=\"callout \(kind.rawValue.lowercased())\">\n<p class=\"callout-title\">\(name)</p>\n"
                + "\(blocks.map { render($0, pictures: pictures) }.joined())</div>\n"
        case .code(let language, let text):
            return "<pre><code\(languageClass(language))>\(escape(text))</code></pre>\n"
        case .diagram(let source):
            return "<figure class=\"diagram\">\n<figcaption>Mermaid diagram (drawn in a later release, text kept as is)</figcaption>\n"
                + "<pre><code class=\"language-mermaid\">\(escape(source))</code></pre>\n</figure>\n"
        case .rule:
            return "<hr>\n"
        case .footnotes(let items):
            var out = "<section class=\"footnotes\">\n<hr>\n<ol>\n"
            for note in items { out += "<li value=\"\(note.number)\">\(inline(note.text))</li>\n" }
            return out + "</ol>\n</section>\n"
        case .table(let header, let alignments, let rows):
            return renderTable(header: header, alignments: alignments, rows: rows)
        case .tableOfContents(let entries, let more):
            var out = "<nav class=\"toc\" aria-label=\"Table of contents\">\n<ul>\n"
            for entry in entries {
                out += "<li class=\"toc-\(entry.depth)\"><a href=\"#\(escape(entry.anchor))\">\(escape(entry.title))</a></li>\n"
            }
            if more > 0 { out += "<li class=\"toc-more\">and \(more) more</li>\n" }
            return out + "</ul>\n</nav>\n"
        case .source(let label, let text):
            return "<pre class=\"source\" title=\"\(escape(label))\"><code>\(escape(text))</code></pre>\n"
        }
    }

    private static func languageClass(_ language: String?) -> String {
        guard let language, !language.isEmpty, language.count <= 32,
              language.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+-_#.".contains($0)) })
        else { return "" }
        return " class=\"language-\(language)\""
    }

    private static func renderList(_ items: [PreviewListItem]) -> String {
        var out = "<div class=\"list\">\n"
        for item in items {
            let depth = min(max(item.depth, 0), 12)
            var marker = item.marker
            if let checked = item.checked { marker = checked ? "\u{2611}" : "\u{2610}" }
            out += "<div class=\"item\" style=\"margin-left:\(Double(depth) * 1.5)em\"><span class=\"marker\">\(escape(marker))</span> \(inline(item.text))</div>\n"
        }
        return out + "</div>\n"
    }

    private static func renderTable(header: [String], alignments: [PreviewAlignment], rows: [[String]]) -> String {
        func cell(_ tag: String, _ text: String, _ column: Int) -> String {
            var align = ""
            if column < alignments.count {
                switch alignments[column] {
                case .leading: break
                case .center: align = " style=\"text-align:center\""
                case .trailing: align = " style=\"text-align:right\""
                }
            }
            return "<\(tag)\(align)>\(inline(text))</\(tag)>"
        }
        var out = "<table>\n<thead><tr>"
        for (i, text) in header.enumerated() { out += cell("th", text, i) }
        out += "</tr></thead>\n<tbody>\n"
        for row in rows {
            out += "<tr>"
            for (i, text) in row.enumerated() { out += cell("td", text, i) }
            out += "</tr>\n"
        }
        return out + "</tbody>\n</table>\n"
    }

    // MARK: Inline

    /// Escapes text for HTML (also inside quoted attributes).
    static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.utf16.count)
        for ch in text {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&#39;"
            default: out.append(ch)
            }
        }
        return out
    }

    /// The links the page keeps: `http`, `https`, `mailto` and `#section`. Anything else is nil.
    static func safeHref(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<"), text.hasSuffix(">"), text.count >= 2 { text = String(text.dropFirst().dropLast()) }
        guard !text.isEmpty, !text.contains("\0"), !text.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
        if text.hasPrefix("#") {
            let slug = PreviewAnchors.slug((String(text.dropFirst())).removingPercentEncoding ?? String(text.dropFirst()))
            return slug.isEmpty ? nil : "#" + slug
        }
        guard let colon = text.firstIndex(of: ":"), !text[..<colon].contains("/"), let first = text.first, first.isLetter else { return nil }
        let scheme = text[..<colon].lowercased()
        return ["http", "https", "mailto"].contains(scheme) ? text : nil
    }

    static let maxInlineDepth = 8
    /// Steps one inline text may use (a normal paragraph needs about its own length).
    static let maxInlineSteps = 400_000

    /// Counts the work of one inline text.
    final class Budget {
        var steps = 0
        func spend() -> Bool { steps += 1; return steps <= PreviewHTML.maxInlineSteps }
    }

    /// Inline Markdown to HTML: code spans, links, `**bold**`, `*italic*`, `~~strike~~`, backslash escapes, `<https://...>`.
    static func inline(_ text: String) -> String {
        // Work budget: the scans for closing marks can grow with the square of the length. Every step is counted; when
        // the budget of one text is used up, the rest is written as plain escaped text. Nothing is dropped.
        return render(Array(AutolinkLiterals.linking(EmojiShortcodes.replacing(in: text))), depth: 0, budget: Budget())  // PREVIEW-10, 11
    }

    private static func render(_ c: [Character], depth: Int, budget: Budget) -> String {
        if depth > maxInlineDepth { return escape(String(c)) }
        var out = ""
        var i = 0
        let n = c.count
        while i < n {
            if !budget.spend() { out += escape(String(c[i...])); break }
            let ch = c[i]
            // Backslash escape of ASCII punctuation.
            if ch == "\\", i + 1 < n, c[i + 1].isASCII, c[i + 1].isPunctuation || c[i + 1].isSymbol {
                out += escape(String(c[i + 1])); i += 2; continue
            }
            // Code span: a run of backticks, closed by a run of the same length.
            if ch == "`" {
                var run = 0
                while i + run < n, c[i + run] == "`" { run += 1 }
                if let end = closingBackticks(c, from: i + run, length: run, budget: budget) {
                    var code = String(c[(i + run)..<end])
                    if code.count > 2, code.hasPrefix(" "), code.hasSuffix(" "), code.contains(where: { $0 != " " }) {
                        code = String(code.dropFirst().dropLast())
                    }
                    out += "<code>\(escape(code))</code>"
                    i = end + run; continue
                }
                out += String(repeating: "`", count: run); i += run; continue
            }
            // Picture: only the alt text is kept.
            if ch == "!", i + 1 < n, c[i + 1] == "[", let link = linkParts(c, open: i + 1, budget: budget) {
                let alt = String(c[(i + 2)..<link.textEnd])
                out += "<em>[Picture: \(escape(alt))]</em>"
                i = link.next; continue
            }
            // Link.
            if ch == "[", let link = linkParts(c, open: i, budget: budget) {
                let label = render(Array(c[(i + 1)..<link.textEnd]), depth: depth + 1, budget: budget)
                if let href = safeHref(link.target) {
                    out += "<a href=\"\(escape(href))\" rel=\"noopener noreferrer\">\(label)</a>"
                } else {
                    out += label
                }
                i = link.next; continue
            }
            // Autolink <https://...>
            if ch == "<", let close = autolinkEnd(c, from: i, budget: budget) {
                let inner = String(c[(i + 1)..<close])
                let lower = inner.lowercased()
                if (lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:")),
                   let href = safeHref(inner) {
                    out += "<a href=\"\(escape(href))\" rel=\"noopener noreferrer\">\(escape(inner))</a>"
                    i = close + 1; continue
                }
            }
            // Emphasis marks.
            if ch == "*" || ch == "_" || ch == "~" {
                if let (tag, length, end) = emphasis(c, at: i, budget: budget) {
                    let inner = render(Array(c[(i + length)..<end]), depth: depth + 1, budget: budget)
                    out += "<\(tag)>\(inner)</\(tag)>"
                    i = end + length; continue
                }
            }
            out += escape(String(ch)); i += 1
        }
        return out
    }

    /// The `>` that closes `<` within a window of 2,000 characters (no scan to the end of the text). The real length of
    /// the scan is charged to the work budget.
    private static func autolinkEnd(_ c: [Character], from i: Int, budget: Budget) -> Int? {
        let window = min(i + 2_000, c.count)
        let found = c[i..<window].firstIndex(of: ">")
        budget.steps += (found ?? window) - i
        return found
    }

    private static func closingBackticks(_ c: [Character], from start: Int, length: Int, budget: Budget) -> Int? {
        var i = start
        while i < c.count {
            if !budget.spend() { return nil }
            if c[i] == "`" {
                var run = 0
                while i + run < c.count, c[i + run] == "`" { run += 1 }
                if run == length { return i }
                i += run
            } else { i += 1 }
        }
        return nil
    }

    /// `[text](target)` starting at `open` (the `[`). Returns where the text ends, the raw target and the next index.
    private static func linkParts(_ c: [Character], open: Int, budget: Budget) -> (textEnd: Int, target: String, next: Int)? {
        var depth = 0
        var i = open
        var textEnd: Int?
        while i < c.count {
            if !budget.spend() { return nil }
            if c[i] == "\\" { i += 2; continue }
            if c[i] == "`" {
                var run = 0
                while i + run < c.count, c[i + run] == "`" { run += 1 }
                if let end = closingBackticks(c, from: i + run, length: run, budget: budget) { i = end + run; continue }
                i += run; continue
            }
            if c[i] == "[" { depth += 1 } else if c[i] == "]" {
                depth -= 1
                if depth == 0 { textEnd = i; break }
            }
            i += 1
        }
        guard let end = textEnd, end + 1 < c.count, c[end + 1] == "(" else { return nil }
        var paren = 0
        var j = end + 1
        while j < c.count {
            if !budget.spend() { return nil }
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "(" { paren += 1 } else if c[j] == ")" {
                paren -= 1
                if paren == 0 { break }
            }
            j += 1
        }
        guard j < c.count, c[j] == ")" else { return nil }
        // The target is the text up to the first space (a title after it is dropped).
        let inside = String(c[(end + 2)..<j])
        let target = inside.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return (end, target, j + 1)
    }

    /// `**x**`, `*x*`, `__x__`, `_x_`, `~~x~~` starting at `i`: the tag, the mark length and the index of the closing mark.
    private static func emphasis(_ c: [Character], at i: Int, budget: Budget) -> (String, Int, Int)? {
        let mark = c[i]
        var length = 1
        if i + 1 < c.count, c[i + 1] == mark { length = 2 }
        if mark == "~" && length != 2 { return nil }
        let start = i + length
        guard start < c.count, !c[start].isWhitespace, c[start] != mark else { return nil }
        if mark == "_" {
            // Underscores inside a word are plain text.
            if i > 0, c[i - 1].isLetter || c[i - 1].isNumber { return nil }
        }
        var k = start
        while k < c.count {
            if !budget.spend() { return nil }
            if c[k] == "\\" { k += 2; continue }
            if c[k] == "`" {
                var run = 0
                while k + run < c.count, c[k + run] == "`" { run += 1 }
                if let end = closingBackticks(c, from: k + run, length: run, budget: budget) { k = end + run; continue }
                k += run; continue
            }
            if c[k] == mark, k > start, !c[k - 1].isWhitespace {
                var run = 0
                while k + run < c.count, c[k + run] == mark { run += 1 }
                if run >= length {
                    let closeAt = k + run - length
                    if mark == "_", closeAt + length < c.count, c[closeAt + length].isLetter || c[closeAt + length].isNumber {
                        k += run; continue
                    }
                    let tag = mark == "~" ? "del" : (length == 2 ? "strong" : "em")
                    return (tag, length, closeAt)
                }
                k += run; continue
            }
            k += 1
        }
        return nil
    }

    // MARK: Style

    private static let stylesheet = """
    :root { color-scheme: light dark; }
    body { margin: 0; font: 16px/1.6 -apple-system, "Helvetica Neue", Arial, sans-serif; color: #1d1d1f; background: #ffffff; }
    main { max-width: 46rem; margin: 0 auto; padding: 2rem 1.25rem 4rem; }
    h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.6em 0 0.5em; }
    h1 { font-size: 2em; } h2 { font-size: 1.5em; } h3 { font-size: 1.25em; }
    a { color: #0a64d6; }
    code { font: 0.9em ui-monospace, Menlo, monospace; background: rgba(127,127,127,0.15); padding: 0.1em 0.3em; border-radius: 4px; }
    pre { background: rgba(127,127,127,0.12); padding: 0.8em 1em; border-radius: 8px; overflow-x: auto; }
    pre code { background: none; padding: 0; }
    blockquote { margin: 1em 0; padding: 0 1em; border-left: 4px solid rgba(127,127,127,0.5); color: inherit; }
    table { border-collapse: collapse; margin: 1em 0; }
    th, td { border: 1px solid rgba(127,127,127,0.5); padding: 0.35em 0.75em; }
    th { background: rgba(127,127,127,0.12); }
    hr { border: 0; border-top: 1px solid rgba(127,127,127,0.5); margin: 2em 0; }
    .callout { margin: 1em 0; padding: 0.2em 1em; border-left: 4px solid #0a64d6; background: rgba(10,100,214,0.08); border-radius: 4px; }
    .callout.tip { border-color: #1a8f3c; background: rgba(26,143,60,0.08); }
    .callout.important { border-color: #8a46d6; background: rgba(138,70,214,0.08); }
    .callout.warning { border-color: #c77700; background: rgba(199,119,0,0.1); }
    .callout.caution { border-color: #d62d20; background: rgba(214,45,32,0.08); }
    .callout-title { font-weight: 600; margin-bottom: 0; }
    .list .item { margin: 0.2em 0; } .marker { display: inline-block; min-width: 1.4em; }
    .image, .note { font-style: italic; opacity: 0.75; }
    .image img { max-width: 100%; height: auto; font-style: normal; }
    .footnotes { font-size: 0.9em; }
    nav.toc li.toc-more { opacity: 0.7; font-style: italic; }
    nav.toc ul { list-style: none; padding-left: 0; margin: 1em 0; }
    nav.toc li.toc-1 { margin-left: 1.2em; } nav.toc li.toc-2 { margin-left: 2.4em; } nav.toc li.toc-3 { margin-left: 3.6em; }
    nav.toc li.toc-4 { margin-left: 4.8em; } nav.toc li.toc-5 { margin-left: 6em; }
    figure.diagram { margin: 1em 0; } figure.diagram figcaption { font-size: 0.85em; opacity: 0.75; }
    a.anchor { margin-left: 0.4em; text-decoration: none; opacity: 0; font-weight: normal; }
    h1:hover a.anchor, h2:hover a.anchor, h3:hover a.anchor, h4:hover a.anchor, h5:hover a.anchor, h6:hover a.anchor,
    a.anchor:focus { opacity: 0.6; }
    @media print {
      body { color: #000; background: #fff; font-size: 11pt; }
      main { max-width: none; padding: 0; }
      a { color: inherit; text-decoration: underline; }
      a[href^="http"]::after { content: " (" attr(href) ")"; font-size: 0.85em; word-break: break-all; }
      a.anchor { display: none; }
      pre { white-space: pre-wrap; word-break: break-word; border: 1px solid #999; background: none; }
      h1, h2, h3, h4, h5, h6 { break-after: avoid; }
      table, pre, blockquote, .callout, tr { break-inside: avoid; }
      th { background: #eee; }
    }
    @media (prefers-color-scheme: dark) {
      body { color: #f5f5f7; background: #1c1c1e; } a { color: #6cb0ff; }
    }
    @media print { body { color: #000; background: #fff; } a { color: inherit; } }
    """
}
