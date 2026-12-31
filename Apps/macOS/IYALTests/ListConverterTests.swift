// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class ListConverterTests: XCTestCase {
    private func run(_ text: String, _ to: ListConversion, selection: NSRange? = nil) -> String? {
        let ns = text as NSString
        let range = selection ?? NSRange(location: 0, length: ns.length)
        guard let edit = ListConverter.edit(in: ns, selection: range, to: to) else { return nil }
        return ns.replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testBulletsToNumbersKeepsTheTextAndCountsFromOne() {
        XCTAssertEqual(run("- a\n- b\n- c\n", .numbers), "1. a\n2. b\n3. c\n")
        XCTAssertEqual(run("* a\n+ b\n", .numbers), "1. a\n2. b\n")
    }

    func testNestedItemsMoveWithTheirParentAndRestartAtOne() {
        let text = "- a\n  - a1\n  - a2\n- b\n  - b1\n"
        XCTAssertEqual(run(text, .numbers), "1. a\n   1. a1\n   2. a2\n2. b\n   1. b1\n")
        XCTAssertEqual(run("1. a\n   1. a1\n2. b\n", .bullets), "- a\n  - a1\n- b\n")
    }

    func testNumbersToBulletsAndTasks() {
        XCTAssertEqual(run("1. a\n2) b\n", .bullets), "- a\n- b\n")
        XCTAssertEqual(run("- a\n- [x] b\n", .tasks), "- [ ] a\n- [x] b\n")
        XCTAssertEqual(run("- [x] a\n- [ ] b\n", .bullets), "- a\n- b\n")
        XCTAssertEqual(run("1. a\n", .tasks), "1. [ ] a\n")
    }

    func testRenumberFixesTheNumbersAndKeepsStartAndDelimiter() {
        XCTAssertEqual(run("1. a\n1. b\n3. c\n", .renumber), "1. a\n2. b\n3. c\n")
        XCTAssertEqual(run("3. a\n3. b\n3) c\n", .renumber), "3. a\n4. b\n5) c\n")
        XCTAssertNil(run("1. a\n2. b\n", .renumber))
        XCTAssertNil(run("- a\n- b\n", .renumber), "bullets have no numbers")
    }

    func testNotAListFencesAndPlainLines() {
        XCTAssertNil(run("just text\n", .numbers))
        XCTAssertNil(run("```\n- a\n- b\n```\n", .numbers))
        XCTAssertEqual(run("- a\n```\n- x\n```\n- b\n", .numbers), "1. a\n```\n- x\n```\n1. b\n", "a fence with no indent ends the list")
        XCTAssertEqual(run("- a\n\ntext\n- b\n", .numbers), "1. a\n\ntext\n1. b\n", "a plain line ends the list")
    }

    func testIndentedTextUnderAnItemMovesAndQuotesAndCRLFStay() {
        XCTAssertEqual(run("- a\n  more\n", .numbers), "1. a\n   more\n")
        XCTAssertEqual(run("> - a\n> - b\n", .numbers), "> 1. a\n> 2. b\n")
        XCTAssertEqual(run("- a\r\n- b\r\n", .numbers), "1. a\r\n2. b\r\n")
    }

    func testOnlyTheSelectedLinesChangeAndTamilAndEmptyItems() {
        let text = "- a\n- b\n- c\n"
        XCTAssertEqual(run(text, .numbers, selection: NSRange(location: 4, length: 3)), "- a\n1. b\n- c\n")
        XCTAssertEqual(run("- தமிழ்\n- வணக்கம்\n", .numbers), "1. தமிழ்\n2. வணக்கம்\n")
        XCTAssertEqual(run("- \n- b\n", .numbers), "1.\n2. b\n")
    }

    func testCaretOnAParentMovesItsChildrenAndFencedBlocks() {
        let text = "- a\n  - a1\n  - a2\n\n  ```\n  code\n  ```\n- b\n"
        XCTAssertEqual(run(text, .numbers, selection: NSRange(location: 1, length: 0)),
                       "1. a\n   - a1\n   - a2\n\n   ```\n   code\n   ```\n- b\n")
    }

    func testAFencedBlockInsideTheSelectionMovesWithItsItem() {
        let text = "- a\n  ```\n  x\n  ```\n- b\n"
        XCTAssertEqual(run(text, .numbers), "1. a\n   ```\n   x\n   ```\n2. b\n")
        let flat = "- a\n```\nx\n```\n- b\n"
        XCTAssertEqual(run(flat, .numbers), "1. a\n```\nx\n```\n1. b\n", "a fence with no indent is not under the item")
    }

    func testTheTailStopsAtTheNextSiblingAndAtPlainText() {
        let text = "- a\n  - a1\n- b\n  - b1\n"
        XCTAssertEqual(run(text, .numbers, selection: NSRange(location: 1, length: 0)), "1. a\n   - a1\n- b\n  - b1\n")
        XCTAssertEqual(run("- a\n  - a1\n\ntext\n", .numbers, selection: NSRange(location: 1, length: 0)), "1. a\n   - a1\n\ntext\n")
    }
}
