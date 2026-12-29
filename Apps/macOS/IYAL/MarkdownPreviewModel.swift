// PREVIEW-1 (FR-DOC-005 tables and images, read only; AC-DOC-003, AC-DOC-004 first part): the blocks of the preview pane.
//
// Reads the document text only. It never changes a byte and writes nothing. It is a small, safe, line based reader for
// the preview: the editor and the saved bytes do not depend on it. What it cannot show well (HTML, front matter,
// Mermaid, footnotes) is shown as source, the safe fallback of UXC-DOC-02 DOC-G04, and is never dropped.
import Foundation

/// Column alignment of a table (GFM delimiter row `:--`, `:-:`, `--:`).
enum PreviewAlignment: Equatable, Sendable {
    case leading, center, trailing
}

/// One item of a list. Nesting is shown by `depth` (0 is the outer list).
struct PreviewListItem: Equatable, Sendable {
    let depth: Int
    /// "•" for a bullet, "3." for a numbered item (the real number as written, counting up from the first one).
    let marker: String
    /// nil for a normal item, true or false for a task item (`[x]` or `[ ]`).
    let checked: Bool?
    /// Raw inline Markdown of the item (several lines are joined with a space).
    let text: String
}

struct PreviewFootnote: Equatable, Sendable {
    let number: Int
    let id: String
    /// Raw inline Markdown of the note.
    let text: String
}

/// GitHub alert kinds (`> [!NOTE]`).
enum PreviewCalloutKind: String, Equatable, Sendable, CaseIterable {
    case note = "NOTE", tip = "TIP", important = "IMPORTANT", warning = "WARNING", caution = "CAUTION"
}

indirect enum PreviewBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    /// A paragraph that is only one image: `![alt](source "title")`.
    case image(alt: String, source: String, title: String?)
    case list(items: [PreviewListItem])
    case quote(blocks: [PreviewBlock])
    /// A GitHub alert: a quote whose first line is `[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]` or `[!CAUTION]`.
    case callout(kind: PreviewCalloutKind, blocks: [PreviewBlock])
    case code(language: String?, text: String)
    /// A Mermaid fence. Drawing it comes with the diagram work; for now the source is shown, kept as is.
    case diagram(source: String)
    case rule
    /// The footnotes of the document, in the order they are defined, shown at the end (FR-DOC-005, footnotes).
    case footnotes(items: [PreviewFootnote])
    case table(header: [String], alignments: [PreviewAlignment], rows: [[String]])
    /// A paragraph that is only `[TOC]` (or `[[toc]]`) shown as the list of the document's headings, each a link to its
    /// heading (PREVIEW-14). `more` counts the headings left out when the list was cut. The source text is not changed; other tools show the same marker as a contents list.
    case tableOfContents(entries: [PreviewTOCEntry], more: Int)
    /// HTML and other things the preview does not draw. `label` names what it is.
    case source(label: String, text: String)
}

/// One line of a table of contents: how deep it sits (0 is the shallowest heading level used), its plain title and the
/// anchor of its heading (the same anchor the preview and the HTML export use).
struct PreviewTOCEntry: Equatable, Sendable {
    let depth: Int
    let title: String
    let anchor: String
}

/// The result of reading a document for the preview.
struct PreviewDocument: Equatable, Sendable {
    var blocks: [PreviewBlock]
    /// True when the document was longer than the limits and the end is not shown.
    var truncated: Bool
}

enum MarkdownPreviewModel {
    /// Above this many UTF-16 units the preview is not built (the same size idea as the outline).
    static let maxUnits = 2_000_000
    static let maxBlocks = 5_000
    static let maxTableColumns = 64
    static let maxTableRows = 2_000
    static let maxQuoteDepth = 6

    static func document(from text: String) -> PreviewDocument {
        if text.utf16.count > maxUnits {
            return PreviewDocument(blocks: [], truncated: true)
        }
        var lines = splitLines(text)
        var blocks: [PreviewBlock] = []
        // Front matter: the first line is `---`, a later line is `---` or `...`, and what is between looks like key/value text.
        if let close = frontMatterEnd(lines) {
            let body = lines[1..<close].joined(separator: "\n")
            blocks.append(.source(label: "Front matter, kept as is", text: body))
            lines.removeFirst(close + 1)
        }
        var truncated = false
        blocks += parse(lines, depth: 0, truncated: &truncated)
        blocks = applyFootnotes(blocks)
        blocks = applyTableOfContents(blocks)
        return PreviewDocument(blocks: blocks, truncated: truncated)
    }

    // MARK: Table of contents

    static let maxTOCEntries = 300

    /// True for a paragraph that is only the marker `[TOC]` or `[[toc]]` (any case, spaces around are ignored).
    static func isTOCMarker(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t == "[toc]" || t == "[[toc]]"
    }

