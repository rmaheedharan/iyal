// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class ReadingTimeTests: XCTestCase {
    func testNoWordsGivesLessThanOneMinute() {
        XCTAssertEqual(ReadingTime.measure("")?.summary, "Less than 1 min read")
        XCTAssertEqual(ReadingTime.measure("---\n\n# \n")?.summary, "Less than 1 min read")
        XCTAssertEqual(ReadingTime.measure("")?.words, 0)
    }

    func testTwentyWordsIsOneMinuteAndTimeRoundsUp() {
        let twenty = Array(repeating: "word", count: 20).joined(separator: " ")
        XCTAssertEqual(ReadingTime.measure(twenty)?.summary, "About 1 min read")
        let long = Array(repeating: "word", count: 401).joined(separator: " ")
        XCTAssertEqual(ReadingTime.measure(long)?.minutes, 3)
        XCTAssertEqual(ReadingTime.measure(Array(repeating: "w", count: 200).joined(separator: " "))?.minutes, 1)
    }

    func testFrontMatterAndFencesAreNotProse() {
        let text = "---\ntitle: a b c\n---\nHello world.\n\n```\ncode code code\n```\nAgain here!\n"
        let r = ReadingTime.measure(text)
        XCTAssertEqual(r?.words, 4)
        XCTAssertEqual(r?.paragraphs, 2)
        XCTAssertEqual(r?.sentences, 2)
    }

    func testSentencesParagraphsAndNumbers() {
        let r = ReadingTime.measure("It costs 3.5 dollars. Really? Yes!\nSecond line\n\nA new paragraph")
        XCTAssertEqual(r?.sentences, 3 + 1, "three end marks, and one more for the last paragraph that has none")
    }

    func testTamilWordsAndCharacters() {
        let r = ReadingTime.measure("வணக்கம் உலகம்.\n")
        XCTAssertEqual(r?.words, 2)
        XCTAssertEqual(r?.sentences, 1)
        XCTAssertEqual(r?.characters, "வணக்கம் உலகம்.".count)
    }
}
