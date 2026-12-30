// R3-UI-1 (FR-DOC-002, AC-DOC-009): what Go to Line does with what the user typed. Pure: it reads the text and gives a caret
// place or a short message, and never changes a byte.
//
// Rules:
//   - "12" is line 12, "12:5" (or "12,5") is line 12 and column 5, "+3" and "-3" move from the caret's line.
//   - A line past the end goes to the last line; a line before the first (from "-3") goes to the first line.
//   - "0", words and empty text are refused with a message. Lines and columns start at 1.
//   - A column counts characters the user sees and is kept inside the line. CRLF, CR and LF each end a line once.
import Foundation

enum GoToLine {
    enum Outcome: Equatable, Sendable {
        case caret(NSRange)
        case refused(String)
    }

    static let hint = "Type a line number, for example 12, 12:5 or +3."

    /// The place for `entry` in `text`. `currentLine` (from 1) is the caret's line, used by "+3" and "-3".
    static func resolve(_ entry: String, in text: NSString, currentLine: Int) -> Outcome {
        let typed = entry.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return .refused(hint) }
        let lastLine = DocumentStatistics.lineCount(text as String)
        var line: Int
        var column = 1
        if let first = typed.first, first == "+" || first == "-" {
            guard let step = Int(typed.dropFirst().trimmingCharacters(in: .whitespaces)), step >= 0 else { return .refused(hint) }
            // Both numbers are brought inside the document first, so the sum can never overflow.
            let from = min(max(currentLine, 1), lastLine)
            let move = min(step, lastLine)
            line = first == "+" ? from + move : from - move
        } else {
            let parts = typed.split(omittingEmptySubsequences: false, whereSeparator: { $0 == ":" || $0 == "," })
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 1 || parts.count == 2, let number = Int(parts[0]) else { return .refused(hint) }
            guard number >= 1 else { return .refused("Lines start at 1.") }
            line = number
            if parts.count == 2 {
                guard let wanted = Int(parts[1]) else { return .refused(hint) }
                guard wanted >= 1 else { return .refused("Columns start at 1.") }
                column = wanted
            }
        }
        line = min(max(line, 1), lastLine)
        guard let offset = LineLocator.offset(line: line, column: column, in: text) else { return .refused(hint) }
        return .caret(NSRange(location: offset, length: 0))
    }
}
