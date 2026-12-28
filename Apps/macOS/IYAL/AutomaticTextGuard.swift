// M1-33 (TEXTSUBST-001): where automatic text changes (smart quotes, smart dashes, text replacement, spelling
// correction) must stay off so Markdown does not break. The user's choice is ON; the editor turns the changes off
// only while the caret is in one of these places:
//   - front matter (the block between a first-line `---` and the closing `---` or `...`),
//   - a fenced code block, including its opening line and any Mermaid fence,
//   - inline code (a run of backticks and its matching run, or an unmatched opening run still being typed),
//   - the destination of a link or image (`](` up to the closing `)`) and a link reference definition line,
//   - an angle-bracket construct (autolink or HTML tag) that is still open.
// It reads the text only, so it is always available and does not wait for the parser. It is a pure function.
// Speed (Vignesh PR 116, 1): it runs on every caret move. Whether a fence line opens or closes depends on the fences
// above it, so the scan starts at the top, but it copies only the text up to the end of the caret's line, once, and
// looks inside a line only when the line can be a fence. A text over `maxScanUnits` is treated as guarded: a slow scan
// on every key would hurt typing more than a missing smart quote.
import Foundation

enum AutomaticTextGuard {
    /// Above this size (UTF-16 units) the guard answers "guarded" without scanning.
    static let maxScanUnits = 2 * 1024 * 1024

    /// True when automatic changes must stay off at `caret` (a UTF-16 offset in `text`, as AppKit counts).
    static func isGuarded(_ text: String, caret: Int) -> Bool { isGuarded(text as NSString, caret: caret) }

    /// The same for the text storage's own string, so the editor does not copy the whole text first.
    static func isGuarded(_ text: NSString, caret: Int) -> Bool {
        let length = text.length
        if length > maxScanUnits { return true }
        let caret = max(0, min(caret, length))
        // The text up to the end of the caret's line; nothing after it matters.
        var lineEnd = caret
        while lineEnd < length, !isBreak(text.character(at: lineEnd)) { lineEnd += 1 }
        let units = [UInt16](unsafeUninitializedCapacity: lineEnd) { buffer, count in
            if let base = buffer.baseAddress, lineEnd > 0 {
                text.getCharacters(base, range: NSRange(location: 0, length: lineEnd))
            }
            count = lineEnd
        }
        var lineStart = caret
        while lineStart > 0, !isBreak(units[lineStart - 1]) { lineStart -= 1 }
        // Walk the lines before it to find out whether a front matter block or a fenced block is open.
        var state = BlockState()
        units.withUnsafeBufferPointer { units in
            var position = 0
            var lineNumber = 0
            while position < lineStart {
                var end = position
                while end < lineStart, !isBreak(units[end]) { end += 1 }
                if lineNumber == 0 || state.inFrontMatter || mayBeFence(units, position, end) {
                    state.feed(Array(units[position..<end]), lineNumber: lineNumber)
                }
                // Step over this line's break (CRLF is one break).
                if end < lineStart {
                    end += (units[end] == 0x0D && end + 1 < lineStart && units[end + 1] == 0x0A) ? 2 : 1
                }
                position = end
                lineNumber += 1
            }
        }
        let line = Array(units[lineStart..<lineEnd])
        let column = caret - lineStart
        if state.inFrontMatter || state.fence != nil { return true }
        // The caret's own line may open or close a block: front matter marks and fences are code-like all along.
        if lineStart == 0, isFrontMatterMark(line) { return true }
        if fenceMark(line) != nil { return true }
        return inInlineConstruct(line, column: column)
    }

    /// True when an empty last line (the caret at the very end of the text, after a final line break) lies inside an
    /// unclosed fence or front matter. `blockGuardedLineStarts` does not list a line with no text, so a character is
    /// added for the check. Also true when the text is too long to scan. False when `start` is not the end of the text.
    static func isEmptyFinalLineGuarded(_ text: NSString, at start: Int) -> Bool {
        guard start == text.length else { return false }
        let probe = (text as String + "x") as NSString
        guard let guarded = blockGuardedLineStarts(probe, in: NSRange(location: 0, length: probe.length)) else { return true }
        return guarded.contains(start)
    }

    /// The start offsets of the lines in `range` (whole lines) that are in front matter or in a fenced block, fence and
    /// front matter marks included. One pass from the top of the text for all the lines, where `isGuarded` would scan the
    /// top again for every line (HeadingShifter, Vignesh 325a468). nil when the text is over `maxScanUnits`: the caller
    /// treats every line as guarded, as `isGuarded` does.
    static func blockGuardedLineStarts(_ text: NSString, in range: NSRange) -> Set<Int>? {
        let length = text.length
        if length > maxScanUnits { return nil }
        let end = min(range.location + range.length, length)
        let units = [UInt16](unsafeUninitializedCapacity: end) { buffer, count in
            if let base = buffer.baseAddress, end > 0 { text.getCharacters(base, range: NSRange(location: 0, length: end)) }
            count = end
        }
        var guarded = Set<Int>()
        var state = BlockState()
        var position = 0
        var lineNumber = 0
        while position < end {
            var lineEnd = position
            while lineEnd < end, !isBreak(units[lineEnd]) { lineEnd += 1 }
            let line = Array(units[position..<lineEnd])
            let isMark = (lineNumber == 0 && isFrontMatterMark(line)) || fenceMark(line) != nil
            if position >= range.location, state.inFrontMatter || state.fence != nil || isMark { guarded.insert(position) }
            var first = 0
            while first < line.count, line[first] == 0x20 { first += 1 }
            let maybeFence = first < line.count && (line[first] == 0x60 || line[first] == 0x7E)
            if lineNumber == 0 || state.inFrontMatter || maybeFence { state.feed(line, lineNumber: lineNumber) }
            if lineEnd < end {
                lineEnd += (units[lineEnd] == 0x0D && lineEnd + 1 < end && units[lineEnd + 1] == 0x0A) ? 2 : 1
            }
            position = lineEnd
            lineNumber += 1
        }
        return guarded
    }

