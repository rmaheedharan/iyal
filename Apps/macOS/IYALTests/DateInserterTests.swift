// covers: AC-DOC-009
// FR-DOC-002: Insert > Date puts today's date as plain text at the caret.
import XCTest
@testable import IYAL

final class DateInserterTests: XCTestCase {
    // 2026-12-28 09:05:30 UTC
    private let moment = Date(timeIntervalSince1970: 1_798_448_730)
    private let utc = TimeZone(identifier: "UTC")!
    private let kolkata = TimeZone(identifier: "Asia/Kolkata")!

    func testDateAndDateTimeUseFixedDigits() {
        XCTAssertEqual(DateInserter.text(for: moment, style: .date, timeZone: utc), "2026-12-28")
        XCTAssertEqual(DateInserter.text(for: moment, style: .dateTime, timeZone: utc), "2026-12-28 09:05")
    }

    func testTheTimeZoneDecidesTheDay() {
        XCTAssertEqual(DateInserter.text(for: moment, style: .dateTime, timeZone: kolkata), "2026-12-28 14:35")
        let late = Date(timeIntervalSince1970: 1_798_448_730 + 10 * 3600)   // 19:05 on the 28th in UTC, 00:35 on the 29th in Kolkata
        XCTAssertEqual(DateInserter.text(for: late, style: .date, timeZone: kolkata), "2026-12-29")
        XCTAssertEqual(DateInserter.text(for: late, style: .date, timeZone: utc), "2026-12-28")
    }

    func testTheCaretGetsTheDateAndKeepsGoing() {
        let ns = "Due: ." as NSString
        let edit = DateInserter.edit(in: ns, selection: NSRange(location: 5, length: 0), date: moment, style: .date, timeZone: utc)
        XCTAssertEqual(edit?.replacement, "2026-12-28")
        XCTAssertEqual(edit?.range, NSRange(location: 5, length: 0))
        XCTAssertEqual(edit?.selection, NSRange(location: 15, length: 0))
    }

    func testASelectionIsReplaced() {
        let ns = "Due: TBD." as NSString
        let edit = DateInserter.edit(in: ns, selection: NSRange(location: 5, length: 3), date: moment, style: .date, timeZone: utc)
        XCTAssertEqual(edit?.range, NSRange(location: 5, length: 3))
        XCTAssertEqual(edit?.selection, NSRange(location: 15, length: 0))
    }

    func testABadSelectionDoesNothing() {
        let ns = "ab" as NSString
        XCTAssertNil(DateInserter.edit(in: ns, selection: NSRange(location: 1, length: 5), date: moment, style: .date, timeZone: utc))
        XCTAssertNil(DateInserter.edit(in: ns, selection: NSRange(location: NSNotFound, length: 0), date: moment, style: .date, timeZone: utc))
    }
}
