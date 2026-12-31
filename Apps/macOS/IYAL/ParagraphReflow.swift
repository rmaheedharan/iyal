// R6-04 (FR-DOC-002, AC-DOC-009): Edit > Hard Wrap Paragraphs (at 80 columns) and Edit > Join Paragraph Lines. They work on the plain
// paragraphs in the selection, or on the caret's paragraph when nothing is selected. Pure text in, one edit out (`FormatEdit`).
//
// A plain paragraph is a run of non-blank lines that are not Markdown structure. Left alone, never changed:
//   - front matter and fenced code, headings, block quotes, list items, tables (any line with a pipe), indented code (4+ spaces or a tab), HTML lines,
//     thematic breaks, link reference definitions, `$$` maths lines;
//   - a paragraph with a hard line break (two or more trailing spaces, or a trailing backslash), because wrapping it would change
//     where the break is.
// Wrapping splits at blanks only, and a word such as `-`, `1.` or `>` never starts a new line (it would become a list or a quote), so a word, a link address or a Tamil letter with its marks is never cut. Width counts
// characters as the user sees them (a letter with its marks is one). A word longer than the width gets a line of its own.
// Join puts the lines of the paragraph on one line with single blanks. The line ending style of the paragraph is kept.
import Foundation

enum ParagraphReflow {
    private typealias F = MarkdownFormatter
    static let defaultWidth = 80

    static func wrapEdit(in ns: NSString, selection: NSRange, width: Int = defaultWidth) -> FormatEdit? {
        edit(in: ns, selection: selection) { words in wrap(words, width: max(width, 20)) }
    }

    static func joinEdit(in ns: NSString, selection: NSRange) -> FormatEdit? {
        edit(in: ns, selection: selection) { words in [words.joined(separator: " ")] }
    }

    private static func edit(in ns: NSString, selection: NSRange, _ layout: ([String]) -> [String]) -> FormatEdit? {
        guard selection.location >= 0, NSMaxRange(selection) <= ns.length, ns.length > 0 else { return nil }
        let picked = F.selectedLines(ns, selection)
        guard !picked.lines.isEmpty else { return nil }
        var range = picked.range
        var lines = picked.lines
        if selection.length == 0 {
            // The caret's paragraph: the neighbouring non-blank lines.
            guard !F.isEmptyOrBlank(lines[0].content) else { return nil }
            while range.location > 0 {
                var at = range.location - 1
                if ns.character(at: at) == F.lf, at > 0, ns.character(at: at - 1) == F.cr { at -= 1 }
                let up = F.selectedLines(ns, NSRange(location: at, length: 0))
                guard up.lines.count == 1, !F.isEmptyOrBlank(up.lines[0].content) else { break }
                range = NSRange(location: up.range.location, length: range.length + up.range.length)
                lines = up.lines + lines
            }
            var end = NSMaxRange(range)
            while end < ns.length {
                let down = F.selectedLines(ns, NSRange(location: end, length: 0))
                guard down.lines.count == 1, !F.isEmptyOrBlank(down.lines[0].content) else { break }
                lines += down.lines
                range = NSRange(location: range.location, length: range.length + down.range.length)
                end = NSMaxRange(range)
            }
        }
        guard let guarded = AutomaticTextGuard.blockGuardedLineStarts(ns, in: range) else { return nil }
        // Group the lines into paragraphs and rewrite the plain ones.
        var out = ""
        var changed = false
        let maths = mathLineStarts(ns, upTo: NSMaxRange(range))
        var position = range.location
        var group: [F.Line] = []
        var groupStart = position
        func flush() {
            guard !group.isEmpty else { return }
            let original = group.map { String(decoding: $0.content + $0.ending, as: UTF16.self) }.joined()
            if let rewritten = rewrite(group, layout) { out += rewritten; if rewritten != original { changed = true } } else { out += original }
            group = []
        }
        for line in lines {
            let lineIsPlain = !F.isEmptyOrBlank(line.content) && !guarded.contains(position) && !maths.contains(position) && isPlain(line.content)
            if lineIsPlain {
                if group.isEmpty { groupStart = position }
                group.append(line)
            } else {
                flush()
                out += String(decoding: line.content + line.ending, as: UTF16.self)
            }
            position += line.content.count + line.ending.count
        }
        flush()
        _ = groupStart
        guard changed else { return nil }
        return FormatEdit(range: range, replacement: out, selection: NSRange(location: range.location, length: out.utf16.count))
            .minimized(in: ns)
    }

