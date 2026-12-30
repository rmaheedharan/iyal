// FR-DOC-002 / AC-DOC-002, AC-DOC-009: the Format menu. Each command turns the selection or the caret's lines into one
// small text edit (bold, italic, strikethrough, code, link, headings, lists, quote).
//
// Pure text in, one edit out. It never writes anything itself: the editor applies the edit as an ordinary typed change,
// so undo, the Edited mark, autosave and the engine see it like any other typing. Every command is a toggle: doing it
// twice gives back the first text. Line endings stay as they are (LF, CRLF and CR lines are rebuilt with their own
// ending). The edit covers only the bytes that change, so nothing else in the document moves.
//
// Not done on purpose: wrapping a selection that spans several lines in bold or italic (it would break the paragraph;
// the command does nothing, the editor beeps), word selection at a bare caret (the caret gets an empty pair), and a
// check for fenced code (the commands do what the user asks, also inside code).
import Foundation

/// One change to the text: replace `range` (UTF-16, as `NSRange`) with `replacement`, then select `selection`
/// (a range in the new text).
struct FormatEdit: Equatable, Sendable {
    let range: NSRange
    let replacement: String
    let selection: NSRange
}

enum MarkdownFormat: Equatable, Sendable {
    case bold, italic, strikethrough, code, link
    /// 1 to 6.
    case heading(Int)
    /// Removes a heading mark.
    case bodyText
    case bulletList, numberedList, quote
}

enum MarkdownFormatter {
    /// The edit for `format` on `selection` in `text`, or nil when the command does not apply (a selection that spans
    /// several lines for an inline format, or a range outside the text).
    static func edit(_ format: MarkdownFormat, in text: String, selection: NSRange) -> FormatEdit? {
        let ns = text as NSString
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        switch format {
        case .bold: return wrap(ns, selection, marker: 0x2A, width: 2)
        case .italic: return wrap(ns, selection, marker: 0x2A, width: 1)
        case .strikethrough: return wrap(ns, selection, marker: 0x7E, width: 2)
        case .code: return wrap(ns, selection, marker: 0x60, width: 1)
        case .link: return link(ns, selection)
        case .heading(let level): return level >= 1 && level <= 6 ? lines(ns, selection, .heading(level)) : nil
        case .bodyText: return lines(ns, selection, .heading(0))
        case .bulletList: return lines(ns, selection, .bullet)
        case .numberedList: return lines(ns, selection, .numbered)
        case .quote: return lines(ns, selection, .quote)
        }
    }

    // MARK: Inline formats

    static let lf: UInt16 = 0x0A, cr: UInt16 = 0x0D, space: UInt16 = 0x20, tab: UInt16 = 0x09

    static func isBlank(_ u: UInt16) -> Bool { u == space || u == tab }
    static func isBreak(_ u: UInt16) -> Bool { u == lf || u == cr }

