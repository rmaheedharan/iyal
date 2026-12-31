// covers: AC-DOC-009
// FR-DOC-002: Move Line Up and Down, Duplicate Line, Delete Line. Pure text edits that keep line endings.
import XCTest
@testable import IYAL

final class LineEditorTests: XCTestCase {
    private func run(_ command: LineCommand, _ marked: String, lineBreak: String = "\n") -> String? {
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
        guard let edit = LineEditor.edit(command, in: text as NSString, selection: NSRange(location: start, length: end - start),
                                         lineBreak: lineBreak) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        XCTAssertLessThanOrEqual(edit.selection.location + edit.selection.length, out.length)
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    func testMoveDownSwapsWithTheNextLineAndKeepsTheCaret() {
        XCTAssertEqual(run(.moveDown, "a‸a\nbb\ncc"), "bb\na‸a\ncc")
    }

    func testMoveUpSwapsWithThePreviousLine() {
        XCTAssertEqual(run(.moveUp, "aa\nb‸b\ncc"), "b‸b\naa\ncc")
    }

    func testMovingTheFirstLineUpOrTheLastLineDownDoesNothing() {
        XCTAssertNil(run(.moveUp, "a‸a\nbb"))
        XCTAssertNil(run(.moveDown, "aa\nb‸b"))
    }

    func testTheEndOfTheFileKeepsItsOwnState() {
        // The last line has no ending: it still has none after the move.
        XCTAssertEqual(run(.moveDown, "a‸a\nbb"), "bb\na‸a")
        XCTAssertEqual(run(.moveUp, "aa\nb‸b"), "b‸b\naa")
    }

    func testSeveralLinesMoveTogether() {
        XCTAssertEqual(run(.moveDown, "⟦a\nb⟧\nc\nd"), "c\n⟦a\nb⟧\nd")
        XCTAssertEqual(run(.moveUp, "a\n⟦b\nc⟧\nd"), "⟦b\nc⟧\na\nd")
    }

    func testCRLFLinesKeepTheirEndings() {
        XCTAssertEqual(run(.moveDown, "a‸a\r\nbb\r\ncc"), "bb\r\na‸a\r\ncc")
        XCTAssertEqual(run(.duplicate, "a‸a\r\nbb", lineBreak: "\r\n"), "aa\r\na‸a\r\nbb")
    }

    func testDuplicateCopiesBelowAndMovesTheCaretToTheCopy() {
        XCTAssertEqual(run(.duplicate, "a‸a\nbb"), "aa\na‸a\nbb")
        XCTAssertEqual(run(.duplicate, "⟦a\nb⟧\nc"), "a\nb\n⟦a\nb⟧\nc")
    }

    func testCRLFFileLastLineWithoutEndingDuplicatesExactly() {
        XCTAssertEqual(run(.duplicate, "aa\r\nb‸b", lineBreak: "\r\n"), "aa\r\nbb\r\nb‸b")
        XCTAssertEqual(run(.duplicate, "‸x", lineBreak: "\r\n"), "x\r\n‸x")
    }

    func testDuplicatingTheLastLineWithoutEndingAddsOnlyTheBreakBetween() {
        XCTAssertEqual(run(.duplicate, "aa\nb‸b"), "aa\nbb\nb‸b")
        XCTAssertEqual(run(.duplicate, "‸"), "\n‸")
    }

    func testDeleteRemovesTheWholeLines() {
        XCTAssertEqual(run(.delete, "a\nb‸b\nc"), "a\n‸c")
        XCTAssertEqual(run(.delete, "⟦a\nb⟧\nc"), "‸c")
        XCTAssertEqual(run(.delete, "a\nb‸b"), "a‸")      // the last line: the break in front of it goes too
        XCTAssertEqual(run(.delete, "‸only"), "‸")
        XCTAssertEqual(run(.delete, "a\r\nb‸b"), "a‸")
    }

    func testTamilAndEmojiLines() {
        XCTAssertEqual(run(.moveDown, "த‸மிழ்\n😀\nz"), "😀\nத‸மிழ்\nz")
    }

    func testBadSelectionDoesNothing() {
        XCTAssertNil(LineEditor.edit(.delete, in: "ab" as NSString, selection: NSRange(location: 5, length: 0), lineBreak: "\n"))
    }

    func testSortOrdersTheSelectedLines() {
        XCTAssertEqual(run(.sort, "⟦pear\nApple\nfig⟧"), "⟦Apple\nfig\npear⟧")
        XCTAssertEqual(run(.sort, "x\n⟦b\na\n⟧y"), "x\n⟦a\nb⟧\ny")
        XCTAssertEqual(run(.sort, "⟦b\r\na\r\nc⟧"), "⟦a\r\nb\r\nc⟧")   // the last line keeps having no ending
    }

    func testSortDoesNothingForOneLineOrSortedLines() {
        XCTAssertNil(run(.sort, "‸only"))
        XCTAssertNil(run(.sort, "⟦a\nb\nc⟧"))
    }

    func testJoinMakesOneLineWithOneSpace() {
        XCTAssertEqual(run(.join, "a  ‸\n   b\nc"), "a‸ b\nc")
        XCTAssertEqual(run(.join, "⟦a\nb\nc⟧\nd"), "a‸ b c\nd")
        XCTAssertEqual(run(.join, "a‸\n\nb"), "a‸\nb")                     // an empty line joins in without a space
        XCTAssertEqual(run(.join, "a‸\r\nb", lineBreak: "\r\n"), "a‸ b")
        XCTAssertNil(run(.join, "last‸"))
    }

    func testJoinDropsTheListMarkerOfTheJoinedLine() {
        XCTAssertEqual(run(.join, "- a‸\n- b"), "- a‸ b")
        XCTAssertEqual(run(.join, "1. a‸\n2. b"), "1. a‸ b")
        XCTAssertEqual(run(.join, "- [ ] a‸\n- [x] b"), "- [ ] a‸ b")
        XCTAssertEqual(run(.join, "> a‸\n> b"), "> a‸ b")
        XCTAssertEqual(run(.join, "⟦- a\n- b\n- c⟧"), "- a‸ b c")
        XCTAssertEqual(run(.join, "- ‸\n- b"), "-‸ - b")        // an empty first item: the marker of the second line stays
        XCTAssertEqual(run(.join, "‸\n- b"), "‸- b")
    }

    func testReverseTurnsTheSelectedLinesAround() {
        XCTAssertEqual(run(.reverse, "⟦a\nb\nc⟧"), "⟦c\nb\na⟧")
        XCTAssertEqual(run(.reverse, "x\n⟦a\nb\n⟧y"), "x\n⟦b\na⟧\ny")
        XCTAssertEqual(run(.reverse, "⟦a\r\nb\r\nc⟧"), "⟦c\r\nb\r\na⟧")   // the last line keeps having no ending
    }

    func testReverseDoesNothingForOneLineOrIdenticalLines() {
        XCTAssertNil(run(.reverse, "‸only"))
        XCTAssertNil(run(.reverse, "⟦a\na⟧"))
    }

    func testRemoveDuplicatesKeepsTheFirstAndLeavesBlankLines() {
        XCTAssertEqual(run(.removeDuplicates, "⟦a\nb\na\n\nb\n\nc⟧"), "⟦a\nb\n\n\nc⟧")
        XCTAssertEqual(run(.removeDuplicates, "⟦a\na⟧"), "⟦a⟧")
        XCTAssertEqual(run(.removeDuplicates, "⟦a\r\nb\r\nb⟧"), "⟦a\r\nb⟧")
    }

    func testRemoveDuplicatesNeedsASecondCopyAndComparesTamilBothWays() {
        XCTAssertNil(run(.removeDuplicates, "⟦a\nA\nb⟧"))   // case matters
        XCTAssertNil(run(.removeDuplicates, "‸only"))
        XCTAssertEqual(run(.removeDuplicates, "⟦\u{0BCA}\n\u{0BC6}\u{0BBE}\nx⟧"), "⟦\u{0BCA}\nx⟧")
    }

    func testSortDescendingUsesNaturalOrderBackwards() {
        XCTAssertEqual(run(.sortDescending, "⟦a2\na10\nb\n⟧"), "⟦b\na10\na2⟧\n")
        XCTAssertNil(run(.sortDescending, "⟦b\na10\na2⟧"), "already in order")
        XCTAssertNil(run(.sortDescending, "‸one"))
    }

    func testTrimTrailingSpacesKeepsHardBreaksAndSkipsFences() {
        XCTAssertEqual(run(.trimTrailingSpaces, "⟦a \nb\t\nc   \nd  ⟧"), "⟦a\nb\nc  \nd⟧")
        XCTAssertEqual(run(.trimTrailingSpaces, "⟦   \nx⟧"), "⟦\nx⟧")
        XCTAssertNil(run(.trimTrailingSpaces, "⟦a\nb⟧"))
        XCTAssertNil(run(.trimTrailingSpaces, "⟦```\ncode   \n```⟧"), "fenced code is not touched")
        XCTAssertEqual(run(.trimTrailingSpaces, "‸caret line  \u{20}\nnext"), "⟦caret line  ⟧\nnext")
    }
}
