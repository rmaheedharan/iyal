// covers: AC-DOC-009
// FR-DOC-002: the numbers in the status bar and the place of a line for Go to Line.
import XCTest
@testable import IYAL

final class DocumentStatisticsTests: XCTestCase {
    func testCountsWordsCharactersAndLines() {
        let stats = DocumentStatistics.count("One two\nthree\n")
        XCTAssertEqual(stats, DocumentStatistics(words: 3, characters: 14, lines: 3))
    }

    func testMarksAndRulesAreNotWords() {
        XCTAssertEqual(DocumentStatistics.wordCount("# Title\n---\n- item\n> quote\n***"), 3)
        XCTAssertEqual(DocumentStatistics.wordCount("a1 2 ... x-y"), 3)
        XCTAssertEqual(DocumentStatistics.wordCount(""), 0)
        XCTAssertEqual(DocumentStatistics.wordCount("   \n\t "), 0)
    }

    func testTamilWordsAndCharacters() {
        // "தமிழ் மொழி": two words; a character is what the user sees (த, மி, ழ், space, மொ, ழி).
        let stats = DocumentStatistics.count("தமிழ் மொழி")
        XCTAssertEqual(stats?.words, 2)
        XCTAssertEqual(stats?.characters, 6)
    }

    func testLineEndingsCountOnce() {
        XCTAssertEqual(DocumentStatistics.lineCount("a\r\nb\r\nc"), 3)
        XCTAssertEqual(DocumentStatistics.lineCount("a\rb\rc"), 3)
        XCTAssertEqual(DocumentStatistics.lineCount("a\nb\n"), 3)
        XCTAssertEqual(DocumentStatistics.lineCount(""), 1)
        XCTAssertEqual(DocumentStatistics.lineCount("a\r\n\r\n"), 3)
    }

    func testTooLongTextIsNotCounted() {
        let big = String(repeating: "a", count: DocumentStatistics.maxUnits + 1)
        XCTAssertNil(DocumentStatistics.count(big))
    }

    func testPosition() {
        let text = "ab\ncd\r\nef\rgh" as NSString
        XCTAssertTrue(LineLocator.position(of: 0, in: text) == (1, 1))
        XCTAssertTrue(LineLocator.position(of: 2, in: text) == (1, 3))
        XCTAssertTrue(LineLocator.position(of: 3, in: text) == (2, 1))
        XCTAssertTrue(LineLocator.position(of: 5, in: text) == (2, 3))
        XCTAssertTrue(LineLocator.position(of: 6, in: text) == (3, 1))   // between CR and LF: the CR already ended the line
        XCTAssertTrue(LineLocator.position(of: 7, in: text) == (3, 1))
        XCTAssertTrue(LineLocator.position(of: 10, in: text) == (4, 1))
        XCTAssertTrue(LineLocator.position(of: 12, in: text) == (4, 3))
        XCTAssertTrue(LineLocator.position(of: 99, in: text) == (4, 3))   // outside: moved inside
        XCTAssertTrue(LineLocator.position(of: -4, in: text) == (1, 1))
    }

    func testColumnCountsCharactersTheUserSees() {
        let text = "தமிழ் x" as NSString
        // Caret after the Tamil word and the space: 4 characters (த, மி, ழ், space) before it, so column 5.
        let offset = ("தமிழ் " as NSString).length
        XCTAssertTrue(LineLocator.position(of: offset, in: text) == (1, 5))
        let emoji = "😀a" as NSString
        XCTAssertTrue(LineLocator.position(of: 2, in: emoji) == (1, 2))
    }

    func testOffsetOfALine() {
        let text = "ab\ncd\r\nef\rgh" as NSString
        XCTAssertEqual(LineLocator.offset(line: 1, in: text), 0)
        XCTAssertEqual(LineLocator.offset(line: 2, in: text), 3)
        XCTAssertEqual(LineLocator.offset(line: 3, in: text), 7)
        XCTAssertEqual(LineLocator.offset(line: 4, in: text), 10)
        XCTAssertNil(LineLocator.offset(line: 5, in: text))
        XCTAssertNil(LineLocator.offset(line: 0, in: text))
        XCTAssertNil(LineLocator.offset(line: -1, in: text))
    }

    func testOffsetWithColumnIsClampedToTheLine() {
        let text = "abc\nde" as NSString
        XCTAssertEqual(LineLocator.offset(line: 1, column: 3, in: text), 2)
        XCTAssertEqual(LineLocator.offset(line: 1, column: 99, in: text), 3)   // end of line 1, before the break
        XCTAssertEqual(LineLocator.offset(line: 2, column: 2, in: text), 5)
        let tamil = "தமிழ் x" as NSString
        XCTAssertEqual(LineLocator.offset(line: 1, column: 5, in: tamil), ("தமிழ் " as NSString).length)
    }

    func testTheLastLineAfterATrailingBreakExists() {
        let text = "a\n" as NSString
        XCTAssertEqual(LineLocator.offset(line: 2, in: text), 2)
        XCTAssertNil(LineLocator.offset(line: 3, in: text))
        XCTAssertEqual(LineLocator.offset(line: 1, in: "" as NSString), 0)
    }

    func testParsingWhatTheUserTypes() {
        XCTAssertTrue(LineLocator.parse("12").map { $0 == (12, 1) } ?? false)
        XCTAssertTrue(LineLocator.parse(" 12 : 5 ").map { $0 == (12, 5) } ?? false)
        XCTAssertTrue(LineLocator.parse("3,4").map { $0 == (3, 4) } ?? false)
        XCTAssertNil(LineLocator.parse(""))
        XCTAssertNil(LineLocator.parse("abc"))
        XCTAssertNil(LineLocator.parse("0"))
        XCTAssertNil(LineLocator.parse("-3"))
        XCTAssertNil(LineLocator.parse("1:0"))
        XCTAssertNil(LineLocator.parse("1:2:3"))
    }
}
