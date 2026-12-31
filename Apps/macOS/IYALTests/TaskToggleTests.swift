// covers: AC-DOC-003
// covers: AC-PORT-001
import XCTest
@testable import IYAL

final class TaskToggleTests: XCTestCase {
    private func flip(_ source: String, _ index: Int, _ text: String) -> String? {
        TaskToggle.toggle(source, index: index, expectedText: text).map { TaskToggle.applying($0, to: source) }
    }

    func testTicksAnOpenBoxAndChangesOneCharacter() {
        let source = "# Plan\n\n- [ ] milk\n- [x] eggs\n"
        let after = flip(source, 0, "milk")
        XCTAssertEqual(after, "# Plan\n\n- [x] milk\n- [x] eggs\n")
    }

    func testUnticksADoneBox() {
        XCTAssertEqual(flip("- [X] eggs", 0, "eggs"), "- [ ] eggs")
    }

    func testSecondTaskAndNestedAndNumbered() {
        let source = "- [ ] a\n  - [ ] b\n1. [ ] c\n2) [x] d\n"
        XCTAssertEqual(flip(source, 1, "b"), "- [ ] a\n  - [x] b\n1. [ ] c\n2) [x] d\n")
        XCTAssertEqual(flip(source, 3, "d"), "- [ ] a\n  - [ ] b\n1. [ ] c\n2) [ ] d\n")
    }

    func testBoxesInCodeQuotesAndFrontMatterAreNotTouched() {
        let source = "---\ntitle: - [ ] no\n---\n```\n- [ ] code\n```\n~~~\n- [ ] tilde\n~~~\n> - [ ] quoted\n- [ ] real\n"
        XCTAssertEqual(TaskToggle.items(in: source).map(\.text), ["real"])
        XCTAssertEqual(flip(source, 0, "real")?.hasSuffix("- [x] real\n"), true)
    }

    func testNotATaskWithoutSpaceOrWithOtherMark() {
        XCTAssertTrue(TaskToggle.items(in: "- [] a\n- [y] b\n- [x]c\n-[ ] d\n").isEmpty)
    }

    func testCRLFAndTamilTextBeforeTheBox() {
        let source = "தமிழ் வரி\r\n\r\n- [ ] பால் வாங்கு\r\n- [ ] முட்டை\r\n"
        let after = flip(source, 1, "முட்டை")
        XCTAssertEqual(after, "தமிழ் வரி\r\n\r\n- [ ] பால் வாங்கு\r\n- [x] முட்டை\r\n")
        XCTAssertEqual(TaskToggle.toggle(source, index: 0, expectedText: "பால் வாங்கு")?.range.length, 1)
    }

    func testRefusesWhenTheTextIsNotWhatThePreviewShowedOrIndexIsOutside() {
        let source = "- [ ] milk\n"
        XCTAssertNil(TaskToggle.toggle(source, index: 0, expectedText: "bread"))
        XCTAssertNil(TaskToggle.toggle(source, index: 1, expectedText: "milk"))
        XCTAssertNil(TaskToggle.toggle(source, index: -1, expectedText: "milk"))
    }

    func testLongTextOfTheItemWithMoreLinesStillMatches() {
        let source = "- [ ] first\n  more\n"
        XCTAssertNotNil(TaskToggle.toggle(source, index: 0, expectedText: "first more"))
    }

    func testBigDocumentIsQuick() {
        let source = String(repeating: "- [ ] item\n", count: 20_000)
        let start = Date()
        XCTAssertEqual(TaskToggle.items(in: source).count, 20_000)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testAFootnoteMarkInTheItemDoesNotStopTheClick() {
        let source = "- [ ] buy milk[^1] today\n\n[^1]: note\n"
        XCTAssertNotNil(TaskToggle.toggle(source, index: 0, expectedText: "buy milk\u{00B9} today"))
        XCTAssertNil(TaskToggle.toggle(source, index: 0, expectedText: "buy bread\u{00B9} today"))
    }

    func testTwoItemsWithTheSameTextAreToldApartByTheirNumber() {
        let source = "- [ ] same\n- [ ] same\n"
        XCTAssertEqual(flip(source, 1, "same"), "- [ ] same\n- [x] same\n")
        XCTAssertEqual(flip(source, 0, "same"), "- [x] same\n- [ ] same\n")
    }

    func testAnItemThatStartsWithAFootnoteMarkIsStillChecked() {
        let source = "- [ ] [^1] first words\n- [ ] other\n\n[^1]: note\n"
        XCTAssertNotNil(TaskToggle.toggle(source, index: 0, expectedText: "\u{00B9} first words"))
        XCTAssertNil(TaskToggle.toggle(source, index: 0, expectedText: "\u{00B9} different words"))
        XCTAssertEqual(TaskToggle.withoutFootnoteMarks("a[^x y]b[^2]c"), "a[^x y]bc")
    }
}
