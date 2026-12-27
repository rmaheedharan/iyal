// FR-DOC-002: numbers about the open document for the status bar (words, characters, lines), the caret's line and
// column, and the place of a line for Go to Line. Reads text only. It never changes a byte.
//
// Rules:
//   - A line ends at LF, CRLF or CR. Other separators (U+2028, U+0085) are ordinary characters, as in the outline.
//   - A word is a run of characters between blanks that holds at least one letter or digit, so `---` and `#` are not
//     words. Tamil, accented and other scripts that use blanks count correctly; scripts written without blanks
//     (for example Chinese) count each blank-separated run as one word.
//   - A column counts characters as the user sees them (a Tamil syllable with its vowel sign is one), starting at 1.
import Foundation

struct DocumentStatistics: Equatable, Sendable {
    let words: Int
    let characters: Int
    let lines: Int

    /// Above this many UTF-16 units nothing is counted (the same idea as the outline and the editor limit).
    static let maxUnits = 5_000_000

    /// The counts for `text`, or nil when it is too long to count. Linear in the text size.
    static func count(_ text: String) -> DocumentStatistics? {
        guard text.utf16.count <= maxUnits else { return nil }
        return DocumentStatistics(words: wordCount(text), characters: text.count, lines: lineCount(text))
    }

    static func wordCount(_ text: String) -> Int {
        var words = 0
        var counted = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                counted = false
            } else {
                if !counted, scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                    counted = true
                    words += 1
                }
            }
        }
        return words
    }

    /// Line breaks plus one. A text that ends with a break has an empty last line, as editors show it.
    static func lineCount(_ text: String) -> Int {
        var lines = 1
        var previousWasCR = false
        for unit in text.utf16 {
            if unit == 0x0A {
                if !previousWasCR { lines += 1 }
                previousWasCR = false
            } else if unit == 0x0D {
                lines += 1
                previousWasCR = true
            } else {
                previousWasCR = false
            }
        }
        return lines
    }
}

/// Where the caret is, and where a line starts.
enum LineLocator {
    /// Line and column of a UTF-16 offset, both from 1. An offset outside the text is moved inside.
    static func position(of offset: Int, in text: NSString) -> (line: Int, column: Int) {
        let end = min(max(offset, 0), text.length)
        var line = 1
        var lineStart = 0
        var i = 0
        while i < end {
            let unit = text.character(at: i)
            if unit == 0x0D {
                // A CRLF pair is one break; an offset between the two units counts the break as seen.
                if i + 1 < end, text.character(at: i + 1) == 0x0A { i += 1 }
                line += 1
                lineStart = i + 1
            } else if unit == 0x0A {
                line += 1
                lineStart = i + 1
            }
            i += 1
        }
        let prefix = text.substring(with: NSRange(location: lineStart, length: end - lineStart))
        return (line, prefix.count + 1)
    }

    /// The UTF-16 offset of `line` (from 1) and `column` (from 1, clamped to the end of the line), or nil when the
    /// text has no such line.
    static func offset(line: Int, column: Int = 1, in text: NSString) -> Int? {
        guard line >= 1 else { return nil }
        var current = 1
        var lineStart = 0
        var i = 0
        while current < line {
            guard i < text.length else { return nil }
            let unit = text.character(at: i)
            if unit == 0x0D {
                if i + 1 < text.length, text.character(at: i + 1) == 0x0A { i += 1 }
                current += 1
                lineStart = i + 1
            } else if unit == 0x0A {
                current += 1
                lineStart = i + 1
            }
            i += 1
        }
        var lineEnd = lineStart
        while lineEnd < text.length, text.character(at: lineEnd) != 0x0A, text.character(at: lineEnd) != 0x0D { lineEnd += 1 }
        guard column > 1 else { return lineStart }
        let content = text.substring(with: NSRange(location: lineStart, length: lineEnd - lineStart))
        var utf16 = 0
        var seen = 0
        for character in content {
            if seen == column - 1 { break }
            utf16 += character.utf16.count
            seen += 1
        }
        return lineStart + utf16
    }

    /// "12" or "12:5" (also "12,5"). Both numbers are 1 or more.
    static func parse(_ text: String) -> (line: Int, column: Int)? {
        let parts = text.split(whereSeparator: { $0 == ":" || $0 == "," }).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 1 || parts.count == 2, let line = Int(parts[0]), line >= 1 else { return nil }
        if parts.count == 2 {
            guard let column = Int(parts[1]), column >= 1 else { return nil }
            return (line, column)
        }
        return (line, 1)
    }
}
