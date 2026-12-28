// FR-DOC-002 / AC-DOC-009: Insert > Date and Insert > Date and Time. Puts today's date as plain text at the caret (the
// selection is replaced): `2026-12-28`, or `2026-12-28 09:30`. The digits are fixed (Gregorian, western digits, 24-hour
// clock) so the text sorts and reads the same on every Mac and in every Markdown reader. Pure text in, one edit out
// (`FormatEdit`); the date and the time zone come in as values, so the tests need no clock.
import Foundation

enum DateInserter {
    enum Style { case date, dateTime }

    static func text(for date: Date, style: Style, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let day = pad(parts.year ?? 1970, 4) + "-" + pad(parts.month ?? 1, 2) + "-" + pad(parts.day ?? 1, 2)
        guard style == .dateTime else { return day }
        return day + " " + pad(parts.hour ?? 0, 2) + ":" + pad(parts.minute ?? 0, 2)
    }

    static func edit(in ns: NSString, selection: NSRange, date: Date, style: Style, timeZone: TimeZone) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        let replacement = text(for: date, style: style, timeZone: timeZone)
        return FormatEdit(range: selection, replacement: replacement,
                          selection: NSRange(location: selection.location + replacement.utf16.count, length: 0))
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let digits = String(max(0, value))
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}