    /// Replaces each top level `[TOC]` paragraph with the list of the top level headings. Without any heading the
    /// paragraph stays as typed. The list is cut at `maxTOCEntries`.
    static func applyTableOfContents(_ blocks: [PreviewBlock]) -> [PreviewBlock] {
        guard blocks.contains(where: { if case .paragraph(let t) = $0 { return isTOCMarker(t) } else { return false } }) else { return blocks }
        var keys: [Int: String] = [:]
        for (key, index) in PreviewAnchors.index(of: blocks) { keys[index] = key }
        var raw: [(level: Int, title: String, anchor: String)] = []
        var more = 0
        for (i, block) in blocks.enumerated() {
            guard case .heading(let level, let text) = block, let key = keys[i], !key.isEmpty else { continue }
            let title = PreviewAnchors.stripInlineMarks(text).trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty { continue }
            if raw.count < maxTOCEntries { raw.append((level, title, key)) } else { more += 1 }
        }
        guard let shallowest = raw.map(\.level).min() else { return blocks }
        let entries = raw.map { PreviewTOCEntry(depth: min(max($0.level - shallowest, 0), 5), title: $0.title, anchor: $0.anchor) }
        return blocks.map { block in
            if case .paragraph(let t) = block, isTOCMarker(t) { return .tableOfContents(entries: entries, more: more) }
            return block
        }
    }

    // MARK: Footnotes

