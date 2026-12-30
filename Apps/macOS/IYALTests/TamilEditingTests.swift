// covers: AC-DOC-003
// covers: AC-DOC-008
// covers: AC-DOC-009
// TAMIL-EDIT-1: the editing helpers treat a Tamil syllable as one unit (Align Table, smart-list Return, Toggle Comment,
// Convert to Table, and the smallest edit). All in UTF-16 offsets; a cut never splits a syllable.
import XCTest
@testable import IYAL

final class TamilEditingTests: XCTestCase {
    private func apply(_ edit: FormatEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    /// True when `offset` (UTF-16) is a character boundary of `text`.
    private func isBoundary(_ offset: Int, in text: String) -> Bool {
        offset == text.utf16.count || text.indices.contains { $0.utf16Offset(in: text) == offset }
    }

    // MARK: Align Table

    func testAlignTablePadsTamilCellsBySyllablesNotCodeUnits() {
        let text = "| பெயர் | வயது |\n| - | - |\n| கொ | 5 |"
        guard let edit = TableFormatter.alignEdit(in: text as NSString, caret: 3) else { return XCTFail("no edit") }
        XCTAssertEqual(apply(edit, to: text), "| பெயர் | வயது |\n| --- | --- |\n| கொ   | 5   |")
    }

    func testTheClustersKshaAndSriCountAsOneSyllable() {
        XCTAssertEqual(TamilText.units("க்ஷ").count, 1)
        XCTAssertEqual(TamilText.units("ஸ்ரீ").count, 1)
        XCTAssertEqual(TamilText.units("க்ஷத்ரியர்").count, 5)   // க்ஷ, த், ரி, ய, ர்
        XCTAssertEqual(TableFormatter.displayWidth("க்ஷ"), 1)
        XCTAssertEqual(TableFormatter.displayWidth("தமிழ்"), 3)
        XCTAssertEqual(TableFormatter.displayWidth("கொ"), 1)
        XCTAssertEqual(TableFormatter.displayWidth("தமிழ் ab"), 6)
    }

    func testLatinAndWideCharactersKeepTheirWidth() {
        XCTAssertEqual(TableFormatter.displayWidth("abc"), 3)
        XCTAssertEqual(TableFormatter.displayWidth("日本"), 4)
    }

    // MARK: Lists

    func testReturnInATamilListItemSplitsAtTheCaretAndKeepsTheText() {
        let text = "- தமிழ் பாடம்"
        let caret = ("- தமிழ்" as NSString).length
        guard let edit = ListEditor.returnEdit(in: text as NSString, caret: caret, lineBreak: "\n") else { return XCTFail("no edit") }
        XCTAssertEqual(apply(edit, to: text), "- தமிழ்\n-  பாடம்")
        XCTAssertEqual(edit.selection.location, caret + "\n- ".utf16.count)
    }

    func testReturnOnANumberedTamilItemContinuesTheNumber() {
        let text = "1. கொடு"
        guard let edit = ListEditor.returnEdit(in: text as NSString, caret: (text as NSString).length, lineBreak: "\n") else { return XCTFail("no edit") }
        XCTAssertEqual(apply(edit, to: text), "1. கொடு\n2. ")
    }

    // MARK: Comments

    func testToggleCommentRoundTripsTamilTextAndNeverSplitsASyllable() {
        let text = "தமிழ் கொடு"
        let selection = NSRange(location: 0, length: 0)
        guard let on = CommentToggler.edit(in: text as NSString, selection: selection) else { return XCTFail("no edit") }
        let commented = apply(on, to: text)
        XCTAssertEqual(commented, "<!-- தமிழ் கொடு -->")
        XCTAssertTrue(isBoundary(on.range.location, in: text))
        XCTAssertTrue(isBoundary(on.range.location + on.range.length, in: text))
        guard let off = CommentToggler.edit(in: commented as NSString, selection: NSRange(location: 0, length: 0)) else { return XCTFail("no edit") }
        XCTAssertEqual(apply(off, to: commented), text)
        XCTAssertTrue(isBoundary(off.range.location, in: commented))
        XCTAssertTrue(isBoundary(off.range.location + off.range.length, in: commented))
    }

    // MARK: Convert to Table

    func testConvertToTableKeepsTamilCellsWhole() {
        let text = "பெயர்\tவயது\nகொ\t5"
        guard let edit = TableConverter.edit(in: text as NSString, selection: NSRange(location: 0, length: (text as NSString).length)) else { return XCTFail("no edit") }
        let out = apply(edit, to: text)
        XCTAssertTrue(out.contains("பெயர்"))
        XCTAssertTrue(out.contains("வயது"))
        XCTAssertTrue(out.contains("கொ"))
        XCTAssertEqual(out.split(separator: "\n").count, 3)
    }

    // MARK: Smallest edit

    func testTheSmallestEditNeverCutsInsideASyllable() {
        let old = "க"
        let edit = FormatEdit(range: NSRange(location: 0, length: 1), replacement: "கா", selection: NSRange(location: 2, length: 0))
        let small = edit.minimized(in: old as NSString)
        XCTAssertEqual(small.range, NSRange(location: 0, length: 1))
        XCTAssertEqual(small.replacement, "கா")
    }

    func testTheSmallestEditStillTrimsWholeUnchangedCharacters() {
        let old = "தமிழ் x"
        let edit = FormatEdit(range: NSRange(location: 0, length: (old as NSString).length), replacement: "தமிழ் yy", selection: NSRange(location: 0, length: 0))
        let small = edit.minimized(in: old as NSString)
        XCTAssertEqual(small.replacement, "yy")
        XCTAssertEqual(small.range, NSRange(location: 6, length: 1))
    }
}