    /// Bold, italic, strike and code. `marker` is the mark character, `width` how many of them make the pair.
    /// The mark runs next to the selection decide: with at least `width` marks on both sides the format is on and is
    /// taken off; otherwise it is put on. For `*` the run length also tells bold from italic (`***x***` is both).
    private static func wrap(_ ns: NSString, _ selection: NSRange, marker: UInt16, width: Int) -> FormatEdit? {
        var start = selection.location
        var end = selection.location + selection.length
        // One line only: a pair across a paragraph break is not Markdown.
        for i in start..<end where isBreak(ns.character(at: i)) { return nil }
        // The core: the selection without blanks and mark characters at its ends (they count as the outside runs).
        while start < end, isBlank(ns.character(at: start)) || ns.character(at: start) == marker { start += 1 }
        while end > start, isBlank(ns.character(at: end - 1)) || ns.character(at: end - 1) == marker { end -= 1 }
        if start == end {
            return emptyPair(ns, selection, marker: marker, width: width)
        }
        // Mark runs touching the core. A selection that included marks has them counted here, because the trimmed core
        // sits inside them. Blanks between the marks and the core are not skipped: `** x **` is not a bold pair.
        var left = 0
        while start - left - 1 >= 0, ns.character(at: start - left - 1) == marker { left += 1 }
        var right = 0
        while end + right < ns.length, ns.character(at: end + right) == marker { right += 1 }
        let run = min(left, right)

        // Code spans: marks are backticks of any run length; on removes the whole run when both sides match.
        if marker == 0x60 {
            return codeSpan(ns, core: NSRange(location: start, length: end - start), left: left, right: right)
        }
        let isOn: Bool
        if marker == 0x2A && width == 1 { isOn = run % 2 == 1 } else { isOn = run >= width }
        let core = ns.substring(with: NSRange(location: start, length: end - start))
        if isOn {
            // Remove `width` marks on each side.
            let range = NSRange(location: start - width, length: (end - start) + 2 * width)
            return FormatEdit(range: range, replacement: core, selection: NSRange(location: start - width, length: end - start))
                .minimized(in: ns)
        }
        let pair = String(repeating: String(UnicodeScalar(marker)!), count: width)
        let range = NSRange(location: start, length: end - start)
        return FormatEdit(range: range, replacement: pair + core + pair,
                          selection: NSRange(location: start + width, length: end - start)).minimized(in: ns)
    }

    /// The caret (or a selection of blanks only) has no text to wrap: put an empty pair and the caret inside it, or
    /// take away an empty pair the caret already stands in.
    private static func emptyPair(_ ns: NSString, _ selection: NSRange, marker: UInt16, width: Int) -> FormatEdit? {
        let at = selection.location + selection.length
        let from = selection.location
        var before = 0
        while from - before - 1 >= 0, ns.character(at: from - before - 1) == marker { before += 1 }
        var after = 0
        while at + after < ns.length, ns.character(at: at + after) == marker { after += 1 }
        let pair = String(repeating: String(UnicodeScalar(marker)!), count: width)
        // `**|**`: the same number of marks on both sides, exactly one pair wide (an odd or longer run is left alone).
        if selection.length == 0, before == width, after == width {
            return FormatEdit(range: NSRange(location: from - width, length: 2 * width), replacement: "",
                              selection: NSRange(location: from - width, length: 0))
        }
        // Blanks or marks that were selected stay: the pair goes in after them (Vignesh PR 137, 2).
        return FormatEdit(range: NSRange(location: at, length: 0), replacement: pair + pair,
                          selection: NSRange(location: at + width, length: 0))
    }

    private static func codeSpan(_ ns: NSString, core: NSRange, left: Int, right: Int) -> FormatEdit? {
        let text = ns.substring(with: core)
        if left > 0, left == right {
            // `` `x` `` or ``` ``x`` ```: take the whole run away.
            return FormatEdit(range: NSRange(location: core.location - left, length: core.length + 2 * left),
                              replacement: text,
                              selection: NSRange(location: core.location - left, length: core.length)).minimized(in: ns)
        }
        // The text itself may hold backticks: the fence is one longer than the longest run inside.
        var longest = 0, current = 0
        for u in text.utf16 { if u == 0x60 { current += 1; longest = max(longest, current) } else { current = 0 } }
        let fence = String(repeating: "`", count: longest + 1)
        let pad = longest > 0 && (text.hasPrefix("`") || text.hasSuffix("`")) ? " " : ""
        let replacement = fence + pad + text + pad + fence
        return FormatEdit(range: core, replacement: replacement,
                          selection: NSRange(location: core.location + fence.utf16.count + pad.utf16.count,
                                             length: core.length)).minimized(in: ns)
    }

    // MARK: Link

