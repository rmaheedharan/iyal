// R7-02 (FR-DOC-004, FR-DOC-008, AC-DOC-004): Format > Links: Inline Links to Reference Style, and Reference Links to Inline. They act on the
// links in the selected lines, or on the whole document when nothing is selected. Pure text in, one edit out (`FormatEdit`).
//
// To reference: `[a](https://x "t")` becomes `[a][1]` and the definition `[1]: https://x "t"` goes at the end of the document. The same
// address and title share one number; an existing definition with the same address and title is reused; new numbers continue after the
// largest number already used.
// To inline: `[a][1]` and `[a][]` become `[a](https://x "t")` with the address and title of the definition. A definition that nothing
// refers to any more is removed.
// Left as written: images, code spans, fenced code, front matter, escaped brackets, autolinks, links the reader does not understand
// (an address with blanks or brackets, a label with no definition), and a title with a quote of its own kind.
import Foundation

enum LinkStyleConverter {
    private typealias F = MarkdownFormatter

    struct Definition: Equatable { var url: String; var title: String? }

    // MARK: Commands

    static func toReferenceEdit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard let context = Context(ns, selection) else { return nil }
        var definitions = context.definitions
        var order: [String] = []                     // new labels, in the order they are made
        var maxNumber = max(definitions.keys.compactMap { Int($0) }.max() ?? 0, context.reservedNumber)
        func label(for definition: Definition) -> String {
            if let existing = definitions.first(where: { $0.value == definition })?.key { return existing }
            maxNumber += 1
            let name = String(maxNumber)
            definitions[name] = definition
            order.append(name)
            return name
        }
        var lines = context.lines
        var changed = false
        for index in context.selected {
            let original = String(decoding: lines[index].content, as: UTF16.self)
            let converted = convertToReference(original, label: label)
            if converted != original { lines[index].content = Array(converted.utf16); changed = true }
        }
        guard changed else { return nil }
        var text = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        if !order.isEmpty {
            let lineBreak = context.lineBreak
            if let lastUnit = text.utf16.last, lastUnit != F.lf, lastUnit != F.cr { text += lineBreak }
            let lastLine = lines.last(where: { !F.isEmptyOrBlank($0.content) })
            if let lastLine, parseDefinition(String(decoding: lastLine.content, as: UTF16.self)) == nil { text += lineBreak }
            for name in order {
                let d = definitions[name]!
                text += "[\(name)]: \(destination(d.url) ?? d.url)" + (titleSuffix(d.title) ?? "") + lineBreak
            }
        }
        return finish(ns, text)
    }

    static func toInlineEdit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard let context = Context(ns, selection) else { return nil }
        var lines = context.lines
        var used = Set<String>()
        for index in context.selected {
            let original = String(decoding: lines[index].content, as: UTF16.self)
            let converted = convertToInline(original, definitions: context.definitions, used: &used)
            if converted != original { lines[index].content = Array(converted.utf16) }
        }
        guard !used.isEmpty else { return nil }
        // A definition that was used and is not referred to any more goes away.
        var text = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let remaining = referencedLabels(in: lines.indices.filter { context.definitionLines[$0] == nil }.map { String(decoding: lines[$0].content, as: UTF16.self) })
        var keep: [F.Line] = []
        for (index, line) in lines.enumerated() {
            if let name = context.definitionLines[index], used.contains(name), !remaining.contains(name) { continue }
            keep.append(line)
        }
        if keep.count != lines.count {
            // Definitions at the end of the file went: the blank lines that stood in front of them go too.
            if keep.count < lines.count, let last = lines.last, context.definitionLines[lines.count - 1].map(used.contains) == true,
               !remaining.contains(context.definitionLines[lines.count - 1] ?? ""), !last.content.isEmpty {
                while let tail = keep.last, F.isEmptyOrBlank(tail.content), keep.count > 1 { keep.removeLast() }
            }
            text = String(decoding: keep.flatMap { $0.content + $0.ending }, as: UTF16.self)
        }
        return finish(ns, text)
    }

    // MARK: Context

    private struct Context {
        var lines: [F.Line]
        var selected: [Int]
        var definitions: [String: Definition]
        var definitionLines: [Int: String]
        var lineBreak: String
        /// The biggest number used by a line that looks like a definition, also when it is not one this reader understands.
        var reservedNumber = 0

        init?(_ ns: NSString, _ selection: NSRange) {
            guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
                  selection.location + selection.length <= ns.length, ns.length > 0 else { return nil }
            let all = F.selectedLines(ns, NSRange(location: 0, length: ns.length))
            guard let guarded = AutomaticTextGuard.blockGuardedLineStarts(ns, in: all.range) else { return nil }
            lines = all.lines
            let picked = selection.length == 0 ? all.range : F.selectedLines(ns, selection).range
            var starts: [Int] = []
            var position = 0
            selected = []
            definitions = [:]
            definitionLines = [:]
            lineBreak = "\n"
            for (index, line) in lines.enumerated() {
                starts.append(position)
                if lineBreak == "\n", line.ending == [F.cr, F.lf] { lineBreak = "\r\n" }
                let text = String(decoding: line.content, as: UTF16.self)
                if !guarded.contains(position) {
                    if let number = definitionNumber(text) { reservedNumber = max(reservedNumber, number) }
                    if let (name, d) = parseDefinition(text) {
                        if definitions[name.lowercased()] == nil { definitions[name.lowercased()] = d }
                        definitionLines[index] = name.lowercased()
                    } else if position >= picked.location, position < NSMaxRange(picked) || (picked.length == 0 && position == picked.location) {
                        selected.append(index)
                    }
                }
                position += line.content.count + line.ending.count
            }
            // A caret (nothing selected) means the whole document, handled above through `picked`.
        }
    }

    private static func finish(_ ns: NSString, _ text: String) -> FormatEdit? {
        guard text != ns as String else { return nil }
        let whole = NSRange(location: 0, length: ns.length)
        return FormatEdit(range: whole, replacement: text, selection: NSRange(location: 0, length: 0)).minimized(in: ns)
    }

    // MARK: Output forms

    /// The address as it is written in a link or definition: in `<...>` when it holds blanks or brackets. nil when it cannot be written.
    static func destination(_ url: String) -> String? {
        guard !url.contains(where: { $0 == "<" || $0 == ">" || $0 == "\n" }) else { return nil }
        return url.contains(where: { $0 == " " || $0 == "\t" || $0 == "(" || $0 == ")" }) ? "<\(url)>" : url
    }

    /// The title with its leading blank (` "t"`), "" for no title, nil when the title cannot be written.
    static func titleSuffix(_ title: String?) -> String? {
        guard let title else { return "" }
        if !title.contains("\"") { return " \"\(title)\"" }
        if !title.contains("'") { return " '\(title)'" }
        return nil
    }

    // MARK: Definitions

    /// `[label]: address "title"` (up to three blanks of indent). nil for any other line.
    static func parseDefinition(_ line: String) -> (String, Definition)? {
        let c = Array(line)
        var i = 0
        while i < c.count, i < 3, c[i] == " " { i += 1 }
        guard i < c.count, c[i] == "[", i + 1 < c.count, c[i + 1] != "^" else { return nil }
        guard let close = c[(i + 1)...].firstIndex(of: "]"), close > i + 1, close + 1 < c.count, c[close + 1] == ":" else { return nil }
        let name = String(c[(i + 1)..<close])
        guard !name.contains("[") else { return nil }
        var j = close + 2
        while j < c.count, c[j] == " " || c[j] == "\t" { j += 1 }
        var url = ""
        if j < c.count, c[j] == "<", let end = c[j...].firstIndex(of: ">") {
            url = String(c[(j + 1)..<end]); j = end + 1
        } else {
            let start = j
            while j < c.count, c[j] != " ", c[j] != "\t" { j += 1 }
            url = String(c[start..<j])
        }
        guard !url.isEmpty else { return nil }
        while j < c.count, c[j] == " " || c[j] == "\t" { j += 1 }
        if j == c.count { return (name, Definition(url: url, title: nil)) }
        // The title stands in "double", 'single' quotes or (brackets).
        let open = c[j]
        let closer: Character = open == "(" ? ")" : open
        guard open == "\"" || open == "'" || open == "(", c.last == closer, c.count - 1 > j else { return nil }
        let title = String(c[(j + 1)..<(c.count - 1)])
        guard !title.contains(closer) else { return nil }
        return (name, Definition(url: url, title: title))
    }

    private static func definitionNumber(_ line: String) -> Int? {
        let c = Array(line)
        var i = 0
        while i < c.count, i < 3, c[i] == " " { i += 1 }
        guard i < c.count, c[i] == "[" else { return nil }
        var j = i + 1
        var digits = ""
        while j < c.count, c[j].isASCII, c[j].isNumber, digits.count < 9 { digits.append(c[j]); j += 1 }
        guard !digits.isEmpty, j + 1 < c.count, c[j] == "]", c[j + 1] == ":" else { return nil }
        return Int(digits)
    }

    // MARK: Scanning

    /// A link `[text](address "title")` that starts at `i`: the text, the address, the title and the index after it.
    private static func inlineLink(_ c: [Character], at i: Int) -> (text: String, url: String, title: String?, end: Int)? {
        guard let close = closingBracket(c, from: i), close + 1 < c.count, c[close + 1] == "(" else { return nil }
        var j = close + 2
        guard let paren = c[j...].firstIndex(of: ")") else { return nil }
        let inner = String(c[j..<paren]).trimmingCharacters(in: .whitespaces)
        j = paren + 1
        var url = inner
        var title: String?
        if let q = inner.firstIndex(of: " ") {
            url = String(inner[..<q])
            let rest = inner[inner.index(after: q)...].trimmingCharacters(in: .whitespaces)
            guard rest.count >= 2, rest.first == "\"", rest.last == "\"" else { return nil }
            let body = String(rest.dropFirst().dropLast())
            guard !body.contains("\"") else { return nil }
            title = body
        }
        guard !url.isEmpty, !url.contains(where: { "[]()<>\\".contains($0) }) else { return nil }
        let text = String(c[(i + 1)..<close])
        guard !text.isEmpty, !text.contains("[") else { return nil }
        return (text, url, title, j)
    }

    private static func closingBracket(_ c: [Character], from i: Int) -> Int? {
        var depth = 0
        var k = i
        while k < c.count {
            if c[k] == "\\" { k += 2; continue }
            if c[k] == "[" { depth += 1 }
            if c[k] == "]" { depth -= 1; if depth == 0 { return k } }
            k += 1
        }
        return nil
    }

    private static func skipCode(_ c: [Character], at i: Int) -> Int {
        var n = 0
        while i + n < c.count, c[i + n] == "`" { n += 1 }
        var k = i + n
        while k < c.count {
            if c[k] == "`" {
                var m = 0
                while k + m < c.count, c[k + m] == "`" { m += 1 }
                if m == n { return k + m }
                k += m
            } else { k += 1 }
        }
        return i + n
    }

    private static func convertToReference(_ line: String, label: (Definition) -> String) -> String {
        let c = Array(line)
        var out = ""
        var i = 0
        while i < c.count {
            switch c[i] {
            case "\\":
                out.append(c[i]); if i + 1 < c.count { out.append(c[i + 1]) }; i += 2
            case "`":
                let end = skipCode(c, at: i); out += String(c[i..<end]); i = end
            case "[":
                if let link = inlineLink(c, at: i) {
                    if i > 0, c[i - 1] == "!" {
                        out += String(c[i..<link.end])
                    } else {
                        out += "[\(link.text)][\(label(Definition(url: link.url, title: link.title)))]"
                    }
                    i = link.end
                } else { out.append(c[i]); i += 1 }
            default:
                out.append(c[i]); i += 1
            }
        }
        return out
    }

    private static func convertToInline(_ line: String, definitions: [String: Definition], used: inout Set<String>) -> String {
        let c = Array(line)
        var out = ""
        var i = 0
        while i < c.count {
            switch c[i] {
            case "\\":
                out.append(c[i]); if i + 1 < c.count { out.append(c[i + 1]) }; i += 2
            case "`":
                let end = skipCode(c, at: i); out += String(c[i..<end]); i = end
            case "[":
                guard let close = closingBracket(c, from: i), close > i + 1 else { out.append(c[i]); i += 1; continue }
                let text = String(c[(i + 1)..<close])
                var name: String?
                var end = close + 1
                if close + 1 < c.count, c[close + 1] == "[", let second = closingBracket(c, from: close + 1) {
                    let inside = String(c[(close + 2)..<second])
                    name = inside.isEmpty ? text : inside
                    end = second + 1
                }
                if let name, !text.contains("["), !(i > 0 && c[i - 1] == "!"), let d = definitions[name.lowercased()],
                   let address = destination(d.url), let title = titleSuffix(d.title) {
                    used.insert(name.lowercased())
                    out += "[\(text)](\(address)\(title))"
                    i = end
                } else {
                    out.append(c[i]); i += 1
                }
            default:
                out.append(c[i]); i += 1
            }
        }
        return out
    }

    /// The labels that the given lines still refer to (`[text][label]` and `[label][]`).
    private static func referencedLabels(in lines: [String]) -> Set<String> {
        var found = Set<String>()
        for line in lines {
            let c = Array(line)
            var i = 0
            while i < c.count {
                if c[i] == "[", let close = closingBracket(c, from: i) {
                    let text = String(c[(i + 1)..<close])
                    if close + 1 < c.count, c[close + 1] == "[", let second = closingBracket(c, from: close + 1) {
                        let inside = String(c[(close + 2)..<second])
                        found.insert((inside.isEmpty ? text : inside).lowercased())
                    } else if !(close + 1 < c.count && c[close + 1] == "(") {
                        found.insert(text.lowercased())          // a shortcut reference: [docs]
                    }
                    i += 1
                } else { i += 1 }
            }
        }
        return found
    }
}
