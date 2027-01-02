// TAMIL-FOLD-1 (FR-WS-007, FR-DOC-006): one way to fold text for matching. Pure text work, no disk access.
// - Case, accents and width are ignored for Latin and other scripts (as before).
// - The invisible joiners ZWJ (U+200D) and ZWNJ (U+200C) are ignored, so a word with and without them matches.
// - Two spellings of the same Tamil syllable (for example கொ as one letter or as கெ + ா) fold to the same text.
// - Tamil letters, vowel signs and the pulli are never stripped or changed otherwise.
// Matching only: no file, name or document text is ever changed (NAME-BIDI-001 stays). `Folded` maps a range of the
// folded text back to the original text, so a hit still points at the text as the user typed it.
import Foundation

enum TextFold {
    static let zeroWidthNonJoiner: Unicode.Scalar = "\u{200C}"
    static let zeroWidthJoiner: Unicode.Scalar = "\u{200D}"

    private static func foldOptions(keepCase: Bool) -> String.CompareOptions {
        keepCase ? [.diacriticInsensitive, .widthInsensitive] : [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
    }

    static func isJoiner(_ s: Unicode.Scalar) -> Bool { s == zeroWidthNonJoiner || s == zeroWidthJoiner }

    /// The Tamil block (U+0B80 to U+0BFF).
    static func isTamil(_ s: Unicode.Scalar) -> Bool { (0x0B80...0x0BFF).contains(s.value) }

    /// `s` folded for matching. Equal folded text means the two strings match.
    /// `keepCase`: letter case is kept (Match Case in Find in Workspace).
    static func fold(_ s: String, keepCase: Bool = false) -> String {
        if !needsCareful(s) { return s.folding(options: foldOptions(keepCase: keepCase), locale: nil) }
        var out = ""
        for ch in s { out += foldCluster(ch, keepCase: keepCase) }
        return out
    }

    /// The folded text and, for each folded UTF-16 unit, the range of the original it came from.
    struct Folded: Equatable, Sendable {
        let text: String
        /// One entry per original character that gave folded text: folded UTF-16 start, and the original UTF-16 range.
        fileprivate let pieces: [(folded: Int, original: NSRange)]
        fileprivate let foldedLength: Int

        static func == (a: Folded, b: Folded) -> Bool { a.text == b.text }

        /// The range of the original text that a range of the folded text covers: it starts at the start of the
        /// character holding the first folded unit and ends at the end of the character holding the last one, so a hit
        /// never cuts a Tamil syllable in half. An empty range gives an empty range at the matching place. A range
        /// outside the folded text is clamped.
        func originalRange(forFolded r: NSRange) -> NSRange {
            guard !pieces.isEmpty else { return NSRange(location: 0, length: 0) }
            let start = max(0, min(r.location, foldedLength))
            let end = max(start, min(r.location + r.length, foldedLength))
            func index(containing unit: Int) -> Int {
                var lo = 0, hi = pieces.count - 1
                while lo < hi {
                    let mid = (lo + hi + 1) / 2
                    if pieces[mid].folded <= unit { lo = mid } else { hi = mid - 1 }
                }
                return lo
            }
            if start >= foldedLength {
                let last = pieces[pieces.count - 1].original
                return NSRange(location: last.location + last.length, length: 0)
            }
            let first = pieces[index(containing: start)].original
            if end == start { return NSRange(location: first.location, length: 0) }
            let last = pieces[index(containing: end - 1)].original
            return NSRange(location: first.location, length: last.location + last.length - first.location)
        }
    }

    /// Same text as `fold`, with the way back to the original (for hit columns and ranges).
    static func foldedWithMap(_ s: String, keepCase: Bool = false) -> Folded {
        var text = ""
        var pieces: [(folded: Int, original: NSRange)] = []
        var foldedLength = 0
        var originalOffset = 0
        for ch in s {
            let originalLength = ch.utf16.count
            let piece = foldCluster(ch, keepCase: keepCase)
            let n = piece.utf16.count
            if n > 0 {
                pieces.append((folded: foldedLength, original: NSRange(location: originalOffset, length: originalLength)))
                text += piece
                foldedLength += n
            } else if let lastIndex = pieces.indices.last {
                // A character that folds to nothing (a joiner alone) belongs to the character before it.
                pieces[lastIndex].original.length += originalLength
            }
            originalOffset += originalLength
        }
        return Folded(text: text, pieces: pieces, foldedLength: foldedLength)
    }

    // MARK: private

    /// True when the quick whole-string fold is not enough: a joiner or a Tamil letter is present.
    static func needsCareful(_ s: String) -> Bool {
        for u in s.unicodeScalars where isJoiner(u) || isTamil(u) { return true }
        return false
    }

    /// One user-visible character, folded. Joiners are dropped first, then the two spellings of a Tamil syllable are
    /// joined into the standard one. Tamil text is kept as it is; other scripts get the usual case/accent/width fold.
    private static func foldCluster(_ ch: Character, keepCase: Bool) -> String {
        var scalars = String.UnicodeScalarView()
        for u in ch.unicodeScalars where !isJoiner(u) { scalars.append(u) }
        let plain = String(scalars)
        guard let first = plain.unicodeScalars.first else { return "" }
        let composed = plain.precomposedStringWithCanonicalMapping
        if isTamil(first) { return composed }
        return composed.folding(options: foldOptions(keepCase: keepCase), locale: nil)
    }
}