    /// `[text]()` with the caret in the parentheses. A selected web address becomes `[](address)` with the caret in
    /// the brackets. No address is fetched and nothing is sent anywhere.
    private static func link(_ ns: NSString, _ selection: NSRange) -> FormatEdit? {
        var start = selection.location
        var end = selection.location + selection.length
        for i in start..<end where isBreak(ns.character(at: i)) { return nil }
        while start < end, isBlank(ns.character(at: start)) { start += 1 }
        while end > start, isBlank(ns.character(at: end - 1)) { end -= 1 }
        let range = NSRange(location: start, length: end - start)
        if range.length == 0 {
            let at = NSRange(location: selection.location, length: 0)
            return FormatEdit(range: at, replacement: "[]()", selection: NSRange(location: selection.location + 1, length: 0))
        }
        let text = ns.substring(with: range)
        let lower = text.lowercased()
        if (lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("mailto:"))
            && !text.contains(where: { $0 == " " || $0 == "\t" || $0 == "(" || $0 == ")" }) {
            return FormatEdit(range: range, replacement: "[](\(text))", selection: NSRange(location: start + 1, length: 0))
        }
        return FormatEdit(range: range, replacement: "[\(text)]()",
                          selection: NSRange(location: start + text.utf16.count + 3, length: 0))
    }

    // MARK: Line formats

    private enum LineKind: Equatable { case heading(Int), bullet, numbered, quote }

    /// One line of the document: its text without the break, and the break itself ("" for the last line).
    struct Line { var content: [UInt16]; let ending: [UInt16] }

    /// The whole lines a selection touches (a selection that ends right after a line break does not include the next
    /// line), as the range they cover and the lines in it.
    static func selectedLines(_ ns: NSString, _ selection: NSRange) -> (range: NSRange, lines: [Line]) {
        // The lines the selection touches. A selection that ends right after a line break does not include the next line.
        var first = selection.location
        while first > 0, !isBreak(ns.character(at: first - 1)) { first -= 1 }
        var stop = selection.location + selection.length
        if selection.length > 0, isBreak(ns.character(at: stop - 1)) { stop -= 1 }   // the break that ends the last line
        // A CRLF pair whose LF is the last selected unit still belongs to that line.
        var last = stop
        while last < ns.length, !isBreak(ns.character(at: last)) { last += 1 }
        var lineEnd = last
        if lineEnd < ns.length {
            lineEnd += (ns.character(at: lineEnd) == cr && lineEnd + 1 < ns.length && ns.character(at: lineEnd + 1) == lf) ? 2 : 1
        }
        let whole = NSRange(location: first, length: lineEnd - first)
        var units = [UInt16](repeating: 0, count: whole.length)
        if whole.length > 0 { ns.getCharacters(&units, range: whole) }

        var parsed: [Line] = []
        var i = 0
        var begin = 0
        while i < units.count {
            if isBreak(units[i]) {
                let width = (units[i] == cr && i + 1 < units.count && units[i + 1] == lf) ? 2 : 1
                parsed.append(Line(content: Array(units[begin..<i]), ending: Array(units[i..<(i + width)])))
                i += width
                begin = i
            } else {
                i += 1
            }
        }
        if begin < units.count || parsed.isEmpty { parsed.append(Line(content: Array(units[begin...]), ending: [])) }
        return (whole, parsed)
    }

