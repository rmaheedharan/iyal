// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class DocumentTidyTests: XCTestCase {
    private func tidy(_ text: String) -> DocumentTidy { DocumentTidy.tidy(text)! }

    func testACleanFileHasZeroChanges() {
        let clean = "# Title\n\nText\n\n- a\n  - b\n\n```\ncode\n```\n"
        XCTAssertEqual(tidy(clean).changes, 0)
        XCTAssertEqual(tidy(clean).text, clean)
        XCTAssertNil(DocumentTidy.edit(in: clean as NSString))
        XCTAssertEqual(tidy("").changes, 0)
    }

    func testBlankRunsOfThreeOrMoreBecomeOne() {
        let r = tidy("a\n\n\n\nb\n\n\nc\n\n\n\n\nd\n")
        XCTAssertEqual(r.text, "a\n\nb\n\n\nc\n\nd\n")
        XCTAssertEqual(r.blankRuns, 2)
        XCTAssertEqual(r.changes, 2)
        XCTAssertEqual(r.summary, ["2 runs of blank lines made shorter"])
    }

    func testTabsInFrontOfListItemsBecomeSpaces() {
        let r = tidy("- a\n\t- b\n\t\t1. c\n\tplain tab text\n")
        XCTAssertEqual(r.text, "- a\n    - b\n        1. c\n\tplain tab text\n")
        XCTAssertEqual(r.listTabs, 2)
    }

    func testFencesFrontMatterIndentedCodeAndRawHTMLAreNotTouched() {
        let text = "---\ntitle: a\n\n\n\nb: c\n---\n```\nx\n\n\n\ny\n\t- z\n```\n<pre>\na\n\n\n\nb\n</pre>\n<!--\n\n\n\nnote\n-->\n    code\n\n\n\n    more code\n"
        XCTAssertEqual(tidy(text).text, text)
        XCTAssertEqual(tidy(text).changes, 0)
    }

    func testLoneCRBecomesTheBreakTheFileUsesAndCRCRFilesStay() {
        let mixed = "a\r\nb\rc\r\n"
        XCTAssertEqual(tidy(mixed).text, "a\r\nb\r\nc\r\n")
        XCTAssertEqual(tidy(mixed).loneCR, 1)
        XCTAssertEqual(tidy("a\nb\rc\n").text, "a\nb\nc\n")
        XCTAssertEqual(tidy("a\rb\rc\r").changes, 0, "a file that only uses CR is left as it is")
    }

    func testFinalBreakIsNeverAddedOrRemovedAndCRLFSurvivesBlankRuns() {
        XCTAssertEqual(tidy("a\n\n\n\nb").text, "a\n\nb")
        XCTAssertEqual(tidy("a\r\n\r\n\r\n\r\nb\r\n").text, "a\r\n\r\nb\r\n")
        XCTAssertEqual(tidy("no break").text, "no break")
    }

    func testEditCoversTheChangesAndTamilSurvives() {
        let text = "தமிழ்\n\n\n\nவணக்கம்\n"
        let result = DocumentTidy.edit(in: text as NSString)
        XCTAssertEqual(result?.tidy.changes, 1)
        XCTAssertEqual(result.map { (text as NSString).replacingCharacters(in: $0.edit.range, with: $0.edit.replacement) }, "தமிழ்\n\nவணக்கம்\n")
    }

    func testATabAfterSpacesMovesToTheNextTabStopAndKeepsNesting() {
        XCTAssertEqual(tidy("- a\n  \t- b\n").text, "- a\n    - b\n")
        XCTAssertEqual(tidy("- a\n \t- b\n").text, "- a\n    - b\n")
        XCTAssertEqual(tidy("- a\n    \t- b\n").text, "- a\n        - b\n")
    }

    func testItemLikeLinesInIndentedCodeKeepTheirTabs() {
        let code = "Paragraph\n\n\t- not a list item, code\n\t- more code\n"
        XCTAssertEqual(tidy(code).text, code)
        XCTAssertEqual(tidy(code).changes, 0)
        let afterList = "- a\n\n\t- b\n"
        XCTAssertEqual(tidy(afterList).text, "- a\n\n    - b\n", "a list is still open after a blank line")
    }

    func testTooLongTextIsNotTidiedAndIsReportedAsTooLong() {
        let long = String(repeating: "a", count: DocumentStatistics.maxUnits + 1)
        XCTAssertNil(DocumentTidy.tidy(long))
        XCTAssertTrue(DocumentTidy.isTooLong(long as NSString))
        XCTAssertFalse(DocumentTidy.isTooLong("short" as NSString))
    }
}
