// R6-13 (FR-DOC-002, AC-DOC-009): plans a Replace All for ONE document as a list, before anything is written: every match with its line,
// a little text before and after it, and where it will be after the replacement. Pure: it never changes text by itself; `apply` returns a
// new string and the caller decides what to do with it. Replace in the whole workspace stays off (REPLACE-WS-001).
//
// Rules (checked by `FindReplacePlannerTests`):
//   - The search is plain text, not a pattern. An empty search gives no match.
//   - Case is ignored unless `matchCase` is set. Accents are never ignored.
//   - `wholeWord`: the characters just before and after the match must not be a letter, a mark (so a Tamil vowel sign belongs to its
//     word), a number or `_`. So `cat` is not found inside `catalog` or `concat`, but is found in `a cat.` and `(cat)`.
//   - A match never starts or ends inside one displayed character: searching `க` does not find the `க` of `கு` (consonant and vowel sign).
//   - Matches do not overlap and are found left to right.
//   - Ranges are UTF-16 offsets (the unit of the editor). `range` is in the original text; `resultRange` is where the replacement text
//     sits in the new text, so a longer or shorter replacement keeps every later range right.

import Foundation

public enum FindReplacePlanner {
    public struct Options: Sendable, Equatable {
        public var matchCase: Bool
        public var wholeWord: Bool
        public init(matchCase: Bool = false, wholeWord: Bool = false) {
            self.matchCase = matchCase
            self.wholeWord = wholeWord
        }
    }

    public struct Replacement: Sendable, Equatable {
        /// The match in the original text, in UTF-16 units.
        public let range: NSRange
        /// The replacement text in the new text, in UTF-16 units.
        public let resultRange: NSRange
        /// 1-based line of the match (LF, CRLF and CR end a line).
        public let line: Int
        public let matched: String
        /// Up to `contextLength` characters before the match on its line, and after it.
        public let before: String
        public let after: String
    }

    public struct Plan: Sendable, Equatable {
        public let replacements: [Replacement]
        public let replacement: String
        public var count: Int { replacements.count }
    }

    public static let contextLength = 24

    public static func plan(text: String, search: String, replacement: String, options: Options = .init()) -> Plan {
        guard !search.isEmpty else { return Plan(replacements: [], replacement: replacement) }
        let ns = text as NSString
        let flags: NSString.CompareOptions = options.matchCase ? [.literal] : [.caseInsensitive, .literal]
        let lineStarts = lineStartOffsets(text)
        var found: [Replacement] = []
        var delta = 0
        var from = 0
        let replacementLength = (replacement as NSString).length
        while from < ns.length {
            let hit = ns.range(of: search, options: flags, range: NSRange(location: from, length: ns.length - from))
            if hit.location == NSNotFound { break }
            if !isOnLetterBoundaries(ns, hit) {  // never start or end inside a letter (a Tamil consonant with its vowel sign, an emoji)
                from = hit.location + 1
                continue
            }
            if options.wholeWord, !isWholeWord(ns, hit) {
                from = hit.location + 1
                continue
            }
            let line = lineNumber(of: hit.location, in: lineStarts)
            let (before, after) = context(text, ns, hit, lineStart: lineStarts[line - 1])
            found.append(Replacement(range: hit,
                                     resultRange: NSRange(location: hit.location + delta, length: replacementLength),
                                     line: line, matched: ns.substring(with: hit), before: before, after: after))
            delta += replacementLength - hit.length
            from = hit.location + max(hit.length, 1)
        }
        return Plan(replacements: found, replacement: replacement)
    }

    /// The text with every planned replacement made, or nil when `text` is not the text the plan was made for: a range is out of
    /// bounds, or the text at a range is no longer the matched text. Nothing is changed in that case.
    public static func apply(_ plan: Plan, to text: String) -> String? {
        let ns = text as NSString
        var out = ""
        var cursor = 0
        for r in plan.replacements {
            guard r.range.location >= cursor, NSMaxRange(r.range) <= ns.length else { return nil }
            let current = ns.substring(with: r.range)
            guard Array(current.unicodeScalars) == Array(r.matched.unicodeScalars) else { return nil }
            out += ns.substring(with: NSRange(location: cursor, length: r.range.location - cursor))
            out += plan.replacement
            cursor = NSMaxRange(r.range)
        }
        out += ns.substring(from: cursor)
        return out
    }

    // MARK: helpers

    /// True when the range neither starts nor ends in the middle of one displayed character (a base letter with its signs, a surrogate
    /// pair, an emoji sequence). A match inside one would leave a stray sign behind after the replacement.
    private static func isOnLetterBoundaries(_ ns: NSString, _ range: NSRange) -> Bool {
        if range.location > 0, ns.rangeOfComposedCharacterSequence(at: range.location).location != range.location { return false }
        let end = NSMaxRange(range)
        if end < ns.length, ns.rangeOfComposedCharacterSequence(at: end).location != end { return false }
        return true
    }

    private static func isWordScalar(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return s == "_"
        }
    }

    private static func isWholeWord(_ ns: NSString, _ hit: NSRange) -> Bool {
        if hit.location > 0 {
            let before = ns.substring(with: ns.rangeOfComposedCharacterSequence(at: hit.location - 1))
            if let s = before.unicodeScalars.last, isWordScalar(s) { return false }
        }
        if NSMaxRange(hit) < ns.length {
            let after = ns.substring(with: ns.rangeOfComposedCharacterSequence(at: NSMaxRange(hit)))
            if let s = after.unicodeScalars.first, isWordScalar(s) { return false }
        }
        return true
    }

    /// UTF-16 offsets where each line starts. Always has at least one entry.
    private static func lineStartOffsets(_ text: String) -> [Int] {
        var starts = [0]
        var offset = 0
        var previousWasCR = false
        for unit in text.utf16 {
            offset += 1
            if unit == 10 {
                if previousWasCR { starts[starts.count - 1] = offset } else { starts.append(offset) }
                previousWasCR = false
            } else if unit == 13 {
                starts.append(offset)
                previousWasCR = true
            } else {
                previousWasCR = false
            }
        }
        return starts
    }

    private static func lineNumber(of offset: Int, in starts: [Int]) -> Int {
        var low = 0, high = starts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if starts[mid] <= offset { low = mid } else { high = mid - 1 }
        }
        return low + 1
    }

    private static func context(_ text: String, _ ns: NSString, _ hit: NSRange, lineStart: Int) -> (String, String) {
        let beforeRaw = ns.substring(with: NSRange(location: lineStart, length: hit.location - lineStart))
        var lineEnd = NSMaxRange(hit)
        while lineEnd < ns.length, ns.character(at: lineEnd) != 10, ns.character(at: lineEnd) != 13 { lineEnd += 1 }
        let afterRaw = ns.substring(with: NSRange(location: NSMaxRange(hit), length: lineEnd - NSMaxRange(hit)))
        return (String(beforeRaw.suffix(contextLength)), String(afterRaw.prefix(contextLength)))
    }
}