    private static func lines(_ ns: NSString, _ selection: NSRange, _ kind: LineKind) -> FormatEdit? {
        let selected = selectedLines(ns, selection)
        let first = selected.range.location
        let whole = selected.range
        var parsed = selected.lines

        var touched = parsed.indices.filter { !isEmptyOrBlank(parsed[$0].content) }
        // A caret on one empty line: a heading, a list item or a quote starts there.
        if touched.isEmpty, parsed.count == 1 { touched = [0] }
        // A quote keeps blank lines inside the block; the other formats leave blank lines alone.
        let targets = kind == .quote && parsed.count > 1 ? Array(parsed.indices) : touched
        if touched.isEmpty { return nil }

        switch kind {
        case .heading(let level):
            let already = !touched.isEmpty && touched.allSatisfy { headingLevel(parsed[$0].content) == level }
            for index in touched {
                var content = stripHeading(parsed[index].content)
                // A line indented 4 columns or more is a code block in Markdown. A heading mark would change what it
                // is and drop the indent, so such a line is left as it is.
                if level > 0, indentColumns(content) >= 4 { continue }
                if level > 0 && !already {
                    content = Array("\(String(repeating: "#", count: level)) ".utf16) + splitIndent(content).body
                }
                parsed[index].content = content
            }
        case .bullet:
            let already = touched.allSatisfy { listMarker(parsed[$0].content).bullet }
            for index in touched {
                let (indent, body) = splitIndent(stripListMarker(parsed[index].content))
                parsed[index].content = already ? indent + body : indent + Array("- ".utf16) + body
            }
        case .numbered:
            let already = touched.allSatisfy { listMarker(parsed[$0].content).number }
            var number = 0
            for index in touched {
                let (indent, body) = splitIndent(stripListMarker(parsed[index].content))
                number += 1
                parsed[index].content = already ? indent + body : indent + Array("\(number). ".utf16) + body
            }
        case .quote:
            let nonBlank = targets.filter { !isEmptyOrBlank(parsed[$0].content) }
            let already = !nonBlank.isEmpty && nonBlank.allSatisfy { isQuoted(parsed[$0].content) }
            for index in targets {
                let content = parsed[index].content
                if already {
                    if isQuoted(content) { parsed[index].content = unquote(content) }
                } else if isEmptyOrBlank(content) && parsed.count > 1 {
                    parsed[index].content = Array(">".utf16)
                } else {
                    parsed[index].content = Array("> ".utf16) + content
                }
            }
        }
        let replacement = parsed.map { String(decoding: $0.content + $0.ending, as: UTF16.self) }.joined()
        // The last break belongs to the line below the selection when the selection ended on it: keep it out of the
        // selection that comes back.
        let selectedLength = replacement.utf16.count - (parsed.last?.ending.count ?? 0)
        let newSelection: NSRange
        if parsed.count == 1 {
            newSelection = NSRange(location: first + selectedLength, length: 0)   // caret at the end of the line
        } else {
            newSelection = NSRange(location: first, length: max(selectedLength, 0))
        }
        return FormatEdit(range: whole, replacement: replacement, selection: newSelection).minimized(in: ns)
    }

    static func isEmptyOrBlank(_ line: [UInt16]) -> Bool { line.allSatisfy(isBlank) }

    /// The heading level of a line (1 to 6), or 0 when it is not an ATX heading (a mark, then a blank or the end).
    private static func headingLevel(_ line: [UInt16]) -> Int {
        var p = 0
        while p < line.count, p < 3, line[p] == space { p += 1 }
        var level = 0
        while p < line.count, line[p] == 0x23 { level += 1; p += 1 }
        guard level >= 1, level <= 6, p == line.count || isBlank(line[p]) else { return 0 }
        return level
    }

    /// The line without its heading mark (and the blank after it). Other lines are returned as they are.
    private static func stripHeading(_ line: [UInt16]) -> [UInt16] {
        guard headingLevel(line) > 0 else { return line }
        var p = 0
        while p < line.count, line[p] == space { p += 1 }
        while p < line.count, line[p] == 0x23 { p += 1 }
        while p < line.count, isBlank(line[p]) { p += 1 }
        return Array(line[p...])
    }

    /// The width of the indent of a line in columns (a tab counts as 4).
    private static func indentColumns(_ line: [UInt16]) -> Int {
        var columns = 0
        for u in line {
            if u == space { columns += 1 } else if u == tab { columns += 4 } else { break }
        }
        return columns
    }

    static func splitIndent(_ line: [UInt16]) -> (indent: [UInt16], body: [UInt16]) {
        var p = 0
        while p < line.count, isBlank(line[p]) { p += 1 }
        return (Array(line[..<p]), Array(line[p...]))
    }

    /// Whether a line starts with a bullet (`- `, `* `, `+ `) or a number (`1. `, `1) `), after its indent.
    private static func listMarker(_ line: [UInt16]) -> (bullet: Bool, number: Bool, length: Int) {
        let (indent, body) = splitIndent(line)
        guard let head = body.first else { return (false, false, 0) }
        if head == 0x2D || head == 0x2A || head == 0x2B, body.count >= 2, isBlank(body[1]) {
            var p = 1
            while p < body.count, isBlank(body[p]) { p += 1 }
            return (true, false, indent.count + p)
        }
        var p = 0
        while p < body.count, body[p] >= 0x30, body[p] <= 0x39, p < 9 { p += 1 }
        if p > 0, p < body.count, body[p] == 0x2E || body[p] == 0x29, p + 1 < body.count, isBlank(body[p + 1]) {
            var q = p + 1
            while q < body.count, isBlank(body[q]) { q += 1 }
            return (false, true, indent.count + q)
        }
        return (false, false, 0)
    }

    /// The line with its bullet or number taken away; the indent stays in front of the text.
    private static func stripListMarker(_ line: [UInt16]) -> [UInt16] {
        let marker = listMarker(line)
        guard marker.length > 0 else { return line }
        let (indent, _) = splitIndent(line)
        return indent + Array(line[marker.length...])
    }

    private static func isQuoted(_ line: [UInt16]) -> Bool {
        var p = 0
        while p < line.count, p < 3, line[p] == space { p += 1 }
        return p < line.count && line[p] == 0x3E
    }

    private static func unquote(_ line: [UInt16]) -> [UInt16] {
        var p = 0
        while p < line.count, p < 3, line[p] == space { p += 1 }
        guard p < line.count, line[p] == 0x3E else { return line }
        p += 1
        if p < line.count, line[p] == space { p += 1 }
        return Array(line[p...])
    }
}

extension FormatEdit {
    /// The same change with the unchanged start and end of the old text left out, so the editor replaces as little as
    /// possible. Never cuts between the two halves of a surrogate pair. The selection is moved with it.
    func minimized(in text: NSString) -> FormatEdit {
        let oldString = text.substring(with: range)
        let old = Array(oldString.utf16)
        let new = Array(replacement.utf16)
        var head = 0
        while head < old.count, head < new.count, old[head] == new[head] { head += 1 }
        if head > 0, UTF16.isLeadSurrogate(old[head - 1]) { head -= 1 }
        var tail = 0
        while tail < old.count - head, tail < new.count - head,
              old[old.count - 1 - tail] == new[new.count - 1 - tail] { tail += 1 }
        if tail > 0, UTF16.isTrailSurrogate(old[old.count - tail]) { tail -= 1 }
        // TAMIL-EDIT-1: a cut never splits a syllable (a letter with its vowel sign or pulli): both ends of the kept
        // part move out to a place that is a character boundary in the old text and in the new text.
        if head > 0 || tail > 0 {
            let oldCuts = Self.characterBoundaries(oldString), newCuts = Self.characterBoundaries(replacement)
            while head > 0, !(oldCuts.contains(head) && newCuts.contains(head)) { head -= 1 }
            while tail > 0, !(oldCuts.contains(old.count - tail) && newCuts.contains(new.count - tail)) { tail -= 1 }
            if tail > old.count - head || tail > new.count - head { tail = max(0, min(old.count - head, new.count - head)) }
        }
        let newRange = NSRange(location: range.location + head, length: old.count - head - tail)
        let newText = String(decoding: new[head..<(new.count - tail)], as: UTF16.self)
        return FormatEdit(range: newRange, replacement: newText, selection: selection)
    }

    /// UTF-16 offsets where a character (extended grapheme cluster) starts, and the end of the text.
    private static func characterBoundaries(_ text: String) -> Set<Int> {
        var cuts = Set<Int>([text.utf16.count])
        for index in text.indices { cuts.insert(index.utf16Offset(in: text)) }
        return cuts
    }
}
