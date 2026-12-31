// covers: AC-IO-004
import XCTest
@testable import IYAL

/// R6-15: Markdown as plain text.
final class PlainTextExporterTests: XCTestCase {
    private func plain(_ markdown: String) -> String { PlainTextExporter.text(fromMarkdown: markdown) }

    func testEmphasisIsDroppedAndALinkKeepsItsAddress() {
        XCTAssertEqual(PlainTextExporter.inline("**a** [b](u)"), "a b (u)")
        XCTAssertEqual(PlainTextExporter.inline("*x* _y_ ~~z~~ `c`"), "x y z c")
        XCTAssertEqual(PlainTextExporter.inline("[same](same)"), "same")
        XCTAssertEqual(PlainTextExporter.inline("[t](http://x.org \"a title\")"), "t (http://x.org)")
    }

    func testAnImageGivesItsAltText() {
        XCTAssertEqual(PlainTextExporter.inline("see ![a cat](cat.png) here"), "see a cat here")
        XCTAssertEqual(plain("![a dog](dog.png)\n"), "a dog\n")
    }

    func testSnakeCaseAndEscapesKeepTheirCharacters() {
        XCTAssertEqual(PlainTextExporter.inline("my_var_name"), "my_var_name")
        XCTAssertEqual(PlainTextExporter.inline("2 \\* 3 \\[x\\]"), "2 * 3 [x]")
    }

    func testAutolinksAndCodeWithBackticks() {
        XCTAssertEqual(PlainTextExporter.inline("<https://iyal.example>"), "https://iyal.example")
        XCTAssertEqual(PlainTextExporter.inline("`` a ` b ``"), "a ` b")
    }

    func testBlocksAreSeparatedByOneBlankLine() {
        let out = plain("# Title\n\nFirst **para**.\n\nSecond one.\n")
        XCTAssertEqual(out, "Title\n\nFirst para.\n\nSecond one.\n")
    }

    func testListsKeepTheirMarkersAndTasks() {
        let out = plain("- one\n- [x] two\n  - nested\n\n1. first\n2. second\n")
        XCTAssertTrue(out.contains("- one\n- [x] two\n  - nested"), out)
        XCTAssertTrue(out.contains("1. first\n2. second"), out)
    }

    func testATableRowIsTabSeparated() {
        let out = plain("| a | b |\n|---|---|\n| 1 | **2** |\n")
        XCTAssertEqual(out, "a\tb\n1\t2\n")
    }

    func testACodeFenceKeepsItsTextAndNoMarks() {
        let out = plain("```swift\nlet a = *1*\n```\n")
        XCTAssertEqual(out, "let a = *1*\n")
    }

    func testQuotesAndRulesAndTamilText() {
        let out = plain("> இயல் **எழுத்து**\n\n---\n\nமுடிவு\n")
        XCTAssertEqual(out, "> இயல் எழுத்து\n\n* * *\n\nமுடிவு\n")
    }

    func testAnEmptyDocumentGivesNothing() {
        XCTAssertEqual(plain(""), "")
    }

    func testALoneStarAndASingleTildeStayAsText() {
        XCTAssertEqual(PlainTextExporter.inline("a * b"), "a * b")
        XCTAssertEqual(PlainTextExporter.inline("about ~5 minutes"), "about ~5 minutes")
        XCTAssertEqual(PlainTextExporter.inline("**bold** and ~~gone~~ and *it*"), "bold and gone and it")
    }
}
