// covers: AC-DOC-009
// covers: AC-DOC-011
import XCTest
@testable import IYAL

final class TableOfContentsInserterTests: XCTestCase {
    private func insert(_ text: String, at location: Int, length: Int = 0) -> String? {
        let ns = text as NSString
        guard let edit = TableOfContentsInserter.edit(in: ns, selection: NSRange(location: location, length: length)) else { return nil }
        return ns.replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testTheListIsTypedAtTheCaretOnItsOwnLines() {
        let text = "\n## One\n\n### Two\n"
        XCTAssertEqual(insert(text, at: 0), "- [One](#one)\n  - [Two](#two)\n\n## One\n\n### Two\n")
    }

    func testAMidLineCaretStartsANewLine() {
        let text = "x\n## One\n"
        XCTAssertEqual(insert(text, at: 1), "x\n- [One](#one)\n\n## One\n")
    }

    func testASelectionIsReplacedAndTheCaretEndsAfterTheList() {
        let text = "PLACEHOLDER\n## One\n"
        let ns = text as NSString
        let edit = TableOfContentsInserter.edit(in: ns, selection: NSRange(location: 0, length: 11))!
        XCTAssertEqual(ns.replacingCharacters(in: edit.range, with: edit.replacement), "- [One](#one)\n\n## One\n")
        XCTAssertEqual(edit.selection.length, 0)
        XCTAssertEqual(edit.selection.location, ("- [One](#one)\n" as NSString).length)
    }

    func testNoHeadingsGivesNoEdit() {
        XCTAssertNil(insert("just text\n", at: 0))
        XCTAssertNil(insert("# Only level one\n", at: 0))
    }

    func testCodeHeadingsAreSkippedAndRepeatsAreNumbered() {
        let text = "```\n## not\n```\n## A\n## A\n"
        XCTAssertEqual(insert(text, at: 0), "- [A](#a)\n- [A](#a-1)\n\n```\n## not\n```\n## A\n## A\n")
    }

    func testAtTheTopOfAFileTheListGoesAfterTheFrontMatter() {
        let text = "---\ntitle: x\n---\n## A\n"
        XCTAssertEqual(insert(text, at: 0), "---\ntitle: x\n---\n- [A](#a)\n\n## A\n")
        XCTAssertEqual(insert(text, at: 5), "---\ntitle: x\n---\n- [A](#a)\n\n## A\n", "a caret inside the front matter too")
        XCTAssertEqual(TableOfContentsInserter.frontMatterEnd("---\nunclosed\n## A\n" as NSString), 0)
        XCTAssertEqual(TableOfContentsInserter.frontMatterEnd("text\n---\n" as NSString), 0)
    }

    func testALineRightAfterTheCaretIsSeparatedByABlankLine() {
        XCTAssertEqual(insert("text\n## A\n", at: 0), "- [A](#a)\n\ntext\n## A\n")
        XCTAssertEqual(insert("## A\n", at: 5), "## A\n- [A](#a)\n", "at the end nothing is added")
    }

    func testTamilHeadingStaysWhole() {
        let result = insert("## தமிழ்\n", at: 0) ?? ""
        XCTAssertTrue(result.hasPrefix("- [தமிழ்](#"), result)
    }

    func testABadSelectionGivesNoEdit() {
        XCTAssertNil(TableOfContentsInserter.edit(in: "## A\n" as NSString, selection: NSRange(location: 99, length: 0)))
    }
}
