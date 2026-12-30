// covers: AC-WORK-017
// covers: AC-WORK-011
// TAMIL-FOLD-1: matching that ignores spelling differences of the same Tamil text and the joiners ZWJ and ZWNJ.
import XCTest
@testable import IYAL

final class TextFoldTests: XCTestCase {
    private let precomposed = "\u{0B95}\u{0BCA}"           // கொ as one vowel sign
    private let combined = "\u{0B95}\u{0BC6}\u{0BBE}"      // க + ெ + ா

    func testTheTwoSpellingsOfOneSyllableFoldToTheSameText() {
        XCTAssertEqual(TextFold.fold(precomposed), TextFold.fold(combined))
        XCTAssertEqual(TextFold.fold("பாடம்" + precomposed), TextFold.fold("பாடம்" + combined))
    }

    func testZWJAndZWNJAreIgnored() {
        XCTAssertEqual(TextFold.fold("க்\u{200D}ஷ"), TextFold.fold("க்ஷ"))
        XCTAssertEqual(TextFold.fold("a\u{200C}b"), "ab")
    }

    func testThePulliAndVowelSignsAreKept() {
        XCTAssertNotEqual(TextFold.fold("க்"), TextFold.fold("க"))
        XCTAssertNotEqual(TextFold.fold("கா"), TextFold.fold("க"))
    }

    func testLatinCaseAccentAndWidthRulesAreUnchanged() {
        XCTAssertEqual(TextFold.fold("Caf\u{00E9}"), "cafe")
        XCTAssertEqual(TextFold.fold("\u{FF21}bc"), "abc")
        XCTAssertEqual(TextFold.fold("Readme.MD"), "readme.md")
    }

    func testMixedTextFoldsEachPartItsOwnWay() {
        XCTAssertEqual(TextFold.fold("Notes \(combined) Caf\u{00E9}"), TextFold.fold("notes \(precomposed) cafe"))
    }

    func testTheJoinerMapPointsBackAtTheOriginalText() {
        let text = "xa\u{200C}bc\u{200D}d"
        let map = TextFold.JoinerMap(text)
        XCTAssertNotNil(map)
        XCTAssertEqual(map?.stripped, "xabcd")
        // "bc" is at 2..<4 of the stripped text; in the original it spans b, the joiner, c... c at 4.
        XCTAssertEqual(map?.original(NSRange(location: 2, length: 2)), NSRange(location: 3, length: 2))
        XCTAssertEqual(map?.original(NSRange(location: 1, length: 3)), NSRange(location: 1, length: 4))
        XCTAssertEqual(map?.strippedOffset(4), 3)
        XCTAssertNil(TextFold.JoinerMap("no joiners here"))
    }

    func testAFiveThousandFileRankStaysFast() {
        let files = (0..<5_000).map { WorkspaceFile(relativePath: "folder\($0 % 50)/file\($0) குறிப்பு.md", url: URL(fileURLWithPath: "/w/folder\($0 % 50)/file\($0).md")) }
        let start = Date()
        let result = QuickOpenMatcher.rank(files, query: "குறிப்பு")
        XCTAssertFalse(result.isEmpty)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3.0)
    }
}
