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

    func testCodeAndFrontMatterHeadingsAreSkippedAndRepeatsAreNumbered() {
        let text = "---\ntitle: x\n---\n```\n## not\n```\n## A\n## A\n"
        let result = insert(text, at: 0)
        XCTAssertEqual(result?.hasPrefix("- [A](#a)\n- [A](#a-1)\n---\n"), true)
    }

    func testTamilHeadingStaysWhole() {
        let result = insert("## தமிழ்\n", at: 0) ?? ""
        XCTAssertTrue(result.hasPrefix("- [தமிழ்](#"), result)
    }

    func testABadSelectionGivesNoEdit() {
        XCTAssertNil(TableOfContentsInserter.edit(in: "## A\n" as NSString, selection: NSRange(location: 99, length: 0)))
    }
}
