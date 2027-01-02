// covers: AC-IO-001
// covers: AC-WORK-017
// covers: AC-DOC-011
// TAMIL-FOLD-1: the shared fold for Open Quickly, Find in Workspace and the outline filter.
import XCTest
@testable import IYAL

final class TextFoldTests: XCTestCase {
    private let zwj = "\u{200D}"
    private let zwnj = "\u{200C}"

    func testJoinersAreIgnored() {
        XCTAssertEqual(TextFold.fold("ஸ்ரீ"), TextFold.fold("ஸ்\(zwj)ரீ"))
        XCTAssertEqual(TextFold.fold("க்ஷ"), TextFold.fold("க்\(zwnj)ஷ"))
        XCTAssertEqual(TextFold.fold("க்\(zwj)\(zwnj)ஷ"), TextFold.fold("க்ஷ"))
        XCTAssertEqual(TextFold.fold(zwj), "")
        XCTAssertEqual(TextFold.fold("a\(zwnj)b"), "ab")
    }

    func testTwoSpellingsOfOneSyllableMatchBothWays() {
        let precomposed = "கொ"            // U+0B95 U+0BCA
        let combined = "கெ\u{0BBE}"        // U+0B95 U+0BC6 U+0BBE
        XCTAssertNotEqual(Array(precomposed.unicodeScalars), Array(combined.unicodeScalars))
        XCTAssertEqual(TextFold.fold(precomposed), TextFold.fold(combined))
        XCTAssertEqual(TextFold.fold("கோ"), TextFold.fold("கே\u{0BBE}"))
        XCTAssertEqual(TextFold.fold("கௌ"), TextFold.fold("கெ\u{0BD7}"))
    }

    func testTamilLettersAndSignsAreNeverStripped() {
        for word in ["தமிழ்", "இயல்", "கொண்டு", "ஸ்ரீ", "பாடம்"] {
            XCTAssertEqual(TextFold.fold(word).unicodeScalars.count, word.precomposedStringWithCanonicalMapping.unicodeScalars.count)
        }
        XCTAssertNotEqual(TextFold.fold("க"), TextFold.fold("கா"))
        XCTAssertNotEqual(TextFold.fold("க"), TextFold.fold("க்"))
    }

    func testLatinStillIgnoresCaseAccentsAndWidth() {
        XCTAssertEqual(TextFold.fold("Café"), "cafe")
        XCTAssertEqual(TextFold.fold("ＡＢＣ"), "abc")
        XCTAssertEqual(TextFold.fold("Résumé\(zwj)"), "resume")
    }

    func testMixedTamilAndLatinFoldsEachPart() {
        XCTAssertEqual(TextFold.fold("Café கொ\(zwj)"), TextFold.fold("cafe கெ\u{0BBE}"))
    }

    func testEmptyAndJoinerOnlyTextFoldToNothing() {
        XCTAssertEqual(TextFold.fold(""), "")
        XCTAssertEqual(TextFold.fold("\(zwj)\(zwnj)"), "")
    }

    func testFoldedMapPointsBackToTheOriginalText() {
        let original = "அ ஸ்\(zwj)ரீ ஆ"
        let folded = TextFold.foldedWithMap(original)
        XCTAssertEqual(folded.text, TextFold.fold(original))
        let needle = TextFold.fold("ஸ்ரீ")
        let r = (folded.text as NSString).range(of: needle)
        XCTAssertNotEqual(r.location, NSNotFound)
        let back = folded.originalRange(forFolded: r)
        XCTAssertEqual((original as NSString).substring(with: back), "ஸ்\(zwj)ரீ")
    }

    func testAJoinerAfterTheHitStaysOutsideAndOneInsideStaysInside() {
        let original = "க்\(zwj)ஷ x"
        let folded = TextFold.foldedWithMap(original)
        let r = (folded.text as NSString).range(of: "க்ஷ")
        let back = folded.originalRange(forFolded: r)
        XCTAssertEqual((original as NSString).substring(with: back), "க்\(zwj)ஷ")
    }

    func testAHitNeverCutsASyllableInHalf() {
        let original = "கெ\u{0BBE}x"   // one user-visible syllable in two code points
        let folded = TextFold.foldedWithMap(original)
        // The folded text is the one-letter spelling; its single unit maps to both original code points.
        let back = folded.originalRange(forFolded: NSRange(location: 0, length: 1))
        XCTAssertEqual(back, NSRange(location: 0, length: 3))
    }

    func testRangesOutsideTheTextAreClampedAndEmptyTextIsSafe() {
        let folded = TextFold.foldedWithMap("abc")
        XCTAssertEqual(folded.originalRange(forFolded: NSRange(location: 1, length: 1)), NSRange(location: 1, length: 1))
        XCTAssertEqual(folded.originalRange(forFolded: NSRange(location: 2, length: 50)), NSRange(location: 2, length: 1))
        XCTAssertEqual(folded.originalRange(forFolded: NSRange(location: 99, length: 1)), NSRange(location: 3, length: 0))
        let empty = TextFold.foldedWithMap("")
        XCTAssertEqual(empty.originalRange(forFolded: NSRange(location: 0, length: 0)), NSRange(location: 0, length: 0))
    }

    func testOpenQuicklyFindsTheSameNameWithAndWithoutJoiners() {
        XCTAssertEqual(QuickOpenMatcher.fold("ஸ்\(zwj)ரீ.md"), QuickOpenMatcher.fold("ஸ்ரீ.md"))
        XCTAssertEqual(QuickOpenMatcher.fold("கொ.md"), QuickOpenMatcher.fold("கெ\u{0BBE}.md"))
    }

    func testFoldingIsFastOnLongText() {
        let line = String(repeating: "தமிழ் கொண்டு Café ", count: 10)
        let text = Array(repeating: line, count: 2000).joined(separator: "\n")
        let start = ProcessInfo.processInfo.systemUptime
        _ = TextFold.fold(text)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 5.0)
    }
}
