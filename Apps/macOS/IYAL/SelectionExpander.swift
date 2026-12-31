// R6-06 (FR-DOC-002, FR-DOC-006, AC-DOC-009): Edit > Expand Selection and Shrink Selection. From the caret the selection grows one step at a
// time: word, sentence, line, paragraph, section (up to the next heading of the same or a higher level) and the whole document. Shrink
// goes back the same steps. Pure range functions: the text goes in and a range comes out; nothing is changed.
//
// Rules:
//   - A word is a run of letters, digits, marks and `_`. Tamil vowel signs and other combining marks stay with their letter.
//   - A sentence ends at . ! ? … or ។ followed by a blank or the end of the paragraph; it stays inside one paragraph.
//   - A line has no line break in its range; a paragraph is the lines up to the next blank line; the section starts at its heading.
//   - Every step must be strictly bigger than the selection and contain it, so a step that would change nothing is skipped.
import Foundation

struct SelectionExpander {
    /// The selections before each expansion, newest last.
    private(set) var history: [NSRange] = []
    /// What the last expansion produced. A different selection means the user moved on, and the history starts again.
    private(set) var last: NSRange?
    /// The text length when the history was made. If the text is longer or shorter now, the saved ranges may not fit, so they are dropped.
    private var textLength: Int?

    mutating func expand(in ns: NSString, current: NSRange) -> NSRange? {
        if let last, last != current || textLength != ns.length { reset() }
        guard let next = Self.nextRange(in: ns, from: current) else { return nil }
        history.append(current)
        last = next
        textLength = ns.length
        return next
    }

    /// One step back. `textLength` is the length of the text now: if it is not the length the history was made for, or a saved range does
    /// not fit in it, the history is dropped and nothing is returned (so the caller never gets a range outside the text).
    mutating func shrink(current: NSRange, textLength length: Int) -> NSRange? {
        guard last == current, textLength == length, let previous = history.popLast(),
              previous.location >= 0, previous.length >= 0, NSMaxRange(previous) <= length else { reset(); return nil }
        last = history.isEmpty ? nil : previous
        return previous
    }

    private mutating func reset() {
        history = []
        last = nil
        textLength = nil
    }

    // MARK: Steps

    /// The smallest step that strictly contains `current`, or nil when `current` is already the whole text.
    static func nextRange(in ns: NSString, from current: NSRange) -> NSRange? {
        guard current.location != NSNotFound, current.location >= 0, current.length >= 0,
              current.location + current.length <= ns.length, ns.length > 0 else { return nil }
        let steps: [(NSString, NSRange) -> NSRange?] = [word, sentence, line, paragraph, section, { ns, _ in NSRange(location: 0, length: ns.length) }]
        for step in steps {
            if let range = step(ns, current), range != current, contains(range, current) { return range }
        }
        return nil
    }

