// covers: AC-DOC-009
// FR-DOC-002: Return continues lists and quotes, Return on an empty item ends the list, Tab and Shift+Tab indent
// list items. Pure text edits; the editor applies them as ordinary typed changes.
import XCTest
@testable import IYAL

final class ListEditorTests: XCTestCase {
    /// The caret is written ‸, a selection ⟦ ⟧. The result is written the same way.
    private func parse(_ marked: String) -> (text: String, selection: NSRange) {
        var text = ""
        var start = 0, end = 0
        for scalar in marked.unicodeScalars {
            switch scalar {
            case "⟦": start = text.utf16.count
            case "⟧": end = text.utf16.count
            case "‸": start = text.utf16.count; end = start
            default: text.unicodeScalars.append(scalar)
            }
        }
        return (text, NSRange(location: start, length: end - start))
    }

    private func show(_ edit: FormatEdit?, on text: String) -> String? {
        guard let edit else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    private func enter(_ marked: String, lineBreak: String = "\n") -> String? {
        let p = parse(marked)
        return show(ListEditor.returnEdit(in: p.text as NSString, caret: p.selection.location, lineBreak: lineBreak), on: p.text)
    }

    private func tab(_ marked: String, outdent: Bool = false) -> String? {
        let p = parse(marked)
        return show(ListEditor.indentEdit(in: p.text as NSString, selection: p.selection, outdent: outdent), on: p.text)
    }

    // MARK: Return

    func testReturnContinuesABullet() {
        XCTAssertEqual(enter("- one‸"), "- one\n- ‸")
        XCTAssertEqual(enter("* one‸"), "* one\n* ‸")
        XCTAssertEqual(enter("+ one‸"), "+ one\n+ ‸")
        XCTAssertEqual(enter("  - nested‸"), "  - nested\n  - ‸")
    }

    func testReturnInTheMiddleMovesTheRestToTheNewItem() {
        XCTAssertEqual(enter("- one‸ two"), "- one\n- ‸ two")
    }

    func testReturnCountsUpNumbers() {
        XCTAssertEqual(enter("1. a‸"), "1. a\n2. ‸")
        XCTAssertEqual(enter("9) a‸"), "9) a\n10) ‸")
    }

    func testReturnMakesANewEmptyTaskBox() {
        XCTAssertEqual(enter("- [x] done‸"), "- [x] done\n- [ ] ‸")
        XCTAssertEqual(enter("- [ ] todo‸"), "- [ ] todo\n- [ ] ‸")
    }

    func testReturnOnAnEmptyItemEndsTheList() {
        XCTAssertEqual(enter("- one\n- ‸"), "- one\n‸")
        XCTAssertEqual(enter("1. a\n2. ‸"), "1. a\n‸")
        XCTAssertEqual(enter("  - ‸"), "‸")
        XCTAssertEqual(enter("- [ ] ‸"), "‸")
    }

    func testQuoteContinues() {
        XCTAssertEqual(enter("> hi‸"), "> hi\n> ‸")
        XCTAssertEqual(enter("> > deep‸"), "> > deep\n> > ‸")
        XCTAssertEqual(enter("> ‸"), "‸")
        XCTAssertEqual(enter("> - item‸"), "> - item\n> - ‸")
        XCTAssertEqual(enter("> - ‸"), "> ‸")
    }

    func testReturnUsesTheFilesLineEnding() {
        XCTAssertEqual(enter("- a‸", lineBreak: "\r\n"), "- a\r\n- ‸")
        XCTAssertEqual(enter("- a\r\n- ‸", lineBreak: "\r\n"), "- a\r\n‸")
    }

    func testPlainLinesAndOddPlacesGetThePlainBreak() {
        XCTAssertNil(enter("just text‸"))
        XCTAssertNil(enter("‸- one"))            // caret in front of the marker
        XCTAssertNil(enter("-‸ one"))            // caret inside the marker
        XCTAssertNil(enter("-no space‸"))
        XCTAssertNil(enter("---‸"))
        XCTAssertNil(enter("1.no space‸"))
        XCTAssertNil(enter("```\n- in code‸\n```"))
        XCTAssertNil(enter("---\n- front matter‸\n---"))
    }

    func testItemEndingInACodeSpanOrLinkStillContinues() {
        XCTAssertEqual(enter("- use `x`‸"), "- use `x`\n- ‸")
        XCTAssertEqual(enter("- see [a](b)‸"), "- see [a](b)\n- ‸")
    }

    func testTamilTextInAnItem() {
        XCTAssertEqual(enter("- தமிழ்‸"), "- தமிழ்\n- ‸")
    }

    // MARK: Tab

    func testTabIndentsByTheMarkerWidth() {
        XCTAssertEqual(tab("- a‸"), "  - a‸")
        XCTAssertEqual(tab("1. a‸"), "   1. a‸")
        XCTAssertEqual(tab("10. a‸"), "    10. a‸")
        XCTAssertEqual(tab("> - a‸"), ">   - a‸")
    }

    func testOutdentOfAQuotedItemKeepsTheBlankAfterTheQuoteMark() {
        XCTAssertNil(tab("> - a‸", outdent: true))
        XCTAssertEqual(tab(">   - a‸", outdent: true), "> - a‸")
    }

    func testShiftTabOutdents() {
        XCTAssertEqual(tab("  - a‸", outdent: true), "- a‸")
        XCTAssertEqual(tab("     - a‸", outdent: true), "   - a‸")   // one marker width (2) is removed
        XCTAssertNil(tab("- a‸", outdent: true))                      // nothing to remove
    }

    func testTabOverSeveralItemsMovesThemAll() {
        XCTAssertEqual(tab("⟦- a\n- b\n\ntext⟧"), "⟦  - a\n  - b\n\ntext⟧")
        XCTAssertEqual(tab("⟦  - a\n  - b⟧", outdent: true), "⟦- a\n- b⟧")
    }

    func testTabOnAPlainLineIsLeftToTheEditor() {
        XCTAssertNil(tab("text‸"))
        XCTAssertNil(tab("> quote‸"))
        XCTAssertNil(tab("```\n- code‸\n```"))
    }

    func testTabKeepsCRLF() {
        XCTAssertEqual(tab("⟦- a\r\n- b⟧"), "⟦  - a\r\n  - b⟧")
    }

    func testParseSeesTasksAndWidths() {
        let p = ListEditor.parse(Array("  - [x] hi".utf16))
        XCTAssertEqual(p?.leadEnd, 2)
        XCTAssertEqual(p?.task, true)
        XCTAssertEqual(p?.textStart, 8)
        XCTAssertEqual(p?.markerWidth, 2)
        XCTAssertNil(ListEditor.parse(Array("plain".utf16)))
    }

    func testARuleIsNotAListItem() {
        XCTAssertNil(ListEditor.parse(Array("* * *".utf16)))
        XCTAssertNil(ListEditor.parse(Array("- - -".utf16)))
        XCTAssertNil(ListEditor.parse(Array("  *  *  *  ".utf16)))
        XCTAssertNotNil(ListEditor.parse(Array("* * a".utf16)))
        XCTAssertNotNil(ListEditor.parse(Array("- -".utf16)))
        XCTAssertEqual(enter("* * *‸"), nil)
    }

    // MARK: Task boxes

    private func toggle(_ marked: String) -> String? {
        let p = parse(marked)
        return show(ListEditor.taskEdit(in: p.text as NSString, selection: p.selection), on: p.text)
    }

    func testTaskToggleChecksAndClears() {
        XCTAssertEqual(toggle("- [ ] a‸"), "- [x] a‸")
        XCTAssertEqual(toggle("- [x] a‸"), "- [ ] a‸")
        XCTAssertEqual(toggle("- [X] a‸"), "- [ ] a‸")
        XCTAssertEqual(toggle("1. [ ] a‸"), "1. [x] a‸")
    }

    func testTaskToggleGivesAPlainItemABox() {
        XCTAssertEqual(toggle("- a‸"), "- [ ] a‸")
        XCTAssertEqual(toggle("  * தமிழ்‸"), "  * [ ] தமிழ்‸")
    }

    func testTaskToggleOverSeveralItemsAgrees() {
        XCTAssertEqual(toggle("⟦- [ ] a\n- [x] b⟧"), "⟦- [x] a\n- [x] b⟧")
        XCTAssertEqual(toggle("⟦- [x] a\n- [x] b⟧"), "⟦- [ ] a\n- [ ] b⟧")
        XCTAssertEqual(toggle("⟦- [ ] a\n- b\ntext⟧"), "⟦- [x] a\n- [x] b\ntext⟧")
    }

    func testTaskToggleOnPlainTextDoesNothing() {
        XCTAssertNil(toggle("text‸"))
        XCTAssertNil(toggle("> quote‸"))
    }
}
