// covers: AC-DOC-003
// covers: AC-DOC-008
// covers: AC-DOC-009
// TAMIL-EDIT-1 (FR-DOC-001, FR-DOC-002): the editing helpers treat Tamil text as the user sees it. Align Table pads by
// the number of syllables (characters) on screen (owner answer Q2), and no helper cuts a syllable in half.
import XCTest
@testable import IYAL

final class TamilEditingTests: XCTestCase {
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

    private func apply(_ edit: FormatEdit?, to text: String) -> (text: String, edit: FormatEdit)? {
        guard let edit else { return nil }
        return ((text as NSString).replacingCharacters(in: edit.range, with: edit.replacement), edit)
    }

    /// True when `offset` (UTF-16) is a boundary between two characters the user sees.
    private func isOnSyllableEdge(_ text: String, _ offset: Int) -> Bool {
        var at = 0
        if offset == 0 { return true }
        for ch in text {
            at += ch.utf16.count
            if at == offset { return true }
            if at > offset { return false }
        }
        return false
    }

    private func align(_ marked: String) -> String? {
        let p = parse(marked)
        return apply(TableFormatter.alignEdit(in: p.text as NSString, caret: p.selection.location), to: p.text)?.text
    }

    // MARK: Align Table

    func testAlignPadsBySyllableCountNotCodeUnits() {
        // கொண்டு is 3 characters on screen (6 code points); வணக்கம் is 5 (7 code points).
        let out = align("| கொண்டு | a |\n| - | - |\n| வணக்கம் | bb‸ |")
        XCTAssertEqual(TableFormatter.displayWidth("கொண்டு"), 3)
        XCTAssertEqual(TableFormatter.displayWidth("வணக்கம்"), 5)
        XCTAssertEqual(out, "| கொண்டு   | a   |\n| ----- | --- |\n| வணக்கம் | bb  |")
    }

    func testTwoSpellingsOfASyllableGiveTheSameWidth() {
        XCTAssertEqual(TableFormatter.displayWidth("கொ"), TableFormatter.displayWidth("கெ\u{0BBE}"))
        XCTAssertEqual(TableFormatter.displayWidth("கொ"), 1)
    }

    func testAJoinerInsideTamilTextAddsNoWidth() {
        XCTAssertEqual(TableFormatter.displayWidth("க்\u{200D}ஷ"), TableFormatter.displayWidth("க்ஷ"))
    }

    func testAlignKeepsTamilCellTextUnchanged() {
        let out = align("| தமிழ் | இயல் |\n| - | - |\n| கொ | கெ\u{0BBE}‸ |") ?? ""
        XCTAssertTrue(out.contains("கொ"))
        XCTAssertTrue(out.contains("கெ\u{0BBE}"))
        XCTAssertTrue(out.contains("தமிழ்") && out.contains("இயல்"))
    }

    // MARK: Lists

    func testReturnInATamilListItemKeepsTheTextAndPutsTheCaretInTheNewItem() {
        let p = parse("- தமிழ் பாடம்‸")
        let r = apply(ListEditor.returnEdit(in: p.text as NSString, caret: p.selection.location, lineBreak: "\n"), to: p.text)
        XCTAssertEqual(r?.text, "- தமிழ் பாடம்\n- ")
        XCTAssertEqual(r?.edit.selection.location, (r?.text ?? "").utf16.count)
    }

    func testReturnBetweenTwoSyllablesSplitsOnTheEdge() {
        // The caret is after கொ (a whole syllable): the next item starts with the rest.
        let p = parse("1. கொ‸ண்டு")
        let r = apply(ListEditor.returnEdit(in: p.text as NSString, caret: p.selection.location, lineBreak: "\n"), to: p.text)
        XCTAssertEqual(r?.text, "1. கொ\n2. ண்டு")
    }

    func testReturnOnAnEmptyTamilNumberedItemEndsTheList() {
        let p = parse("1. தமிழ்\n2. ‸")
        let r = apply(ListEditor.returnEdit(in: p.text as NSString, caret: p.selection.location, lineBreak: "\n"), to: p.text)
        XCTAssertNotNil(r)
        XCTAssertTrue(r!.text.hasPrefix("1. தமிழ்"))
        XCTAssertFalse(r!.text.contains("2. 2."))
    }

    func testIndentKeepsTamilItemTextWhole() {
        let p = parse("- தமிழ்‸\n- கொண்டு")
        let r = apply(ListEditor.indentEdit(in: p.text as NSString, selection: p.selection, outdent: false), to: p.text)
        XCTAssertTrue(r?.text.contains("தமிழ்") == true)
        XCTAssertTrue(r?.text.hasSuffix("- கொண்டு") == true)
    }

    // MARK: Comments and tables from text

    func testToggleCommentRoundTripOnTamilText() {
        let original = "தமிழ் பாடம்\nகொண்டு வா"
        let sel = NSRange(location: 0, length: (original as NSString).length)
        let once = apply(CommentToggler.edit(in: original as NSString, selection: sel), to: original)
        XCTAssertNotNil(once)
        XCTAssertTrue(once!.text.contains("<!--"))
        XCTAssertTrue(once!.text.contains("தமிழ் பாடம்"))
        let sel2 = NSRange(location: 0, length: (once!.text as NSString).length)
        let twice = apply(CommentToggler.edit(in: once!.text as NSString, selection: sel2), to: once!.text)
        XCTAssertEqual(twice?.text, original)
    }

    func testToggleCommentSelectionEndsOnTheSameSyllableEdges() {
        let original = "கொண்டு"
        let sel = NSRange(location: 0, length: (original as NSString).length)
        let once = apply(CommentToggler.edit(in: original as NSString, selection: sel), to: original)!
        XCTAssertEqual(once.edit.selection.location + once.edit.selection.length <= (once.text as NSString).length, true)
        XCTAssertTrue(isOnSyllableEdge(once.text, once.edit.selection.location))
        XCTAssertTrue(isOnSyllableEdge(once.text, once.edit.selection.location + once.edit.selection.length))
    }

    func testConvertToTableKeepsTamilCellsWhole() {
        let p = parse("⟦பெயர்\tவயது\nகொடி\t12⟧")
        let r = apply(TableConverter.edit(in: p.text as NSString, selection: p.selection), to: p.text)
        XCTAssertNotNil(r)
        for word in ["பெயர்", "வயது", "கொடி"] { XCTAssertTrue(r!.text.contains(word), word) }
        XCTAssertEqual(r!.text.split(separator: "\n").count, 3)
    }

    func testBigTamilTableAlignsInsideTheTimeBudget() {
        var lines = ["| தமிழ் | இயல் |", "| - | - |"]
        for i in 0..<5000 { lines.append("| கொண்டு \(i) | வணக்கம் |") }
        let text = lines.joined(separator: "\n")
        let start = ProcessInfo.processInfo.systemUptime
        _ = TableFormatter.alignEdit(in: text as NSString, caret: 3)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 5.0)
    }
}
