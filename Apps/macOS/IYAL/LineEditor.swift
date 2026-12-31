// FR-DOC-002 / AC-DOC-009: line commands (Format > Lines): Move Line Up, Move Line Down, Duplicate Line, Delete Line.
// They act on the whole lines the selection touches. Pure text in, one edit out (`FormatEdit`); the editor applies it as
// an ordinary typed change. Line endings stay where they are: moving a line never gives the last line of the file an
// ending it did not have, and never takes one away. Nothing is rewritten outside the lines involved.
import Foundation

enum LineCommand: Equatable, Sendable {
    case moveUp, moveDown, duplicate, delete, sort, sortDescending, trimTrailingSpaces, join, reverse, removeDuplicates

    var undoTitle: String {
        switch self {
        case .moveUp: return "Move Line Up"
        case .moveDown: return "Move Line Down"
        case .duplicate: return "Duplicate Line"
        case .delete: return "Delete Line"
        case .sort: return "Sort Lines"
        case .sortDescending: return "Sort Lines Descending"
        case .trimTrailingSpaces: return "Trim Trailing Spaces"
        case .join: return "Join Lines"
        case .reverse: return "Reverse Lines"
        case .removeDuplicates: return "Remove Duplicate Lines"
        }
    }
}

enum LineEditor {
    private typealias F = MarkdownFormatter

    /// Whether a line holds text besides its list marker, task box or quote mark.
    private static func hasText(_ content: [UInt16]) -> Bool {
        if let prefix = ListEditor.parse(content) { return content[prefix.textStart...].contains { !F.isBlank($0) } }
        return content.contains { !F.isBlank($0) }
    }

    /// nil when the command cannot apply (first line up, last line down, a bad selection).
    static func edit(_ command: LineCommand, in ns: NSString, selection: NSRange, lineBreak lb: String) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let selected = F.selectedLines(ns, selection)
        let range = selected.range
        let lines = selected.lines
        func text(_ l: [F.Line]) -> String { String(decoding: l.flatMap { $0.content + $0.ending }, as: UTF16.self) }

        switch command {
        case .duplicate:
            var block = lines
            if let last = block.last, last.ending.isEmpty {
                // The last line of the file has no ending: the original gets one, the copy keeps none. Cut by UTF-16
                // units, not Characters (a CRLF is one Character; Vignesh PR 141, 2).
                block[block.count - 1] = F.Line(content: last.content, ending: Array(lb.utf16))
                let units = block.flatMap { $0.content + $0.ending }
                let body = String(decoding: units, as: UTF16.self)
                let dup = String(decoding: units.dropLast(lb.utf16.count), as: UTF16.self)
                return FormatEdit(range: range, replacement: body + dup,
                                  selection: NSRange(location: selection.location + body.utf16.count, length: selection.length))
                    .minimized(in: ns)
            }
            let once = text(block)
            return FormatEdit(range: range, replacement: once + once,
                              selection: NSRange(location: selection.location + once.utf16.count, length: selection.length))
                .minimized(in: ns)

        case .delete:
            var from = range.location
            var length = range.length
            // The last line of the file has no ending: take the break in front of it instead, so no empty line stays.
            if lines.last?.ending.isEmpty == true, from > 0 {
                var back = from - 1
                if ns.character(at: back) == F.lf, back > 0, ns.character(at: back - 1) == F.cr { back -= 1 }
                length += from - back
                from = back
            }
            return FormatEdit(range: NSRange(location: from, length: length), replacement: "",
                              selection: NSRange(location: from, length: 0)).minimized(in: ns)

        case .sort, .sortDescending:
            // Two or more whole lines, ordered as the user's language orders text (case and accents ignored at first
            // sight). Each line keeps its position's ending, so the end of the file keeps its own state.
            guard lines.count > 1 else { return nil }
            // Lines the language order calls equal ("a" and "A") keep their old order, so the result is the same every time.
            let sorted = lines.enumerated().map { (index: $0.offset, text: String(decoding: $0.element.content, as: UTF16.self)) }
                .sorted {
                    let order = $0.text.localizedStandardCompare($1.text)
                    if order == .orderedSame { return $0.index < $1.index }
                    return command == .sortDescending ? order == .orderedDescending : order == .orderedAscending
                }
                .map(\.text)
            let rebuilt = zip(sorted, lines).map { text in
                String(decoding: Array(text.0.utf16) + text.1.ending, as: UTF16.self)
            }.joined()
            guard rebuilt != String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self) else { return nil }
            return FormatEdit(range: range, replacement: rebuilt, selection: NSRange(location: range.location, length: max(0, rebuilt.utf16.count - (lines.last?.ending.count ?? 0))))
                .minimized(in: ns)

        case .trimTrailingSpaces:
            // Spaces and tabs at the end of a line go. A line of text that ends in two or more spaces is a hard line break in
            // Markdown, so it keeps exactly two (the page looks the same). Lines in fenced code or front matter are not touched.
            var guarded: Set<Int>?
            var scanned = false
            var start = range.location
            var trimmed = lines
            for index in lines.indices {
                let line = lines[index]
                defer { start += line.content.count + line.ending.count }
                var content = line.content
                var trailing = 0
                while let last = content.last, F.isBlank(last) { content.removeLast(); trailing += 1 }
                guard trailing > 0 else { continue }
                let isHardBreak = !content.isEmpty && trailing >= 2 && line.content.suffix(trailing).allSatisfy { $0 == F.space }
                    && !line.ending.isEmpty
                if isHardBreak { content += [F.space, F.space] }
                guard content != line.content else { continue }
                if !scanned { guarded = AutomaticTextGuard.blockGuardedLineStarts(ns, in: range); scanned = true }
                guard let guarded, !guarded.contains(start) else { continue }
                trimmed[index].content = content
            }
            let rebuilt = text(trimmed)
            guard rebuilt != text(lines) else { return nil }
            return FormatEdit(range: range, replacement: rebuilt,
                              selection: NSRange(location: range.location, length: max(0, rebuilt.utf16.count - (lines.last?.ending.count ?? 0))))
                .minimized(in: ns)

