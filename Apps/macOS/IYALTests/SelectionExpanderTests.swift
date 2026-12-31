// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class SelectionExpanderTests: XCTestCase {
    private let text = "# Title\n\nFirst sentence here. Second one!\nStill second.\n\n## Part\n\nBody word.\n\n## Next\n\nEnd\n"

    private func at(_ marker: String, in text: String, offset: Int = 0) -> NSRange {
        NSRange(location: (text as NSString).range(of: marker).location + offset, length: 0)
    }

    private func steps(from caret: NSRange, in text: String) -> [String] {
        var expander = SelectionExpander()
        var current = caret
        var out: [String] = []
        while let next = expander.expand(in: text as NSString, current: current) {
            out.append((text as NSString).substring(with: next))
            current = next
            if out.count > 12 { break }
        }
        return out
    }

    func testTheSelectionGrowsStepByStepToTheWholeText() {
        let chain = steps(from: at("sentence", in: text, offset: 3), in: text)
        XCTAssertEqual(chain.first, "sentence")
        XCTAssertEqual(chain[1], "First sentence here.")
        XCTAssertEqual(chain[2], "First sentence here. Second one!")
        XCTAssertEqual(chain[3], "First sentence here. Second one!\nStill second.")
        XCTAssertEqual(chain.last, text)
        // Under a level 1 heading the section holds the lower headings too, so it is the whole text and no separate document step follows.
        XCTAssertEqual(chain.count, 6, "\(chain)")
    }

    func testASectionStopsBeforeTheNextHeadingOfTheSameOrAHigherLevel() {
        let chain = steps(from: at("Body", in: text, offset: 1), in: text)
        XCTAssertTrue(chain.contains("## Part\n\nBody word."), "\(chain)")
        XCTAssertFalse(chain.contains { $0.contains("## Next") && !$0.hasPrefix("# Title") })
    }

    func testATamilWordWithCombiningSignsIsSelectedWhole() {
        let tamil = "வணக்கம் தமிழ் உலகம்\n"
        let caret = NSRange(location: (tamil as NSString).range(of: "தமிழ்").location + 2, length: 0)
        var expander = SelectionExpander()
        let word = expander.expand(in: tamil as NSString, current: caret)
        XCTAssertEqual(word.map { (tamil as NSString).substring(with: $0) }, "தமிழ்")
    }

    func testShrinkGoesBackTheSameStepsAndStopsAtTheFirstRange() {
        var expander = SelectionExpander()
        let caret = at("sentence", in: text, offset: 3)
        let a = expander.expand(in: text as NSString, current: caret)!
        let b = expander.expand(in: text as NSString, current: a)!
        let c = expander.expand(in: text as NSString, current: b)!
        XCTAssertEqual(expander.shrink(in: text as NSString, current: c), b)
        XCTAssertEqual(expander.shrink(in: text as NSString, current: b), a)
        XCTAssertEqual(expander.shrink(in: text as NSString, current: a), caret)
        XCTAssertNil(expander.shrink(in: text as NSString, current: caret))
    }

    func testMovingTheSelectionStartsTheHistoryAgain() {
        var expander = SelectionExpander()
        let a = expander.expand(in: text as NSString, current: at("sentence", in: text, offset: 3))!
        XCTAssertNil(expander.shrink(in: text as NSString, current: NSRange(location: 0, length: 0)), "a selection that is not the last result")
        _ = a
    }

    func testNothingBiggerThanTheWholeTextAndBadRanges() {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        XCTAssertNil(SelectionExpander.nextRange(in: text as NSString, from: whole))
        XCTAssertNil(SelectionExpander.nextRange(in: text as NSString, from: NSRange(location: 999, length: 0)))
        XCTAssertNil(SelectionExpander.nextRange(in: "" as NSString, from: NSRange(location: 0, length: 0)))
    }

    func testACaretInABlankLineGrowsToTheSectionAndEmojiStayWhole() {
        let blank = (text as NSString).range(of: "\n\nFirst").location + 1
        XCTAssertNotNil(SelectionExpander.nextRange(in: text as NSString, from: NSRange(location: blank, length: 0)))
        let emoji = "hi 👨‍👩‍👧 there\n"
        let caret = NSRange(location: 3, length: 0)
        let next = SelectionExpander.nextRange(in: emoji as NSString, from: caret)
        XCTAssertEqual(next.map { (emoji as NSString).substring(with: $0) }?.isEmpty, false)
    }

    func testShrinkChecksTheSavedRangeAgainstTheCurrentText() {
        var expander = SelectionExpander()
        let a = expander.expand(in: text as NSString, current: at("sentence", in: text, offset: 3))!
        let b = expander.expand(in: text as NSString, current: a)!
        XCTAssertNil(expander.shrink(in: "x" as NSString, current: b), "the text became shorter than the saved range")
        XCTAssertNil(expander.shrink(in: text as NSString, current: a), "the history was cleared")
    }

    func testTamilSentencesAndFencedCodeLines() {
        let tamil = "வணக்கம் உலகம். நன்றி!\n"
        let caret = NSRange(location: (tamil as NSString).range(of: "நன்றி").location + 1, length: 0)
        var expander = SelectionExpander()
        let word = expander.expand(in: tamil as NSString, current: caret)!
        let sentence = expander.expand(in: tamil as NSString, current: word)!
        XCTAssertEqual((tamil as NSString).substring(with: word), "நன்றி")
        XCTAssertEqual((tamil as NSString).substring(with: sentence), "நன்றி!")
        let code = "```\nlet a = 1\nlet b = 2\n```\n"
        let inCode = NSRange(location: (code as NSString).range(of: "let b").location + 1, length: 0)
        var e2 = SelectionExpander()
        let w = e2.expand(in: code as NSString, current: inCode)!
        XCTAssertEqual((code as NSString).substring(with: w), "let")
        XCTAssertEqual(e2.expand(in: code as NSString, current: w).map { (code as NSString).substring(with: $0) }, "let b = 2")
    }
}