    /// A paragraph that starts `[^id]: text` is a footnote definition: it moves to a list at the end, and every `[^id]`
    /// of the text becomes its number as a raised digit. A reference with no definition stays as typed.
    static func applyFootnotes(_ blocks: [PreviewBlock]) -> [PreviewBlock] {
        var definitions: [String: String] = [:]   // id -> raw note text
        let rest = removingDefinitions(from: blocks, into: &definitions)
        guard !definitions.isEmpty else { return blocks }
        // Numbers follow the order of first use in the text, as on GitHub. A note that is never used goes last.
        var order: [String] = []
        for block in rest { collectReferences(in: block, defined: definitions, into: &order) }
        for id in definitions.keys.sorted() where !order.contains(id) { order.append(id) }
        let numbers = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0 + 1) })
        var result = rest.map { replacingReferences(in: $0, numbers: numbers) }
        let items = order.map { id in
            PreviewFootnote(number: numbers[id] ?? 0, id: id,
                            text: replacingReferences(definitions[id] ?? "", numbers: numbers).replacingOccurrences(of: "\n", with: " "))
        }
        result.append(.footnotes(items: items))
        return result
    }

    /// The blocks without footnote definitions. A definition may stand at the top, inside a quote or an alert, or as an
    /// item of a list (PREVIEW-7-F4); a quote, alert or list that held only definitions disappears. The first definition
    /// of an id wins; a later one with the same id stays where it is, as typed.
    private static func removingDefinitions(from blocks: [PreviewBlock], into definitions: inout [String: String]) -> [PreviewBlock] {
        var result: [PreviewBlock] = []
        for block in blocks {
            switch block {
            case .paragraph(let text):
                if let note = footnoteDefinition(text, number: 0), definitions[note.id] == nil { definitions[note.id] = note.text }
                else { result.append(block) }
            case .quote(let inner):
                let kept = removingDefinitions(from: inner, into: &definitions)
                if inner.isEmpty { result.append(block) } else if !kept.isEmpty { result.append(.quote(blocks: kept)) }
            case .callout(let kind, let inner):
                let kept = removingDefinitions(from: inner, into: &definitions)
                if inner.isEmpty || !kept.isEmpty { result.append(.callout(kind: kind, blocks: kept)) }
            case .list(let items):
                var keptItems: [PreviewListItem] = []
                var starts: [Int?] = []              // for each kept item: the number its group (same parent, same level) started at
                var removedStack: [Int] = []         // depths of taken out items whose subtree we are still in
                var removedAny = false
                var groupNumber: [Int: Int?] = [:]   // original depth -> the number the first item of the group had
                for item in items {
                    while let d = removedStack.last, item.depth <= d { removedStack.removeLast() }
                    for depth in Array(groupNumber.keys) where depth > item.depth { groupNumber[depth] = nil }
                    if groupNumber[item.depth] == nil { groupNumber[item.depth] = .some(number(of: item.marker)) }
                    // A task item (with a box) is never taken for a definition.
                    if item.checked == nil, let note = footnoteDefinition(item.text, number: 0), definitions[note.id] == nil {
                        definitions[note.id] = note.text
                        removedStack.append(item.depth)
                        removedAny = true
                        continue
                    }
                    // The subtree of a taken out item stays, one level up for each taken out parent (a child takes the
                    // level of the item that went away).
                    keptItems.append(PreviewListItem(depth: item.depth - removedStack.count, marker: item.marker,
                                                     checked: item.checked, text: item.text))
                    starts.append(groupNumber[item.depth - removedStack.count] ?? groupNumber[item.depth] ?? nil)
                }
                if !keptItems.isEmpty { result.append(.list(items: removedAny ? renumbered(keptItems, starts: starts) : keptItems)) }
            default:
                result.append(block)
            }
        }
        return result
    }

    /// After items were taken out of a numbered list: the numbers of each level count up again without a gap. Every group
    /// (items of one level under one parent) starts at the number its first item had, also when that item was taken
    /// out. A new sub-list starts again when its parent changes: an item forgets the counters of all deeper levels.
    private static func renumbered(_ items: [PreviewListItem], starts: [Int?]) -> [PreviewListItem] {
        var next: [Int: Int] = [:]            // depth -> the number the next numbered item of that depth gets
        return items.enumerated().map { index, item in
            for depth in Array(next.keys) where depth > item.depth { next[depth] = nil }
            guard let number = number(of: item.marker) else { return item }
            let n = next[item.depth] ?? starts[index] ?? number
            next[item.depth] = n + 1
            return PreviewListItem(depth: item.depth, marker: "\(n).", checked: item.checked, text: item.text)
        }
    }

    /// The number of a marker like "3." (nil for a bullet).
    private static func number(of marker: String) -> Int? {
        marker.hasSuffix(".") ? Int(marker.dropLast()) : nil
    }

    private static func referenceIDs(in text: String, defined: [String: String]) -> [String] {
        var ids: [String] = []
        var index = text.startIndex
        var inCode = false
        while index < text.endIndex {
            let ch = text[index]
            if ch == "`" { inCode.toggle() }
            if !inCode, text[index...].hasPrefix("[^"), let close = text[index...].firstIndex(of: "]") {
                let id = String(text[text.index(index, offsetBy: 2)..<close])
                if defined[id] != nil { ids.append(id) }
            }
            index = text.index(after: index)
        }
        return ids
    }

    private static func collectReferences(in block: PreviewBlock, defined: [String: String], into order: inout [String]) {
        func add(_ text: String) { for id in referenceIDs(in: text, defined: defined) where !order.contains(id) { order.append(id) } }
        switch block {
        case .heading(_, let text), .paragraph(let text): add(text)
        case .list(let items): items.forEach { add($0.text) }
        case .quote(let blocks), .callout(_, let blocks): blocks.forEach { collectReferences(in: $0, defined: defined, into: &order) }
        case .table(let header, _, let rows): header.forEach(add); rows.forEach { $0.forEach(add) }
        default: break
        }
    }

    private static func footnoteDefinition(_ text: String, number: Int) -> PreviewFootnote? {
        guard text.hasPrefix("[^"), let close = text.range(of: "]:") else { return nil }
        let id = String(text[text.index(text.startIndex, offsetBy: 2)..<close.lowerBound])
        guard !id.isEmpty, !id.contains(" "), !id.contains("]"), !id.contains("[") else { return nil }
        let body = text[close.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return PreviewFootnote(number: number, id: id, text: body)
    }

    private static let raised: [Character: Character] = ["0": "\u{2070}", "1": "\u{00B9}", "2": "\u{00B2}", "3": "\u{00B3}",
                                                          "4": "\u{2074}", "5": "\u{2075}", "6": "\u{2076}", "7": "\u{2077}",
                                                          "8": "\u{2078}", "9": "\u{2079}"]

    static func replacingReferences(_ text: String, numbers: [String: Int]) -> String {
        guard text.contains("[^") else { return text }
        var out = ""
        var index = text.startIndex
        var inCode = false
        while index < text.endIndex {
            if text[index] == "`" { inCode.toggle() }
            if !inCode, text[index...].hasPrefix("[^"), let close = text[index...].firstIndex(of: "]") {
                let id = String(text[text.index(index, offsetBy: 2)..<close])
                if let number = numbers[id], !id.isEmpty {
                    out += String(number).map { String(raised[$0] ?? $0) }.joined()
                    index = text.index(after: close)
                    continue
                }
            }
            out.append(text[index])
            index = text.index(after: index)
        }
        return out
    }

    private static func replacingReferences(in block: PreviewBlock, numbers: [String: Int]) -> PreviewBlock {
        func r(_ t: String) -> String { replacingReferences(t, numbers: numbers) }
        switch block {
        case .heading(let level, let text): return .heading(level: level, text: r(text))
        case .paragraph(let text): return .paragraph(text: r(text))
        case .list(let items):
            return .list(items: items.map { PreviewListItem(depth: $0.depth, marker: $0.marker, checked: $0.checked, text: r($0.text)) })
        case .quote(let blocks): return .quote(blocks: blocks.map { replacingReferences(in: $0, numbers: numbers) })
        case .callout(let kind, let blocks): return .callout(kind: kind, blocks: blocks.map { replacingReferences(in: $0, numbers: numbers) })
        case .table(let header, let alignments, let rows):
            return .table(header: header.map(r), alignments: alignments, rows: rows.map { $0.map(r) })
        default: return block
        }
    }

    // MARK: Lines

    static func splitLines(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for character in text {
            // `\r\n` is one Character in Swift, so a CRLF line ends here as well.
            if character == "\n" || character == "\r\n" || character == "\r" {
                result.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        result.append(current)
        return result
    }

    /// The index of the closing line of the front matter at the start of `lines`, or nil when there is none. One check
    /// for the preview and for the word count, so both agree on what is front matter.
    static func frontMatterEnd(_ lines: [String]) -> Int? {
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---",
              let close = lines.dropFirst().prefix(maxFrontMatterLines + 1).firstIndex(where: { isFrontMatterCloser($0) }),
              looksLikeFrontMatter(lines[1..<close]) else { return nil }
        return close
    }

    /// Front matter longer than this many lines is not read as front matter (a `---` rule far below the top of a normal
    /// document must not hide the text between the two rules, PREVIEW-1-F2).
    static let maxFrontMatterLines = 200

    /// Front matter is key/value text: its first non blank line has a colon, starts a list or is a comment. This keeps a
    /// `---` rule near the top of a normal document from hiding the text below it.
    private static func looksLikeFrontMatter(_ body: ArraySlice<String>) -> Bool {
        guard let first = body.first(where: { !isBlank($0) }) else { return true }
        let t = first.trimmingCharacters(in: .whitespaces)
        return t.contains(":") || t.hasPrefix("-") || t.hasPrefix("#")
    }

    private static func isFrontMatterCloser(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed == "---" || trimmed == "..."
    }

    private static func indent(of line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 } else if ch == "\t" { count += 4 } else { break }
        }
        return count
    }

    private static func isBlank(_ line: String) -> Bool {
        line.allSatisfy { $0 == " " || $0 == "\t" }
    }

    // MARK: Blocks

    private static func parse(_ lines: [String], depth: Int, truncated: inout Bool) -> [PreviewBlock] {
        var blocks: [PreviewBlock] = []
        var paragraph: [String] = []
        var i = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let joined = paragraph.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
            let indented = indent(of: paragraph[0]) >= 4
            paragraph = []
            // A paragraph indented by 4 spaces (or a tab) right after a footnote definition belongs to that note.
            if indented, standaloneImage(joined) == nil, case .paragraph(let note)? = blocks.last,
               footnoteDefinition(note, number: 0) != nil {
                blocks[blocks.count - 1] = .paragraph(text: note + "\n" + joined)
                return
            }
            if let image = standaloneImage(joined) {
                blocks.append(.image(alt: image.alt, source: image.source, title: image.title))
            } else {
                blocks.append(.paragraph(text: joined))
            }
        }

        while i < lines.count {
            if blocks.count >= maxBlocks { truncated = true; break }
            let line = lines[i]
            if isBlank(line) { flushParagraph(); i += 1; continue }
            let ind = indent(of: line)

            // Fenced code (backticks or tildes). Mermaid fences are diagrams.
            if ind < 4, let fence = fenceOpening(line) {
                flushParagraph()
                var body: [String] = []
                var j = i + 1
                while j < lines.count, !closesFence(lines[j], marker: fence.marker, length: fence.length) {
                    body.append(lines[j]); j += 1
                }
                let text = body.joined(separator: "\n")
                if fence.language?.lowercased() == "mermaid" {
                    blocks.append(.diagram(source: text))
                } else {
                    blocks.append(.code(language: fence.language, text: text))
                }
                i = min(j + 1, lines.count)
                continue
            }

            // Setext heading: the line before is a paragraph.
            if !paragraph.isEmpty, ind < 4, let level = setextLevel(line) {
                let text = paragraph.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                paragraph = []
                blocks.append(.heading(level: level, text: text))
                i += 1
                continue
            }

            if ind < 4, let heading = atxHeading(line) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                i += 1
                continue
            }

            if ind < 4, isRule(line) {
                flushParagraph()
                blocks.append(.rule)
                i += 1
                continue
            }

            // Quote: the following lines that start with `>`.
            if ind < 4, line.drop(while: { $0 == " " }).first == ">" {
                flushParagraph()
                var inner: [String] = []
                var j = i
                while j < lines.count, lines[j].drop(while: { $0 == " " }).first == ">" {
                    var rest = lines[j].drop(while: { $0 == " " }).dropFirst()
                    if rest.first == " " { rest = rest.dropFirst() }
                    inner.append(String(rest)); j += 1
                }
                if depth < maxQuoteDepth {
                    if let first = inner.first, let kind = calloutKind(first) {
                        blocks.append(.callout(kind: kind, blocks: parse(Array(inner.dropFirst()), depth: depth + 1, truncated: &truncated)))
                    } else {
                        blocks.append(.quote(blocks: parse(inner, depth: depth + 1, truncated: &truncated)))
                    }
                } else {
                    blocks.append(.source(label: "Markdown source", text: inner.joined(separator: "\n")))
                }
                i = j
                continue
            }

            // List.
            // A list can start right after a paragraph line when it is a bullet or starts at 1 (CommonMark).
            if let item = listItem(line), paragraph.isEmpty || (!item.rest.isEmpty && (item.ordered == nil || item.ordered == 1)) {
                flushParagraph()
                let (items, next) = readList(lines, from: i)
                blocks.append(.list(items: items))
                i = next
                continue
            }

            // Table: a header row, then a delimiter row with the same number of columns.
            if paragraph.isEmpty, line.contains("|"), i + 1 < lines.count,
               let table = readTable(lines, from: i) {
                blocks.append(table.block)
                i = table.next
                continue
            }

            // HTML block: shown as source (the preview never runs or draws HTML).
            if paragraph.isEmpty, ind < 4, startsHTMLBlock(line) {
                var j = i
                var body: [String] = []
                while j < lines.count, !isBlank(lines[j]) { body.append(lines[j]); j += 1 }
                blocks.append(.source(label: "HTML", text: body.joined(separator: "\n")))
                i = j
                continue
            }

            paragraph.append(line)
            i += 1
        }
        flushParagraph()
        return blocks
    }

    // MARK: Pieces

    private static func calloutKind(_ firstLine: String) -> PreviewCalloutKind? {
        let t = firstLine.trimmingCharacters(in: .whitespaces)
        guard t.hasPrefix("[!"), t.hasSuffix("]") else { return nil }
        return PreviewCalloutKind(rawValue: String(t.dropFirst(2).dropLast()).uppercased())
    }

    private static func fenceOpening(_ line: String) -> (marker: Character, length: Int, language: String?)? {
        let rest = line.drop(while: { $0 == " " })
        guard let marker = rest.first, marker == "`" || marker == "~" else { return nil }
        let run = rest.prefix(while: { $0 == marker })
        guard run.count >= 3 else { return nil }
        let info = rest.dropFirst(run.count).trimmingCharacters(in: .whitespaces)
        if marker == "`" && info.contains("`") { return nil }
        let language = info.split(separator: " ").first.map(String.init)
        return (marker, run.count, language?.isEmpty == true ? nil : language)
    }

    private static func closesFence(_ line: String, marker: Character, length: Int) -> Bool {
        let rest = line.drop(while: { $0 == " " })
        let run = rest.prefix(while: { $0 == marker })
        guard run.count >= length else { return false }
        return rest.dropFirst(run.count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    private static func atxHeading(_ line: String) -> (level: Int, text: String)? {
        let rest = line.drop(while: { $0 == " " })
        let hashes = rest.prefix(while: { $0 == "#" })
        guard (1...6).contains(hashes.count) else { return nil }
        let after = rest.dropFirst(hashes.count)
        guard after.isEmpty || after.first == " " || after.first == "\t" else { return nil }
        var text = after.trimmingCharacters(in: .whitespaces)
        // Closing run of `#` (only when it is separated by a space).
        if let lastSpace = text.lastIndex(where: { $0 == " " || $0 == "\t" }),
           text[text.index(after: lastSpace)...].allSatisfy({ $0 == "#" }) {
            text = String(text[..<lastSpace]).trimmingCharacters(in: .whitespaces)
        } else if text.allSatisfy({ $0 == "#" }) {
            text = ""
        }
        return (hashes.count, text)
    }

    private static func setextLevel(_ line: String) -> Int? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.allSatisfy({ $0 == "=" }) { return 1 }
        if trimmed.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.filter { $0 != " " && $0 != "\t" }
        guard compact.count >= 3, let first = compact.first, first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func startsHTMLBlock(_ line: String) -> Bool {
        let rest = line.drop(while: { $0 == " " })
        guard rest.first == "<" else { return false }
        let second = rest.dropFirst().first
        if second == "!" || second == "?" || second == "/" { return true }
        return second?.isLetter == true
    }

    // MARK: Lists

    /// `(indent, marker text, ordered number?, rest)` when the line starts a list item.
    private static func listItem(_ line: String) -> (indent: Int, ordered: Int?, rest: String)? {
        let ind = indent(of: line)
        let body = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let first = body.first else { return nil }
        if (first == "-" || first == "*" || first == "+") {
            let after = body.dropFirst()
            if after.isEmpty { return (ind, nil, "") }
            if after.first == " " || after.first == "\t" {
                // `- - -` and `* * *` are rules, not lists.
                if isRule(line) { return nil }
                return (ind, nil, after.trimmingCharacters(in: .whitespaces))
            }
            return nil
        }
        let digits = body.prefix(while: { $0.isASCII && $0.isNumber })
        guard (1...9).contains(digits.count), let number = Int(digits) else { return nil }
        let afterDigits = body.dropFirst(digits.count)
        guard let delimiter = afterDigits.first, delimiter == "." || delimiter == ")" else { return nil }
        let after = afterDigits.dropFirst()
        if after.isEmpty { return (ind, number, "") }
        guard after.first == " " || after.first == "\t" else { return nil }
        return (ind, number, after.trimmingCharacters(in: .whitespaces))
    }

    private static func readList(_ lines: [String], from start: Int) -> ([PreviewListItem], Int) {
        var items: [PreviewListItem] = []
        var indents: [Int] = []        // open nesting levels
        var counters: [Int: Int] = [:] // next number for an ordered level
        var i = start
        while i < lines.count {
            let line = lines[i]
            if isBlank(line) {
                // A blank line stays inside the list only when the next non blank line is an item or is indented.
                var j = i + 1
                while j < lines.count, isBlank(lines[j]) { j += 1 }
                guard j < lines.count, listItem(lines[j]) != nil || indent(of: lines[j]) >= 2, !items.isEmpty else { break }
                if listItem(lines[j]) == nil { // an indented paragraph of the last item
                    i = j
                    continue
                }
                i = j
                continue
            }
            if let item = listItem(line) {
                while let last = indents.last, item.indent < last { indents.removeLast(); counters[indents.count] = nil }
                if indents.last == nil || item.indent > indents.last! + 0 && item.indent >= (indents.last ?? 0) + 2 {
                    indents.append(item.indent)
                }
                let level = max(indents.count - 1, 0)
                let marker: String
                if let number = item.ordered {
                    let value = counters[level] ?? number
                    marker = "\(value)."
                    counters[level] = value + 1
                } else {
                    marker = "\u{2022}"
                }
                var text = item.rest
                var checked: Bool?
                if text.hasPrefix("[ ]") || text.hasPrefix("[x]") || text.hasPrefix("[X]") {
                    let after = text.dropFirst(3)
                    if after.isEmpty || after.first == " " {
                        checked = !text.hasPrefix("[ ]")
                        text = after.trimmingCharacters(in: .whitespaces)
                    }
                }
                items.append(PreviewListItem(depth: min(level, 6), marker: marker, checked: checked, text: text))
                i += 1
                continue
            }
            // Not an item: a continuation line of the last item only when it is indented and not a new block.
            if indent(of: line) >= 2, !items.isEmpty, fenceOpening(line) == nil, atxHeading(line) == nil {
                let last = items.removeLast()
                let more = line.trimmingCharacters(in: .whitespaces)
                items.append(PreviewListItem(depth: last.depth, marker: last.marker, checked: last.checked,
                                             text: last.text.isEmpty ? more : last.text + " " + more))
                i += 1
                continue
            }
            break
        }
        return (items, max(i, start + 1))
    }

    // MARK: Tables

    private static func splitCells(_ line: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var escaped = false
        for ch in line {
            if escaped {
                // `\|` is a literal pipe; other escapes stay for the inline reader.
                if ch != "|" { current.append("\\") }
                current.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        if escaped { current.append("\\") }
        cells.append(current)
        var trimmed = cells.map { $0.trimmingCharacters(in: .whitespaces) }
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("|"), trimmed.first == "" { trimmed.removeFirst() }
        if line.trimmingCharacters(in: .whitespaces).hasSuffix("|"), !line.hasSuffix("\\|"), trimmed.last == "" { trimmed.removeLast() }
        return trimmed
    }

    private static func alignments(fromDelimiter line: String) -> [PreviewAlignment]? {
        guard line.contains("-"), line.allSatisfy({ " \t|:-".contains($0) }) else { return nil }
        let cells = splitCells(line)
        guard !cells.isEmpty else { return nil }
        var result: [PreviewAlignment] = []
        for cell in cells {
            let left = cell.hasPrefix(":")
            let right = cell.hasSuffix(":")
            let core = cell.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            guard !core.isEmpty, core.allSatisfy({ $0 == "-" }) else { return nil }
            result.append(left && right ? .center : (right ? .trailing : .leading))
        }
        return result
    }

    private static func readTable(_ lines: [String], from start: Int) -> (block: PreviewBlock, next: Int)? {
        guard let aligns = alignments(fromDelimiter: lines[start + 1]) else { return nil }
        let header = splitCells(lines[start])
        guard header.count == aligns.count, header.count <= maxTableColumns else { return nil }
        var rows: [[String]] = []
        var i = start + 2
        while i < lines.count, !isBlank(lines[i]), lines[i].contains("|"), rows.count < maxTableRows {
            var cells = splitCells(lines[i])
            // GFM: extra cells are dropped, missing cells are empty.
            if cells.count > header.count { cells = Array(cells.prefix(header.count)) }
            while cells.count < header.count { cells.append("") }
            rows.append(cells)
            i += 1
        }
        return (.table(header: header, alignments: aligns, rows: rows), i)
    }

    // MARK: Images

    /// `![alt](source "title")` and nothing else in the paragraph.
    static func standaloneImage(_ paragraph: String) -> (alt: String, source: String, title: String?)? {
        let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("!["), text.hasSuffix(")"), !text.contains("\n") else { return nil }
        guard let closeAlt = text.range(of: "](") else { return nil }
        let alt = String(text[text.index(text.startIndex, offsetBy: 2)..<closeAlt.lowerBound])
        guard !alt.contains("]"), !alt.contains("[") else { return nil }
        var inside = String(text[closeAlt.upperBound..<text.index(before: text.endIndex)])
        inside = inside.trimmingCharacters(in: .whitespaces)
        var title: String?
        if inside.hasSuffix("\""), let open = inside.dropLast().lastIndex(of: "\""),
           open > inside.startIndex, inside[inside.index(before: open)] == " " {
            title = String(inside[inside.index(after: open)..<inside.index(before: inside.endIndex)])
            inside = String(inside[..<open]).trimmingCharacters(in: .whitespaces)
        }
        if inside.hasPrefix("<"), inside.hasSuffix(">"), inside.count >= 2 {
            inside = String(inside.dropFirst().dropLast())
        } else if inside.contains(" ") || inside.contains("(") || inside.contains(")") {
            return nil  // not a simple destination: shown as text so nothing is guessed
        }
        guard !inside.isEmpty else { return nil }
        return (alt, inside, title)
    }
}

// MARK: - Image paths

/// Where a preview image comes from. The preview loads local files inside the workspace only (remote data is never
/// fetched without an explicit user action; nothing outside the open folder is read).
enum PreviewImageSource: Equatable, Sendable {
    case file(URL)
    /// A web address or another scheme: not loaded. Shown as a note.
    case remote(String)
    /// The path leads outside the open folder (`../`, absolute, or a link that points out).
    case outsideWorkspace
    /// A file type the preview does not draw yet (for example SVG, which waits for its sanitiser decision).
    case unsupported(String)
}

enum PreviewImagePath {
    static let drawable: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tif", "tiff", "bmp"]
    /// Larger files are not loaded into the preview.
    static let maxBytes = 25 * 1024 * 1024

    static func resolve(_ source: String, documentFolder: URL, workspaceRoot: URL) -> PreviewImageSource {
        var path = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.lowercased().hasPrefix("//") || path.contains("://")
            || path.lowercased().hasPrefix("data:") || path.lowercased().hasPrefix("file:")
            || path.lowercased().hasPrefix("javascript:") {
            return .remote(path)
        }
        if let cut = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = String(path[..<cut]) }
        path = path.removingPercentEncoding ?? path
        guard !path.isEmpty, !path.contains("\0") else { return .outsideWorkspace }

        let ext = (path as NSString).pathExtension.lowercased()
        guard let candidate = insideWorkspace(path, documentFolder: documentFolder, workspaceRoot: workspaceRoot) else {
            return .outsideWorkspace
        }
        if ext == "svg" { return .unsupported("SVG preview comes later") }
        guard drawable.contains(ext) else { return .unsupported("This image type is not shown yet") }
        return .file(candidate)
    }
}

extension PreviewImagePath {
    /// Folders that a path starting with `/` usually means on the disk, not in the open folder.
    static let systemRoots = ["users", "home", "volumes", "private", "tmp", "var", "etc", "system", "library", "opt", "usr", "mnt", "root"]

    /// The note for a picture that was not found. A path that starts with `/` is read from the open folder (as on GitHub),
    /// not from the disk, so `/Users/me/a.png` does not mean that file: the note says so (PREVIEW-1-F3).
    static func notFoundNote(source: String, name: String) -> String {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/"), !trimmed.hasPrefix("//"),
           let first = trimmed.dropFirst().split(separator: "/").first, systemRoots.contains(first.lowercased()) {
            return "Image not found: \(name). A path that starts with / is read from the open folder, not from the disk. Use a path relative to this file."
        }
        return "Image not found or not readable: \(name)"
    }

    /// The resolved file URL of a relative (or root relative `/x`) path when it stays inside the open folder, else nil.
    /// The path is already free of `#`, `?` and percent codes.
    static func insideWorkspace(_ path: String, documentFolder: URL, workspaceRoot: URL) -> URL? {
        let rootResolved = realPath(workspaceRoot)
        let base: URL = path.hasPrefix("/") ? workspaceRoot : documentFolder
        let relative = path.hasPrefix("/") ? String(path.dropFirst()) : path
        // Lexical clean up first (`..`), then every link of the part that exists is resolved. The file that is read
        // later is exactly this resolved path, so what is checked is what is opened.
        let lexical = URL(fileURLWithPath: base.path, isDirectory: true).appendingPathComponent(relative).standardizedFileURL
        let candidate = realPath(lexical)
        let rootPath = rootResolved.path.hasSuffix("/") ? rootResolved.path : rootResolved.path + "/"
        return candidate.path.hasPrefix(rootPath) ? candidate : nil
    }

    /// Resolves links in the longest part of the path that exists, then adds the rest unchanged. (`resolvingSymlinksInPath`
    /// alone leaves a path unchanged when its last part is missing, which would hide a link that points out.)
    static func realPath(_ url: URL) -> URL {
        var existing = url.standardizedFileURL
        var rest: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.pathComponents.count > 1 {
            rest.insert(existing.lastPathComponent, at: 0)
            existing = existing.deletingLastPathComponent()
        }
        var result = existing.resolvingSymlinksInPath()
        for part in rest { result = result.appendingPathComponent(part) }
        return result.standardizedFileURL
    }
}

// MARK: - Links

/// Where a link of the preview goes (FR-DOC-008, internal document links).
enum PreviewLinkTarget: Equatable, Sendable {
    /// `http`, `https` or `mailto`: opened by the system.
    case web(URL)
    /// A file inside the open folder.
    case workspaceFile(URL)
    /// `#section` in the same document: not followed yet.
    case anchor(String)
    /// Any other scheme, or a path that leaves the open folder: shown as plain text.
    case blocked

    static let webSchemes: Set<String> = ["http", "https", "mailto"]

    static func resolve(_ href: String, documentFolder: URL, workspaceRoot: URL) -> PreviewLinkTarget {
        var text = href.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("<"), text.hasSuffix(">"), text.count >= 2 { text = String(text.dropFirst().dropLast()) }
        guard !text.isEmpty, !text.contains("\0") else { return .blocked }
        if text.hasPrefix("#") {
            // Same rules as the heading anchors: percent codes decoded, lower case, spaces to `-`, marks dropped.
            let raw = String(text.dropFirst())
            return .anchor(PreviewAnchors.slug(raw.removingPercentEncoding ?? raw))
        }
        if text.hasPrefix("//") { return .blocked }
        // A scheme: letters, digits, + - . then a colon, before any slash.
        if let colon = text.firstIndex(of: ":"), !text[..<colon].contains("/"),
           let first = text.first, first.isLetter {
            let scheme = text[..<colon].lowercased()
            if webSchemes.contains(scheme), let url = URL(string: text) { return .web(url) }
            return .blocked
        }
        var path = text
        if let cut = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = String(path[..<cut]) }
        path = path.removingPercentEncoding ?? path
        guard !path.isEmpty, !path.contains("\0"),
              let url = PreviewImagePath.insideWorkspace(path, documentFolder: documentFolder, workspaceRoot: workspaceRoot)
        else { return .blocked }
        return .workspaceFile(url)
    }
}

// MARK: - Heading anchors

/// GitHub style heading anchors: `## My Title!` is `#my-title`. Used for `[x](#my-title)` links inside the preview.
enum PreviewAnchors {
    /// Lower case, letters (with their vowel signs), digits, `-` and `_` kept, spaces become `-`, the rest is dropped.
    static func slug(_ heading: String) -> String {
        var result = ""
        for scalar in heading.lowercased().unicodeScalars {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark:
                result.unicodeScalars.append(scalar)
            case .spaceSeparator:
                result.append("-")
            default:
                if scalar == "-" || scalar == "_" { result.unicodeScalars.append(scalar) }
            }
        }
        return result
    }

    /// The anchor of each top level heading (index in `blocks`). A repeated title gets `-1`, `-2` ... as on GitHub.
    static func index(of blocks: [PreviewBlock]) -> [String: Int] {
        var seen: [String: Int] = [:]
        var result: [String: Int] = [:]
        for (i, block) in blocks.enumerated() {
            guard case .heading(_, let text) = block else { continue }
            let base = slug(stripInlineMarks(text))
            var count = seen[base, default: 0]
            var key = count == 0 ? base : "\(base)-\(count)"
            // A generated name that another heading already has (a heading called "x-1" after two "x") is numbered on, so
            // every heading has its own anchor (GitHub gives "x-1-1" there).
            while result[key] != nil { count += 1; key = "\(base)-\(count)" }
            seen[base] = count + 1
            result[key] = i
        }
        return result
    }

    /// Visible text of a heading's inline Markdown: link targets and the marks `*`, `_`, `` ` ``, `~` are removed.
    static func stripInlineMarks(_ text: String) -> String {
        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index...].hasPrefix("]("), let close = text[index...].firstIndex(of: ")") {
                index = text.index(after: close)
                continue
            }
            let ch = text[index]
            if ch != "*" && ch != "`" && ch != "~" && ch != "[" && ch != "]" && ch != "\\" { out.append(ch) }
            index = text.index(after: index)
        }
        return out
    }
}