        case .reverse:
            // Two or more whole lines in the opposite order. Each line keeps its position's ending (as Sort does).
            guard lines.count > 1 else { return nil }
            let reversed = lines.reversed().map { String(decoding: $0.content, as: UTF16.self) }
            let rebuilt = zip(reversed, lines).map { String(decoding: Array($0.0.utf16) + $0.1.ending, as: UTF16.self) }.joined()
            guard rebuilt != text(lines) else { return nil }
            return FormatEdit(range: range, replacement: rebuilt,
                              selection: NSRange(location: range.location, length: max(0, rebuilt.utf16.count - (lines.last?.ending.count ?? 0))))
                .minimized(in: ns)

        case .removeDuplicates:
            // A line that is the same as an earlier selected line goes away; the first one stays. Blank lines are
            // never removed (they separate blocks). Same means the same text, Tamil and accents in either spelling.
            guard lines.count > 1 else { return nil }
            var seen = Set<String>()
            var kept: [F.Line] = []
            for line in lines {
                let content = String(decoding: line.content, as: UTF16.self)
                if F.isEmptyOrBlank(line.content) { kept.append(line); continue }
                if seen.insert(content.precomposedStringWithCanonicalMapping).inserted { kept.append(line) }
            }
            guard kept.count < lines.count else { return nil }
            // The last kept line takes the ending of the last selected line, so the end of the file keeps its own state.
            kept[kept.count - 1] = F.Line(content: kept[kept.count - 1].content, ending: lines.last?.ending ?? [])
            let rebuilt = text(kept)
            return FormatEdit(range: range, replacement: rebuilt,
                              selection: NSRange(location: range.location, length: max(0, rebuilt.utf16.count - (lines.last?.ending.count ?? 0))))
                .minimized(in: ns)

        case .join:
            // With one line the next line joins it. Blanks at the joints become one space.
            var joinRange = range
            var joined = lines
            if joined.count == 1 {
                let end = range.location + range.length
                guard end < ns.length else { return nil }
                let next = F.selectedLines(ns, NSRange(location: end, length: 0))
                joined += next.lines
                joinRange = NSRange(location: range.location, length: range.length + next.range.length)
            }
            var content = joined[0].content
            for line in joined.dropFirst() {
                let keepsMarker = !hasText(content)
                while let last = content.last, F.isBlank(last) { content.removeLast() }
                // A list marker, task box or quote mark in front of the joined line goes away: `- a` and `- b` give `- a b`.
                var rest = line.content[...]
                // When the line before has no text yet (an empty item `- `, or a blank line), the marker is kept.
                if !keepsMarker, let prefix = ListEditor.parse(line.content) { rest = line.content[prefix.textStart...] }
                while let first = rest.first, F.isBlank(first) { rest = rest.dropFirst() }
                if !content.isEmpty && !rest.isEmpty { content.append(F.space) }
                content += rest
            }
            let ending = joined.last?.ending ?? []
            let replacement = String(decoding: content + ending, as: UTF16.self)
            // The caret goes to the first joint (where the lines met).
            var joint = joined[0].content
            while let last = joint.last, F.isBlank(last) { joint.removeLast() }
            return FormatEdit(range: joinRange, replacement: replacement,
                              selection: NSRange(location: joinRange.location + joint.count, length: 0)).minimized(in: ns)

        case .moveUp:
            guard range.location > 0 else { return nil }
            let prev = F.selectedLines(ns, NSRange(location: range.location - 1, length: 0))
            return swap(first: prev, second: (range, lines), ns: ns, selection: selection, movedUp: true)

        case .moveDown:
            let end = range.location + range.length
            guard end < ns.length else { return nil }
            let next = F.selectedLines(ns, NSRange(location: end, length: 0))
            return swap(first: (range, lines), second: next, ns: ns, selection: selection, movedUp: false)
        }
    }

    /// Puts `second` in front of `first`. The break after each line stays at its place, so the end of the file keeps
    /// its own state. `movedUp` says which of the two the selection belongs to.
    private static func swap(first: (range: NSRange, lines: [F.Line]), second: (range: NSRange, lines: [F.Line]),
                             ns: NSString, selection: NSRange, movedUp: Bool) -> FormatEdit? {
        let combined = first.lines + second.lines
        let order = second.lines + first.lines
        var rebuilt: [F.Line] = []
        for (index, line) in order.enumerated() { rebuilt.append(F.Line(content: line.content, ending: combined[index].ending)) }
        let replacement = String(decoding: rebuilt.flatMap { $0.content + $0.ending }, as: UTF16.self)
        let range = NSRange(location: first.range.location, length: first.range.length + second.range.length)
        // The moved lines now start where the other block started.
        // Where the moved lines start now, against where they started.
        let shift = movedUp ? -first.range.length
            : rebuilt.prefix(second.lines.count).reduce(0) { $0 + $1.content.count + $1.ending.count }
        let newSelection = NSRange(location: max(0, selection.location + shift), length: selection.length)
        return FormatEdit(range: range, replacement: replacement, selection: newSelection).minimized(in: ns)
    }
}
