// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class GoToLineTests: XCTestCase {
    private func place(_ entry: String, _ text: String, current: Int = 1) -> GoToLine.Outcome {
        GoToLine.resolve(entry, in: text as NSString, currentLine: current)
    }

    private let ten = (1...10).map { "line \($0)" }.joined(separator: "\n")

    func testALineNumberGoesToThatLine() {
        XCTAssertEqual(place("3", "a\nbb\nccc"), .caret(NSRange(location: 5, length: 0)))
        XCTAssertEqual(place(" 2 ", "a\nbb\nccc"), .caret(NSRange(location: 2, length: 0)))
    }

    func testALinePastTheEndGoesToTheLastLine() {
        let last = (ten as NSString).range(of: "line 10").location
        XCTAssertEqual(place("12", ten), .caret(NSRange(location: last, length: 0)))
        XCTAssertEqual(place("99999999", ten), .caret(NSRange(location: last, length: 0)))
    }

    func testZeroAndWordsAreRefusedWithAMessage() {
        XCTAssertEqual(place("0", ten), .refused("Lines start at 1."))
        XCTAssertEqual(place("abc", ten), .refused(GoToLine.hint))
        XCTAssertEqual(place("", ten), .refused(GoToLine.hint))
        XCTAssertEqual(place("1:2:3", ten), .refused(GoToLine.hint))
        XCTAssertEqual(place("3:0", ten), .refused("Columns start at 1."))
        XCTAssertEqual(place("99999999999999999999", ten), .refused(GoToLine.hint))
    }

    func testAColumnIsKeptInsideTheLine() {
        XCTAssertEqual(place("2:2", "a\nbb\nccc"), .caret(NSRange(location: 3, length: 0)))
        XCTAssertEqual(place("2:9", "a\nbb\nccc"), .caret(NSRange(location: 4, length: 0)))
        XCTAssertEqual(place("2,2", "a\nbb\nccc"), .caret(NSRange(location: 3, length: 0)))
    }

    func testPlusAndMinusMoveFromTheCurrentLine() {
        XCTAssertEqual(place("+1", "a\nbb\nccc", current: 1), .caret(NSRange(location: 2, length: 0)))
        XCTAssertEqual(place("+9", "a\nbb\nccc", current: 2), .caret(NSRange(location: 5, length: 0)))
        XCTAssertEqual(place("-1", "a\nbb\nccc", current: 3), .caret(NSRange(location: 2, length: 0)))
        XCTAssertEqual(place("-9", "a\nbb\nccc", current: 2), .caret(NSRange(location: 0, length: 0)))
        XCTAssertEqual(place("+x", "a", current: 1), .refused(GoToLine.hint))
    }

    func testHugeNumbersNeverCrash() {
        let big = String(Int.max)
        let text = "a\nbb\nccc"
        XCTAssertEqual(place("+" + big, text, current: 2), .caret(NSRange(location: 5, length: 0)))
        XCTAssertEqual(place("-" + big, text, current: 2), .caret(NSRange(location: 0, length: 0)))
        XCTAssertEqual(place("+" + big, text, current: Int.max), .caret(NSRange(location: 5, length: 0)))
        XCTAssertEqual(place("-" + big, text, current: Int.min), .caret(NSRange(location: 0, length: 0)))
        XCTAssertEqual(place("+3", text, current: Int.max), .caret(NSRange(location: 5, length: 0)))
        XCTAssertEqual(place(big, text), .caret(NSRange(location: 5, length: 0)))
        XCTAssertEqual(place("2:" + big, text), .caret(NSRange(location: 4, length: 0)))
        XCTAssertEqual(place("+" + big + "0", text), .refused(GoToLine.hint), "more than an Int is refused")
    }

    func testCRLFAndEmojiLinesWork() {
        XCTAssertEqual(place("2", "a\r\nbb\r\nccc"), .caret(NSRange(location: 3, length: 0)))
        XCTAssertEqual(place("3", "a\r\nbb\r\nccc"), .caret(NSRange(location: 7, length: 0)))
        let text = "\u{1F600}\u{1F600} x\nnext"
        XCTAssertEqual(place("1:3", text), .caret(NSRange(location: 4, length: 0)), "an emoji is one column and two units")
        XCTAssertEqual(place("2", text), .caret(NSRange(location: 7, length: 0)))
    }

    func testTamilColumnsCountWhatTheUserSees() {
        XCTAssertEqual(place("1:3", "தமிழ் x"), .caret(NSRange(location: 3, length: 0)), "த, மி, ழ் are three columns")
    }
}
