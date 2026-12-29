// covers: AC-DOC-007
// FR-EXP-005: the compatibility notice finds what GitHub shows differently, skips code and front matter, reads text only.
import XCTest
@testable import IYAL

final class CompatibilityScannerTests: XCTestCase {
    private func kinds(_ text: String) -> [CompatibilityIssue.Kind] { CompatibilityScanner.issues(in: text).map(\.kind) }

    func testFindsEachConstructWithLineAndOffset() {
        let text = "plain\nsee [[Page|alias]] now\n%% note %%\nuse ==mark== here\n:::note\ninfo\n:::\n## Title {#id .cls}\nword^[inline]\n"
        let issues = CompatibilityScanner.issues(in: text)
        XCTAssertEqual(issues.map(\.kind), [.wikiLink, .obsidianComment, .highlight, .container, .container, .headingAttributes, .inlineFootnote])
        XCTAssertEqual(issues.map(\.line), [2, 3, 4, 5, 7, 8, 9])
        XCTAssertEqual(issues[0].location, 6)       // after "plain\n"
        XCTAssertEqual(issues[0].excerpt, "[[Page|alias]]")
    }

    func testDefinitionListNeedsALineBefore() {
        XCTAssertEqual(kinds("Term\n: Definition"), [.definitionList])
        XCTAssertEqual(kinds(": starts the file"), [])
        XCTAssertEqual(kinds("a\n\n: after a blank line"), [])
    }

    func testCodeFrontMatterAndInlineCodeAreSkipped() {
        XCTAssertEqual(kinds("---\ntitle: [[x]]\n---\ntext"), [])
        XCTAssertEqual(kinds("```\n[[x]] ==y==\n```\n~~~mermaid\n%% c %%\n~~~"), [])
        XCTAssertEqual(kinds("use `[[x]]` and `==y==`"), [])
        XCTAssertEqual(kinds("`code` then [[x]]"), [.wikiLink])
    }

    func testUnsafeHtmlAndPlainHtml() {
        XCTAssertEqual(kinds("<script>x()</script>\n<IFRAME src=a>\n<div>ok</div>\n<details><summary>s</summary></details>"),
                       [.unsafeHTML, .unsafeHTML])
    }

    func testNormalMarkdownGivesNothing() {
        XCTAssertEqual(kinds("# Title\n\n- a == b is text\n- 1 = 2\n\n| a | b |\n|--|--|\n| 1 | 2 |\n\n[link](x) ![i](a.png) [^1]\n\n[^1]: note"), [])
        XCTAssertEqual(kinds("x == y"), [])
    }

    func testCRLFTamilAndLimits() {
        let issues = CompatibilityScanner.issues(in: "வணக்கம்\r\n[[பக்கம்]]\r\n")
        XCTAssertEqual(issues.map(\.line), [2])
        XCTAssertEqual(issues.first?.location, "வணக்கம்\r\n".utf16.count)
        XCTAssertEqual(issues.first?.excerpt, "[[பக்கம்]]")
        XCTAssertTrue(CompatibilityScanner.issues(in: String(repeating: "x", count: CompatibilityScanner.maxUnits + 1)).isEmpty)
        let many = String(repeating: "[[a]]\n", count: CompatibilityScanner.maxIssues + 50)
        XCTAssertEqual(CompatibilityScanner.issues(in: many).count, CompatibilityScanner.maxIssues)
    }

    func testCROnlyLinesAndAfterACodeBlock() {
        // Old Mac line ends (CR alone) split lines; CR LF is one break.
        let issues = CompatibilityScanner.issues(in: "a\r[[x]]\rb\r\n[[y]]")
        XCTAssertEqual(issues.map(\.line), [2, 4])
        XCTAssertEqual(issues.map(\.location), [2, 11])
        // A `: text` line right after a closing fence starts a paragraph; it is not a definition list.
        XCTAssertEqual(kinds("```\ncode\n```\n: not a definition"), [])
        XCTAssertEqual(kinds("Term\n: Definition"), [.definitionList])
    }
}
