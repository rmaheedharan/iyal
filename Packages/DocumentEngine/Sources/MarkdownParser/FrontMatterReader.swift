// R6-11 (FR-DOC-004, FR-DOC-003, AC-DOC-007): reads the simple lines of a leading `---` front matter block into a read only model
// (title, date, tags). Anything it does not understand is kept as raw text and is never rewritten: this type has no way to write.
//
// Rules (checked by `FrontMatterReaderTests`):
//   - The block starts on the very first line with `---` (a leading byte order mark is allowed) and ends at the next `---` or `...`
//     line. A block that is not closed is not front matter (`read` gives nil). LF, CRLF and a lone CR all work.
//   - A top level line `key: value` is an entry. The value is text (one pair of quotes removed), or a list when it is `[a, b]`.
//     A key that is `tags` with a plain `a, b` value is split on commas.
//   - A key with no value and indented lines under it is a block list when every indented line is `- item`, and otherwise a nested
//     map, which is returned as raw text (`Value.raw`) exactly as written.
//   - Comment lines, blank lines and lines that are not `key: value` are not entries; they stay in `raw`.
//   - Keys are compared ignoring case when `title`, `date` and `tags` are looked up. The first of two equal keys wins.
//   - Tamil and other scripts are kept as they are.

import Foundation

public struct FrontMatter: Sendable, Equatable {
    public enum Value: Sendable, Equatable {
        case text(String)
        case list([String])
        /// A nested map or anything else that was not understood: the lines exactly as written.
        case raw(String)
    }

    public struct Entry: Sendable, Equatable {
        public let key: String
        /// 1-based line of the key in the document.
        public let line: Int
        public let value: Value
    }

    /// The text between the two delimiter lines, exactly as written (line breaks as in the document).
    public let raw: String
    /// 1-based line of the closing delimiter: the document body starts on the next line.
    public let endLine: Int
    public let entries: [Entry]

    private func first(_ key: String) -> Value? { entries.first { $0.key.lowercased() == key }?.value }

    public var title: String? { if case .text(let t)? = first("title"), !t.isEmpty { return t } else { return nil } }
    /// The date as written; it is not parsed.
    public var date: String? { if case .text(let t)? = first("date"), !t.isEmpty { return t } else { return nil } }
    public var tags: [String] {
        switch first("tags") {
        case .list(let items)?: return items
        case .text(let t)?: return t.isEmpty ? [] : [t]
        default: return []
        }
    }
}

public enum FrontMatterReader {
    public static func read(_ text: String) -> FrontMatter? {
        var lines = splitLines(text)
        guard let first = lines.first else { return nil }
        if first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }
        guard lines[0].trimmingCharacters(in: .whitespaces) == "---" else { return nil }
        guard let close = lines.indices.dropFirst().first(where: { ["---", "..."].contains(lines[$0].trimmingCharacters(in: .whitespaces)) })
        else { return nil }
        let body = Array(lines[1..<close])
        let lineBreak = text.contains("\r\n") ? "\r\n" : (text.contains("\n") ? "\n" : "\r")
        return FrontMatter(raw: body.joined(separator: lineBreak), endLine: close + 1, entries: entries(of: body))
    }

    // MARK: entries

    private static func entries(of body: [String]) -> [FrontMatter.Entry] {
        var result: [FrontMatter.Entry] = []
        var seen = Set<String>()
        var i = 0
        while i < body.count {
            let line = body[i]
            defer { i += 1 }
            guard let (key, rest) = keyValue(line) else { continue }
            // The indented lines under the key.
            var j = i + 1
            while j < body.count, isIndented(body[j]) || body[j].trimmingCharacters(in: .whitespaces).isEmpty && j + 1 < body.count && isIndented(body[j + 1]) { j += 1 }
            let children = Array(body[(i + 1)..<j])
            let value: FrontMatter.Value
            if rest.isEmpty, !children.isEmpty {
                value = blockList(children) ?? .raw(children.joined(separator: "\n"))
            } else if !children.isEmpty {
                value = .raw(([line] + children).joined(separator: "\n"))  // a value with indented lines is not simple
            } else {
                value = scalarOrList(key: key, rest)
            }
            if !children.isEmpty { i = j - 1 }
            if seen.insert(key.lowercased()).inserted { result.append(.init(key: key, line: i - children.count + 2, value: value)) }
        }
        return result
    }

    /// `key: value` at the top level (no indent). The key has no spaces and is not a comment.
    private static func keyValue(_ line: String) -> (key: String, rest: String)? {
        guard let first = line.first, first != " ", first != "\t", first != "#", first != "-" else { return nil }
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let key = String(line[..<colon])
        guard !key.isEmpty, !key.contains(where: { $0 == " " || $0 == "\t" || $0 == "[" || $0 == "{" || $0 == "\"" || $0 == "'" }) else { return nil }
        let after = line[line.index(after: colon)...]
        // `key:value` without a space is not a key in YAML (it is a plain scalar), except at the end of the line.
        guard after.isEmpty || after.first == " " || after.first == "\t" else { return nil }
        return (key, after.trimmingCharacters(in: .whitespaces))
    }

    private static func isIndented(_ line: String) -> Bool { line.first == " " || line.first == "\t" }

    private static func blockList(_ children: [String]) -> FrontMatter.Value? {
        var items: [String] = []
        for child in children {
            let t = child.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { continue }
            guard t.hasPrefix("- ") || t == "-" else { return nil }
            items.append(unquote(String(t.dropFirst()).trimmingCharacters(in: .whitespaces)))
        }
        return .list(items.filter { !$0.isEmpty })
    }

    private static func scalarOrList(key: String, _ rest: String) -> FrontMatter.Value {
        if rest.hasPrefix("[") {
            guard rest.hasSuffix("]") else { return .raw(rest) }
            let inner = rest.dropFirst().dropLast()
            return .list(inner.split(separator: ",", omittingEmptySubsequences: true)
                .map { unquote($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty })
        }
        if rest.hasPrefix("{") || rest.hasPrefix("|") || rest.hasPrefix(">") || rest.hasPrefix("&") || rest.hasPrefix("*") || rest.hasPrefix("!") {
            return .raw(rest)  // a map, a block scalar, an anchor or a tag: not simple
        }
        if key.lowercased() == "tags", !rest.hasPrefix("\""), !rest.hasPrefix("'"), rest.contains(",") {
            return .list(rest.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        }
        return .text(unquote(stripComment(rest)))
    }

    /// ` # comment` after an unquoted value.
    private static func stripComment(_ value: String) -> String {
        if value.hasPrefix("\"") || value.hasPrefix("'") { return value }
        if let range = value.range(of: " #") { return String(value[..<range.lowerBound]).trimmingCharacters(in: .whitespaces) }
        return value
    }

    private static func unquote(_ value: String) -> String {
        guard value.count >= 2, let f = value.first, let l = value.last, f == l, f == "\"" || f == "'" else { return value }
        return String(value.dropFirst().dropLast())
    }

    private static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var current = String.UnicodeScalarView()
        var previousWasCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                if !previousWasCR { lines.append(String(current)); current = .init() }
                previousWasCR = false
            } else if scalar == "\r" {
                lines.append(String(current)); current = .init()
                previousWasCR = true
            } else {
                current.append(scalar)
                previousWasCR = false
            }
        }
        lines.append(String(current))
        return lines
    }
}
