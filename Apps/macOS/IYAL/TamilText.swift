// Tamil text in the editing helpers (TAMIL-EDIT-1, FR-DOC-001, FR-DOC-002, AC-DOC-003, AC-DOC-008, AC-DOC-009).
// A Tamil syllable is one unit for what the user sees: a consonant with its pulli or vowel signs (கொ, தமிழ்), and the two
// grantha clusters that are written as one glyph (க்ஷ, ஸ்ரீ). Align Table pads by these units, not by UTF-16 code units.
//
// Owner question Q2 (2026-12-30): pad by the syllables the user sees, or by the screen width in the editor font?
// Recommended answer: syllable count (simple, the same on every Mac, and the source stays plain text). The choice sits
// behind `alignBySyllables`. Padding by real screen width would need a font and would give different files on different
// Macs, so it is not built here; if the owner chooses it, it is a new design, not a change of this constant.
import Foundation

enum TamilText {
    /// Owner question Q2: Align Table pads Tamil cells by the number of syllables.
    static let alignBySyllables = true

    /// The units of `text` as the user sees them: the extended grapheme clusters, except that க்ஷ and ஸ்ரீ count as one.
    static func units(_ text: String) -> [Character] {
        var result: [Character] = []
        var merged = false
        let characters = Array(text)
        for (i, ch) in characters.enumerated() {
            if merged { merged = false; continue }
            result.append(ch)
            guard alignBySyllables, i + 1 < characters.count else { continue }
            let next = characters[i + 1]
            if (ch == "\u{0B95}\u{0BCD}" && next.unicodeScalars.first == "\u{0BB7}")      // க் + ஷ...
                || (ch == "\u{0BB8}\u{0BCD}" && next.unicodeScalars.first == "\u{0BB0}") {  // ஸ் + ர...
                merged = true
            }
        }
        return result
    }
}
