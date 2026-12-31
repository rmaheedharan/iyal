// PREVIEW-12 (FR-DOC-005, AC-DOC-003, AC-PORT-001): a click on a task box in the preview ticks or unticks it.
// The only thing that changes in the file is the one character inside the brackets (" " or "x"). Plain values only,
// so it is tested on Linux. The caller applies the edit as a normal typed edit, so Undo works.
import Foundation

enum TaskToggle {
    /// One replaced character: `range` is in UTF-16 units of the document, `replacement` is " " or "x".
    struct Edit: Equatable, Sendable {
        let range: NSRange
        let replacement: String
    }

    /// The task items that a click can change: in the text of the document itself, not in front matter, code fences,
    /// block quotes or alerts. `text` is what follows the box on its line.
    struct Item: Equatable, Sendable {
        let boxOffset: Int  // UTF-16 offset of the character inside the brackets
        let isChecked: Bool
        let text: String
    }

    static func items(in source: String) -> [Item] {
        let units = Array(source.utf16)
        var result: [Item] = []
        var lineStart = 0
        var fence: (char: UInt16, length: Int)?
        var first = true
        var inFrontMatter = false
        while lineStart <= units.count {
            var end = lineStart
            while end < units.count, units[end] != 10, units[end] != 13 { end += 1 }
            let line = Array(units[lineStart..<end])
            let text = String(decoding: line, as: UTF16.self)
            defer {
                // CRLF is one line break, a lone CR too.
                if end < units.count, units[end] == 13, end + 1 < units.count, units[end + 1] == 10 { lineStart = end + 2 } else { lineStart = end + 1 }
                first = false
            }
            if first, text.trimmingCharacters(in: .whitespaces) == "---" { inFrontMatter = true; continue }
            if inFrontMatter {
                let t = text.trimmingCharacters(in: .whitespaces)
                if t == "---" || t == "..." { inFrontMatter = false }
                continue
            }
            let indent = line.prefix { $0 == 32 }.count
            if indent <= 3, let marker = fenceMarker(line, from: indent) {
                if let open = fence {
                    if marker.char == open.char, marker.length >= open.length, marker.rest.allSatisfy({ $0 == 32 || $0 == 9 }) { fence = nil }
                } else {
                    fence = (marker.char, marker.length)
                }
                continue
            }
            if fence != nil { continue }
            if indent <= 3, indent < line.count, line[indent] == 62 { continue }  // ">" a quote line (and its lazy lines are not boxes)
            if let item = taskItem(line, lineStart: lineStart) { result.append(item) }
            if end >= units.count { break }
        }
        return result
    }

    /// The edit that flips the `index`-th task, or nil when there is none, or its text is not the one the preview
    /// showed (`expectedText`): then the document changed after the preview was drawn and nothing is touched.
    static func toggle(_ source: String, index: Int, expectedText: String) -> Edit? {
        let all = items(in: source)
        guard all.indices.contains(index) else { return nil }
        let item = all[index]
        // The preview shows a footnote mark `[^id]` as raised digits, so both texts are compared without the marks.
        guard withoutFootnoteMarks(expectedText).hasPrefix(withoutFootnoteMarks(item.text)) else { return nil }
        return Edit(range: NSRange(location: item.boxOffset, length: 1), replacement: item.isChecked ? " " : "x")
    }

    private static let raisedDigits: Set<Character> = ["\u{2070}", "\u{00B9}", "\u{00B2}", "\u{00B3}", "\u{2074}", "\u{2075}",
                                                         "\u{2076}", "\u{2077}", "\u{2078}", "\u{2079}"]

    /// The text without `[^id]` marks (as written) and without raised digits (as the preview shows them).
    static func withoutFootnoteMarks(_ text: String) -> String {
        var out = ""
        var rest = Substring(text)
        while let start = rest.range(of: "[^") {
            let after = rest[start.upperBound...]
            if let close = after.firstIndex(of: "]"), !after[..<close].contains(where: { $0.isWhitespace }) {
                out += rest[..<start.lowerBound]
                rest = after[after.index(after: close)...]
            } else {
                out += rest[..<start.upperBound]
                rest = after
            }
        }
        out += rest
        return String(out.filter { !raisedDigits.contains($0) })
    }

    static func applying(_ edit: Edit, to source: String) -> String {
        (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    // MARK: lines

    private static func fenceMarker(_ line: [UInt16], from start: Int) -> (char: UInt16, length: Int, rest: ArraySlice<UInt16>)? {
        guard start < line.count, line[start] == 96 || line[start] == 126 else { return nil }
        let char = line[start]
        var n = start
        while n < line.count, line[n] == char { n += 1 }
        guard n - start >= 3 else { return nil }
        // A backtick fence's info text has no backtick.
        if char == 96, line[n...].contains(96) { return nil }
        return (char, n - start, line[n...])
    }

    /// `- [ ] text`, `* [x] text`, `+ [X] text`, `1. [ ] text`, `2) [ ] text`.
    private static func taskItem(_ line: [UInt16], lineStart: Int) -> Item? {
        var i = 0
        while i < line.count, line[i] == 32 { i += 1 }
        guard i < line.count else { return nil }
        if line[i] == 45 || line[i] == 42 || line[i] == 43 {
            i += 1
        } else if line[i] >= 48, line[i] <= 57 {
            var digits = 0
            while i < line.count, line[i] >= 48, line[i] <= 57 { i += 1; digits += 1 }
            guard digits <= 9, i < line.count, line[i] == 46 || line[i] == 41 else { return nil }
            i += 1
        } else {
            return nil
        }
        guard i < line.count, line[i] == 32 || line[i] == 9 else { return nil }
        while i < line.count, line[i] == 32 || line[i] == 9 { i += 1 }
        guard i + 2 < line.count, line[i] == 91, line[i + 2] == 93 else { return nil }
        let mark = line[i + 1]
        guard mark == 32 || mark == 120 || mark == 88 else { return nil }
        let after = i + 3
        guard after == line.count || line[after] == 32 || line[after] == 9 else { return nil }
        let rest = String(decoding: line[after...], as: UTF16.self).trimmingCharacters(in: .whitespaces)
        return Item(boxOffset: lineStart + i + 1, isChecked: mark != 32, text: rest)
    }
}
