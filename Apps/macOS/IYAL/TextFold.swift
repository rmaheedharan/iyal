// Matching text that looks the same (TAMIL-FOLD-1, FR-WS-007, FR-DOC-006, AC-WORK-017). Search and Open Quickly compare
// folded text: the two spellings of one Tamil syllable (precomposed கொ, or a consonant with its two vowel signs)
// match, and the invisible joiners ZWJ and ZWNJ are ignored. Matching only: no file, name or document is changed
// (NAME-BIDI-001 stays), and a hit still points at the original text.
//
// Owner question Q1 (2026-12-30): should the joiners count as nothing? Recommended answer: yes. The answer sits
// behind `ignoresJoiners`; if the owner says no, only that constant changes.
import Foundation

enum TextFold {
    /// Owner question Q1: ignore ZWJ (U+200D) and ZWNJ (U+200C) when matching.
    static let ignoresJoiners = true

    static func isJoiner(_ unit: UInt16) -> Bool { unit == 0x200C || unit == 0x200D }

    private static func isTamil(_ scalar: Unicode.Scalar) -> Bool { (0x0B80...0x0BFF).contains(scalar.value) }

    /// `s` without ZWJ and ZWNJ (when `ignoresJoiners`).
    static func removingJoiners(_ s: String) -> String {
        guard ignoresJoiners, s.utf16.contains(where: isJoiner) else { return s }
        return String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value != 0x200C && $0.value != 0x200D }))
    }

    /// The form that two spellings of the same text share. Case, accents and width are ignored for every script
    /// except Tamil, where a pulli or a vowel sign is part of the letter and is kept; canonical equivalents
    /// (precomposed and combined) become the same; joiners are dropped.
    static func fold(_ s: String) -> String {
        let text = removingJoiners(s)
        var out = String.UnicodeScalarView()
        var run = String.UnicodeScalarView()
        func flush() {
            guard !run.isEmpty else { return }
            let folded = String(run).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            out.append(contentsOf: folded.unicodeScalars)
            run = String.UnicodeScalarView()
        }
        for scalar in text.unicodeScalars {
            if isTamil(scalar) { flush(); out.append(scalar) } else { run.append(scalar) }
        }
        flush()
        return String(out).precomposedStringWithCanonicalMapping
    }

    /// A text with its joiners taken out, and how to get back: `toOriginal[i]` is where stripped unit `i` was
    /// (one extra entry at the end for the end of the text), `toStripped[j]` is where original unit `j` went.
    struct JoinerMap: Sendable {
        let stripped: String
        let toOriginal: [Int]
        let toStripped: [Int]

        /// Nil when the text has no joiner (or joiners are not ignored): use the text as it is.
        init?(_ text: String) {
            guard TextFold.ignoresJoiners, text.utf16.contains(where: TextFold.isJoiner) else { return nil }
            var units: [UInt16] = []
            var toOriginal: [Int] = []
            var toStripped: [Int] = []
            units.reserveCapacity(text.utf16.count)
            for (i, u) in text.utf16.enumerated() {
                toStripped.append(units.count)
                if !TextFold.isJoiner(u) { units.append(u); toOriginal.append(i) }
            }
            toStripped.append(units.count)
            toOriginal.append(text.utf16.count)
            self.stripped = String(decoding: units, as: UTF16.self)
            self.toOriginal = toOriginal
            self.toStripped = toStripped
        }

        /// A range of the stripped text, as a range of the original text (joiners inside the match stay inside).
        func original(_ r: NSRange) -> NSRange {
            guard r.length > 0 else { return NSRange(location: toOriginal[min(r.location, toOriginal.count - 1)], length: 0) }
            let start = toOriginal[r.location]
            let end = toOriginal[r.location + r.length - 1] + 1
            return NSRange(location: start, length: end - start)
        }

        /// Where an original offset is in the stripped text.
        func strippedOffset(_ original: Int) -> Int { toStripped[min(max(original, 0), toStripped.count - 1)] }
    }
}