    /// A cheap first look: the first character that is not a space is a backtick or a tilde.
    private static func mayBeFence(_ units: UnsafeBufferPointer<UInt16>, _ start: Int, _ end: Int) -> Bool {
        var i = start
        while i < end, units[i] == 0x20 { i += 1 }
        return i < end && (units[i] == 0x60 || units[i] == 0x7E)
    }

    // MARK: Blocks

    private struct BlockState {
        var inFrontMatter = false
        var frontMatterPossible = true
        var fence: (char: UInt16, length: Int)?

        mutating func feed(_ line: [UInt16], lineNumber: Int) {
            if lineNumber == 0 {
                if AutomaticTextGuard.isFrontMatterMark(line) { inFrontMatter = true; return }
                frontMatterPossible = false
            }
            if inFrontMatter {
                if line == AutomaticTextGuard.units("---") || line == AutomaticTextGuard.units("...") { inFrontMatter = false }
                return
            }
            if let open = fence {
                if let mark = AutomaticTextGuard.fenceMark(line), mark.char == open.char, mark.length >= open.length,
                   mark.rest.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) {
                    fence = nil
                }
            } else if let mark = AutomaticTextGuard.fenceMark(line) {
                // A backtick fence's info string may not contain a backtick (else it is inline code).
                if mark.char == 0x60, mark.rest.contains(0x60) { return }
                fence = (mark.char, mark.length)
            }
        }
    }

    static func units(_ s: String) -> [UInt16] { Array(s.utf16) }

    /// A first line of exactly `---` (a byte order mark before it does not count as text).
    static func isFrontMatterMark(_ line: [UInt16]) -> Bool {
        var l = line[...]
        if l.first == 0xFEFF { l = l.dropFirst() }
        return Array(l) == units("---")
    }

    /// A fence line: up to 3 spaces, then 3 or more backticks or tildes.
    static func fenceMark(_ line: [UInt16]) -> (char: UInt16, length: Int, rest: [UInt16])? {
        var i = 0
        while i < line.count, i < 4, line[i] == 0x20 { i += 1 }
        guard i < 4, i < line.count, line[i] == 0x60 || line[i] == 0x7E else { return nil }
        let char = line[i]
        var j = i
        while j < line.count, line[j] == char { j += 1 }
        guard j - i >= 3 else { return nil }
        return (char, j - i, Array(line[j...]))
    }

    // MARK: Inline

    private static func inInlineConstruct(_ line: [UInt16], column: Int) -> Bool {
        let before = Array(line[..<min(column, line.count)])
        if inCode(line, column: column) { return true }
        // A link reference definition `[id]: destination "title"`.
        if let close = line.firstIndex(of: 0x5D), line.first == 0x5B, close + 1 < line.count,
           line[close + 1] == 0x3A, column > close { return true }
        // A link or image destination: after `](` and before its `)`.
        if let open = lastRange(of: units("]("), in: before) {
            let rest = before[(open + 2)...]
            if !rest.contains(0x29) { return true }
        }
        // An autolink or an HTML tag that is still open: `<` followed by a letter, `/` or `!`, no `>` yet.
        if let lt = before.lastIndex(of: 0x3C), lt + 1 < before.count {
            let next = before[lt + 1]
            let startsTag = (next >= 0x41 && next <= 0x5A) || (next >= 0x61 && next <= 0x7A) || next == 0x2F || next == 0x21
            if startsTag, !before[lt...].contains(0x3E) { return true }
        }
        return false
    }

    /// Inline code on one line: a run of N backticks opens a span that the next run of exactly N closes. An opener
    /// without a closer still counts while the caret is after it (the user is typing the code).
    private static func inCode(_ line: [UInt16], column: Int) -> Bool {
        var runs: [(start: Int, length: Int)] = []
        var i = 0
        while i < line.count {
            if line[i] == 0x5C { i += 2; continue }   // a backslash escapes the next character
            if line[i] == 0x60 {
                var j = i
                while j < line.count, line[j] == 0x60 { j += 1 }
                runs.append((i, j - i))
                i = j
            } else {
                i += 1
            }
        }
        var k = 0
        while k < runs.count {
            let open = runs[k]
            let openEnd = open.start + open.length
            if column < openEnd { return false }      // the caret is before this opener (or inside the run itself)
            if let closeIndex = runs[(k + 1)...].firstIndex(where: { $0.length == open.length }) {
                if column <= runs[closeIndex].start { return true }
                k = closeIndex + 1
            } else {
                return true   // unmatched opener before the caret
            }
        }
        return false
    }

    private static func lastRange(of needle: [UInt16], in hay: [UInt16]) -> Int? {
        guard hay.count >= needle.count else { return nil }
        var i = hay.count - needle.count
        while i >= 0 {
            if Array(hay[i..<(i + needle.count)]) == needle { return i }
            i -= 1
        }
        return nil
    }

    private static func isBreak(_ unit: UInt16) -> Bool { unit == 0x0A || unit == 0x0D }
}
