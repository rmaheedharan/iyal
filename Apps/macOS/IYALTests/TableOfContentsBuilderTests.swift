// covers: AC-DOC-011
import XCTest
@testable import IYAL

final class TableOfContentsBuilderTests: XCTestCase {
    func testTwoHeadingsWithTheSameTitleGetDifferentAnchors() {
        let text = "# Guide\n## Setup\ntext\n## Setup\n"
        XCTAssertEqual(TableOfContentsBuilder.build(from: text), "- [Setup](#setup)\n- [Setup](#setup-1)\n")
    }

    func testLevelsTwoToFourAreListedAndDeeperOnesAreIndented() {
        let text = "# Title\n## A\n### B\n#### C\n##### D\n## E\n"
        XCTAssertEqual(TableOfContentsBuilder.build(from: text), "- [A](#a)\n  - [B](#b)\n    - [C](#c)\n- [E](#e)\n")
    }

    func testTheShallowestListedLevelIsTheTop() {
        XCTAssertEqual(TableOfContentsBuilder.build(from: "### X\n#### Y\n"), "- [X](#x)\n  - [Y](#y)\n")
    }

    func testHeadingsInCodeFencesAndFrontMatterAreSkipped() {
        let text = "---\ntitle: x\n## not a heading\n---\n## Real\n```\n## Code\n```\n"
        XCTAssertEqual(TableOfContentsBuilder.build(from: text), "- [Real](#real)\n")
    }

    func testNoHeadingsGiveAnEmptyResult() {
        XCTAssertEqual(TableOfContentsBuilder.build(from: ""), "")
        XCTAssertEqual(TableOfContentsBuilder.build(from: "just text\n"), "")
        XCTAssertEqual(TableOfContentsBuilder.build(from: "# Only the title\n"), "")
    }

    func testAnchorsCountEveryHeadingSoTheyMatchThePreview() {
        // The level 1 "Setup" is not listed, but it takes the anchor #setup, so the level 2 one is #setup-1.
        let text = "# Setup\n## Setup\n"
        XCTAssertEqual(TableOfContentsBuilder.build(from: text), "- [Setup](#setup-1)\n")
    }

    func testTitlesArePlainTextAndBracketsCannotBreakTheLink() {
        let text = "## **Bold** and `code`\n## A [link](http://x.y) here\n## Use [x] now\n"
        let result = TableOfContentsBuilder.build(from: text)
        XCTAssertTrue(result.contains("- [Bold and code](#bold-and-code)"), result)
        XCTAssertTrue(result.contains("- [A link here](#a-link-here)"), "the link address is dropped: \(result)")
        XCTAssertTrue(result.contains("- [Use x now](#use-x-now)"), "brackets in a title cannot break the link: \(result)")
    }

    func testTamilTitlesKeepTheirLettersInTheAnchor() {
        XCTAssertEqual(TableOfContentsBuilder.build(from: "## தமிழ் குறிப்பு\n"), "- [தமிழ் குறிப்பு](#தமிழ்-குறிப்பு)\n")
    }

    func testAHeadingWithoutAnyLetterIsListedWithoutALink() {
        XCTAssertEqual(TableOfContentsBuilder.build(from: "## ***\n## Next\n").contains("- [Next](#next)"), true)
        XCTAssertEqual(TableOfContentsBuilder.build(from: "## !!!\n"), "- !!!\n")
    }

    func testAGeneratedAnchorThatIsTakenIsNumberedOn() {
        let text = "## x\n## x\n## x-1\n"
        XCTAssertEqual(TableOfContentsBuilder.build(from: text), "- [x](#x)\n- [x](#x-1)\n- [x-1](#x-1-1)\n")
    }
}
