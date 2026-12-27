// covers: AC-DOC-007
// PREVIEW-4: the word and character count reads prose only, and never changes the text.
import XCTest
@testable import IYAL

final class DocumentStatisticsTests: XCTestCase {
    private func words(_ text: String) -> Int { DocumentStatistics.of(text).words }

    func testCountsWordsAndSkipsMarkdownMarks() {
        XCTAssertEqual(words("# Title here\n\n- one two\n- [x] three\n1. four\n> five six\n"), 8)
        XCTAssertEqual(words("a [link text](https://example.com/a_b) and ![alt words](img/a.png)"), 6)
        XCTAssertEqual(words(""), 0)
        XCTAssertEqual(words("   \n\n"), 0)
    }

    func testARuleIsNotFrontMatter() {
        // No closing line: a rule at the top hides nothing.
        XCTAssertEqual(words("---\nreal words here"), 3)
        // A later rule does not hide the text between when it is not key/value text.
        XCTAssertEqual(words("---\nJust a sentence\n---\nmore"), 4)
        XCTAssertEqual(words("---\ntitle: a b\n---\nreal words"), 2)
    }

    func testSkipsFrontMatterCodeAndComments() {
        XCTAssertEqual(words("---\ntitle: a b c\n---\nreal words"), 2)
        XCTAssertEqual(words("before\n```swift\nlet a = 1\n```\n~~~mermaid\nA-->B\n~~~\nafter"), 2)
        XCTAssertEqual(words("a <!-- hidden words --> b\n<!--\nmore hidden\n-->\nc"), 3)
        // An unclosed fence leaves out the rest.
        XCTAssertEqual(words("one\n```\ntwo three"), 1)
    }

    func testTamilAccentsEmojiAndLineEndings() {
        XCTAssertEqual(words("வணக்கம் உலகம்"), 2)   // two words; the vowel signs do not split them
        XCTAssertEqual(words("café naïve 😀 ok"), 3)
        XCTAssertEqual(words("a b\r\nc d\re f"), 6)
        XCTAssertEqual(DocumentStatistics.of("வணக்கம்").characters, "வணக்கம்".count)   // characters as a reader sees them (clusters)
    }

    func testReadingTimeAndLimit() {
        XCTAssertEqual(DocumentStatistics(words: 0, characters: 0).readingMinutes, 0)
        XCTAssertEqual(DocumentStatistics(words: 1, characters: 1).readingMinutes, 1)
        XCTAssertEqual(DocumentStatistics(words: 200, characters: 1).readingMinutes, 1)
        XCTAssertEqual(DocumentStatistics(words: 201, characters: 1).readingMinutes, 2)
        XCTAssertEqual(DocumentStatistics.of(String(repeating: "x", count: DocumentStatistics.maxUnits + 1)).words, 0)
    }
}