    /// nil leaves the group as it is (a hard break inside).
    private static func rewrite(_ group: [F.Line], _ layout: ([String]) -> [String]) -> String? {
        var words: [String] = []
        for (index, line) in group.enumerated() {
            let text = String(decoding: line.content, as: UTF16.self)
            let isLast = index == group.count - 1
            if !isLast, text.hasSuffix("  ") || text.hasSuffix("\\") || text.hasSuffix("\t") { return nil }
        }
        words = tokens(group.map { String(decoding: $0.content, as: UTF16.self) }.joined(separator: " "))
        guard !words.isEmpty else { return nil }
        let indent = String(decoding: group[0].content.prefix { $0 == F.space }.prefix(3), as: UTF16.self)
        // Use the paragraph's own break; the last line keeps its (maybe missing) ending.
        let breakUnits = group.first { !$0.ending.isEmpty }?.ending ?? []
        let lineBreak = String(decoding: breakUnits, as: UTF16.self)
        let rows = layout(words)
        var result = rows.map { indent + $0 }.joined(separator: lineBreak.isEmpty ? "\n" : lineBreak)
        result += String(decoding: group.last!.ending, as: UTF16.self)
        return result
    }

    /// Words split at blanks. A code span (`` `a  b` ``) is one unbreakable word with its blanks as typed.
    static func tokens(_ text: String) -> [String] {
        let c = Array(text)
        var result: [String] = []
        var current = ""
        var i = 0
        while i < c.count {
            if c[i] == "`" {
                var n = 0
                while i + n < c.count, c[i + n] == "`" { n += 1 }
                var k = i + n
                var close: Int?
                while k < c.count {
                    if c[k] == "`" {
                        var m = 0
                        while k + m < c.count, c[k + m] == "`" { m += 1 }
                        if m == n { close = k + m; break }
                        k += m
                    } else { k += 1 }
                }
                if let close { current += String(c[i..<close]); i = close } else { current += String(c[i..<(i + n)]); i += n }
            } else if c[i] == " " || c[i] == "\t" {
                if !current.isEmpty { result.append(current); current = "" }
                i += 1
            } else { current.append(c[i]); i += 1 }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// The start positions of the lines from the top of the text to `end` that lie inside a `$$` maths block (the `$$` lines included).
    private static func mathLineStarts(_ ns: NSString, upTo end: Int) -> Set<Int> {
        var inside = Set<Int>()
        var open = false
        var position = 0
        let all = F.selectedLines(ns, NSRange(location: 0, length: min(ns.length, end)))
        for line in all.lines {
            let trimmed = String(decoding: line.content, as: UTF16.self).trimmingCharacters(in: .whitespaces)
            let toggles = trimmed == "$$" || (trimmed.hasPrefix("$$") && !trimmed.dropFirst(2).contains("$$"))
            if open || toggles { inside.insert(position) }
            if toggles { open.toggle() }
            position += line.content.count + line.ending.count
        }
        return inside
    }

    static func wrap(_ words: [String], width: Int) -> [String] {
        var rows: [String] = []
        var current = ""
        var length = 0
        for word in words {
            let size = word.count
            if current.isEmpty { current = word; length = size }
            else if length + 1 + size <= width || !isPlain(Array(word.utf16)) {
                // A word that would turn the new line into a list, quote, heading or rule (`-`, `1.`, `>`, `---`) stays on the line before.
                current += " " + word; length += 1 + size
            }
            else { rows.append(current); current = word; length = size }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    /// True for a line that can be part of a plain paragraph.
    private static func isPlain(_ line: [UInt16]) -> Bool {
        var i = 0
        while i < line.count, line[i] == F.space { i += 1 }
        if i >= 4 || (i < line.count && line[i] == F.tab) { return false }
        let t = String(decoding: line[i...], as: UTF16.self)
        guard let first = t.first else { return false }
        // A pipe makes it a table row, with or without the outer pipes.
        if t.contains("|") { return false }
        if "#>|<".contains(first) { return false }
        if t.hasPrefix("$$") || t.hasPrefix("```") || t.hasPrefix("~~~") { return false }
        if t.range(of: #"^([-*+]|\d{1,9}[.)])(\s|$)"#, options: .regularExpression) != nil { return false }
        if t.range(of: #"^([-*_])(\s*\1){2,}\s*$"#, options: .regularExpression) != nil { return false }
        if t.range(of: #"^\[[^\]]+\]:\s"#, options: .regularExpression) != nil { return false }
        if t.range(of: #"^(=+|-+)\s*$"#, options: .regularExpression) != nil { return false }
        return true
    }
}
