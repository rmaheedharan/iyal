// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class FormatClearerTests: XCTestCase {
    private func clear(_ text: String, _ select: NSRange? = nil) -> String {
        let ns = text as NSString
        guard let edit = FormatClearer.edit(in: ns, selection: select ?? NSRange(location: 0, length: ns.length)) else { return text }
        return ns.replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testBoldItalicStrikeAndCodeMarksGo() {
        XCTAssertEqual(clear("a **b** *c* _d_ ~~e~~ `f` __g__"), "a b c d e f g")
    }

    func testALinkBecomesItsText() {
        XCTAssertEqual(clear("see [the **docs**](https://a.b/x_(1)) now"), "see the docs now")
    }

    func testImagesAndFootnotesAndTaskBoxesStay() {
        XCTAssertEqual(clear("![alt](a.png) [^1] **x**"), "![alt](a.png) [^1] x")
        XCTAssertEqual(clear("- [ ] **do** it"), "- [ ] do it")
    }

    func testHeadingAndListMarksStay() {
        XCTAssertEqual(clear("## A **big** title"), "## A big title")
        XCTAssertEqual(clear("* item *one*"), "* item one")
        XCTAssertEqual(clear("1. **first**"), "1. first")
        XCTAssertEqual(clear("> *quoted*"), "> quoted")
    }

    func testEscapedMarksSnakeCaseAndLoneStarsStay() {
        XCTAssertEqual(clear("\\*not bold\\* and snake_case_name and 2 * 3"), "\\*not bold\\* and snake_case_name and 2 * 3")
    }

    func testCodeIsKeptWithoutItsMarksAndNotCleanedInside() {
        XCTAssertEqual(clear("run `a **b** c`"), "run a **b** c")
        XCTAssertEqual(clear("run ``a ` b``"), "run a ` b")
    }

    func testFencedCodeAndFrontMatterAreLeftAlone() {
        let text = "---\ntitle: **x**\n---\n```\n**keep**\n```\n**go**\n"
        XCTAssertEqual(clear(text), "---\ntitle: **x**\n---\n```\n**keep**\n```\ngo\n")
    }

    func testOnlyTheSelectedLinesChangeAndTamilStaysWhole() {
        let text = "**a**\n**தமிழ்** *குறிப்பு*\n**c**"
        let second = (text as NSString).range(of: "**தமிழ்**")
        XCTAssertEqual(clear(text, NSRange(location: second.location, length: 2)), "**a**\nதமிழ் குறிப்பு\n**c**")
    }

    func testNothingToClearGivesNoEdit() {
        XCTAssertNil(FormatClearer.edit(in: "plain text\n" as NSString, selection: NSRange(location: 0, length: 5)))
        XCTAssertNil(FormatClearer.edit(in: "x" as NSString, selection: NSRange(location: 5, length: 0)))
    }

    func testMathIsLeftAlone() {
        XCTAssertEqual(clear("**a** $x_{i}$ and $a*b*c$ **b**"), "a $x_{i}$ and $a*b*c$ b")
        let block = "$$\nx_{i} * y_{j}\n**not bold**\n$$\n**go**\n"
        XCTAssertEqual(clear(block), "$$\nx_{i} * y_{j}\n**not bold**\n$$\ngo\n")
    }

    func testALoneStarBetweenNumbersStays() {
        XCTAssertEqual(clear("2*3"), "2*3")
        XCTAssertEqual(clear("compute 2*3 and 4 * 5"), "compute 2*3 and 4 * 5")
        XCTAssertEqual(clear("a * b and *c*"), "a * b and c")
    }

    func testAnUnclosedMarkIsLeftAsTyped() {
        XCTAssertEqual(clear("a `b and [c](d"), "a `b and [c](d")
    }
}