    private static func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
        outer.location <= inner.location && NSMaxRange(inner) <= NSMaxRange(outer)
    }

    // MARK: Word

    private static func isWordUnit(_ ns: NSString, at index: Int) -> Bool {
        let unit = ns.character(at: index)
        if unit == 0x5F { return true }
        let sequence = ns.rangeOfComposedCharacterSequence(at: index)
        let text = ns.substring(with: sequence)
        return text.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark: return true
            default: return scalar == "_"
            }
        }
    }

    private static func word(_ ns: NSString, _ current: NSRange) -> NSRange? {
        var start = current.location
        var end = NSMaxRange(current)
        if current.length == 0 {
            // A caret at the end of a word, or between a word and a blank, belongs to the word before it.
            if !(start < ns.length && isWordUnit(ns, at: start)) {
                guard start > 0, isWordUnit(ns, at: ns.rangeOfComposedCharacterSequence(at: start - 1).location) else { return nil }
            }
        } else {
            // A selection that is not inside one word is not widened by word.
            for i in current.location..<NSMaxRange(current) where !isWordUnit(ns, at: i) { return nil }
        }
        while start > 0 {
            let previous = ns.rangeOfComposedCharacterSequence(at: start - 1)
            guard isWordUnit(ns, at: previous.location) else { break }
            start = previous.location
        }
        while end < ns.length {
            guard isWordUnit(ns, at: end) else { break }
            end = NSMaxRange(ns.rangeOfComposedCharacterSequence(at: end))
        }
        return end > start ? NSRange(location: start, length: end - start) : nil
    }

    // MARK: Sentence, line, paragraph

    private static func isBreak(_ unit: unichar) -> Bool { unit == 0x0A || unit == 0x0D }
    private static func isBlankUnit(_ unit: unichar) -> Bool { unit == 0x20 || unit == 0x09 || isBreak(unit) }

    private static func line(_ ns: NSString, _ current: NSRange) -> NSRange? {
        let first = ns.lineRange(for: NSRange(location: current.location, length: 0))
        let last = ns.lineRange(for: NSRange(location: max(current.location, NSMaxRange(current) - (current.length > 0 ? 1 : 0)), length: 0))
        var end = NSMaxRange(last)
        while end > first.location, isBreak(ns.character(at: end - 1)) { end -= 1 }
        return NSRange(location: first.location, length: end - first.location)
    }

    private static func isBlankLine(_ ns: NSString, _ range: NSRange) -> Bool {
        let text = ns.substring(with: range)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func paragraph(_ ns: NSString, _ current: NSRange) -> NSRange? {
        let here = ns.lineRange(for: NSRange(location: current.location, length: 0))
        guard !isBlankLine(ns, here) else { return nil }
        var start = here.location
        while start > 0 {
            let previous = ns.lineRange(for: NSRange(location: start - 1, length: 0))
            if isBlankLine(ns, previous) { break }
            start = previous.location
        }
        let lastLine = ns.lineRange(for: NSRange(location: max(current.location, NSMaxRange(current) - (current.length > 0 ? 1 : 0)), length: 0))
        var end = NSMaxRange(lastLine)
        while end < ns.length {
            let next = ns.lineRange(for: NSRange(location: end, length: 0))
            if isBlankLine(ns, next) { break }
            end = NSMaxRange(next)
        }
        while end > start, isBreak(ns.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    private static let sentenceEnds: Set<unichar> = [0x2E, 0x21, 0x3F, 0x2026, 0x0964]

    private static func sentence(_ ns: NSString, _ current: NSRange) -> NSRange? {
        guard let para = paragraph(ns, current), contains(para, current) else { return nil }
        // Walk the paragraph and cut it after every end mark that is followed by a blank (or the end).
        var start = para.location
        var i = para.location
        let end = NSMaxRange(para)
        while i < end {
            if sentenceEnds.contains(ns.character(at: i)) {
                var j = i + 1
                while j < end, sentenceEnds.contains(ns.character(at: j)) { j += 1 }
                if j == end || isBlankUnit(ns.character(at: j)) {
                    let range = NSRange(location: start, length: j - start)
                    if contains(range, current) { return range }
                    var next = j
                    while next < end, isBlankUnit(ns.character(at: next)) { next += 1 }
                    start = next
                    i = next
                    continue
                }
                i = j
                continue
            }
            i += 1
        }
        let tail = NSRange(location: start, length: end - start)
        return contains(tail, current) && tail.length > 0 ? tail : nil
    }

    // MARK: Section

    private static func section(_ ns: NSString, _ current: NSRange) -> NSRange? {
        let items = DocumentOutline.items(in: ns as String)
        let heading = items.last { $0.location <= current.location }
        var start = 0
        var level = 0
        if let heading { start = heading.location; level = heading.level }
        let after = items.first { $0.location > max(current.location, start) && $0.level <= (level == 0 ? 6 : level) }
        var end = after?.location ?? ns.length
        // A section before the first heading ends at that heading.
        if heading == nil, let first = items.first { end = first.location }
        while end > start, isBreak(ns.character(at: end - 1)) { end -= 1 }
        return end > start ? NSRange(location: start, length: end - start) : nil
    }
}
