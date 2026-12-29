// covers: AC-DOC-009
// FR-DOC-002: Format > Align Table lines up the columns of the pipe table at the caret. Pure text edit.
import XCTest
@testable import IYAL

final class TableFormatterTests: XCTestCase {
    /// Caret ‸ in, caret ‸ out (at the end of its row's text); nil when nothing changes.
    private func align(_ marked: String) -> String? {
        let caret = marked.unicodeScalars.firstIndex(of: "‸").map { marked.unicodeScalars[..<$0].reduce(0) { $0 + String($1).utf16.count } } ?? 0
        let text = marked.replacingOccurrences(of: "‸", with: "")
        guard let edit = TableFormatter.alignEdit(in: text as NSString, caret: caret) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        XCTAssertLessThanOrEqual(edit.selection.location, out.length)
        return out.substring(to: edit.selection.location) + "‸" + out.substring(from: edit.selection.location)
    }

    func testAlignsColumnsToTheWidestCell() {
        XCTAssertEqual(align("| a | bbb |\n| - | - |\n| cc | d‸ |"),
                       "| a   | bbb |\n| --- | --- |\n| cc  | d   |‸")
    }

    func testAlreadyAlignedTableChangesNothing() {
        XCTAssertNil(align("| aaa | bbb |\n| --- | --- |\n| c‸   | d   |"))
    }

    func testAlignmentMarksAreKeptAndUsed() {
        XCTAssertEqual(align("| a | b | c |\n|:--|:-:|--:|\n| 1 | 2 | 3‸ |"),
                       "| a   |  b  |   c |\n| :-- | :-: | --: |\n| 1   |  2  |   3 |‸")
    }

    func testRowsWithTooFewCellsGetEmptyCellsAndNothingIsDropped() {
        XCTAssertEqual(align("| a | b |\n| - | - |\n| 1‸ |\n| x | y | z |"),
                       "| a   | b   |     |\n| --- | --- | --- |\n| 1   |     |     |‸\n| x   | y   | z   |")
    }

    func testTablesWithoutOuterPipes() {
        XCTAssertEqual(align("a | b‸\n- | -\n1 | 2"), "| a   | b   |‸\n| --- | --- |\n| 1   | 2   |")
    }

    func testEscapedPipesAndCodeSpansStayInTheirCell() {
        XCTAssertEqual(align("| x | y |\n| - | - |\n| a\\|b | `c|d` |‸"),
                       "| x    | y     |\n| ---- | ----- |\n| a\\|b | `c|d` |‸")
    }

    func testTamilAndWideCharactersCountAsTheyAreSeen() {
        // தமிழ் is 3 characters; 日本 is 2 wide characters (width 4).
        XCTAssertEqual(align("| தமிழ் | 日本 |\n| - | - |\n| a | b‸ |"),
                       "| தமிழ் | 日本 |\n| --- | ---- |\n| a   | b    |‸")
    }

    func testCRLFEndingsStay() {
        XCTAssertEqual(align("| a | bb |\r\n| - | - |\r\n| c | d‸ |"), "| a   | bb  |\r\n| --- | --- |\r\n| c   | d   |‸")
    }

    func testNotATable() {
        XCTAssertNil(align("just text‸"))
        XCTAssertNil(align("a | b‸\nno delimiter row | x"))
        XCTAssertNil(align("| a |‸"))
        XCTAssertNil(align("```\n| a | b |\n| - | - |\n| 1‸ | 2 |\n```"))
    }

    func testOnlyTheTableAtTheCaretIsTouched() {
        XCTAssertEqual(align("intro\n\n| a | b |\n| - | - |\n| cc‸ | d |\n\n| x | y |\n| - | - |\n"),
                       "intro\n\n| a   | b   |\n| --- | --- |\n| cc  | d   |‸\n\n| x | y |\n| - | - |\n")
    }

    // MARK: Insert row

    private func insertRow(_ marked: String, lineBreak: String = "\n") -> String? {
        var text = ""
        var caret = 0
        for scalar in marked.unicodeScalars {
            if scalar == "‸" { caret = text.utf16.count } else { text.unicodeScalars.append(scalar) }
        }
        guard let edit = TableFormatter.insertRowEdit(in: text as NSString, caret: caret, lineBreak: lineBreak) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return out.substring(to: edit.selection.location) + "‸" + out.substring(from: edit.selection.location)
    }

    func testInsertRowGoesUnderTheCaretsRow() {
        XCTAssertEqual(insertRow("| a | b |\n| - | - |\n| 1 | 2‸ |\n| 3 | 4 |"), "| a | b |\n| - | - |\n| 1 | 2 |\n| ‸ |  |\n| 3 | 4 |")
    }

    func testInsertRowFromTheHeaderOrDelimiterGoesUnderTheDelimiter() {
        XCTAssertEqual(insertRow("| a | b |‸\n| - | - |\n| 1 | 2 |"), "| a | b |\n| - | - |\n| ‸ |  |\n| 1 | 2 |")
        XCTAssertEqual(insertRow("| a | b |\n| - | -‸ |\n| 1 | 2 |"), "| a | b |\n| - | - |\n| ‸ |  |\n| 1 | 2 |")
    }

    func testInsertRowUsesTheDelimiterRowsCellCount() {
        XCTAssertEqual(insertRow("| a |\n| - | - |\n| 1‸ |"), "| a |\n| - | - |\n| 1 |\n| ‸ |  |")
    }

    func testInsertRowAtTheEndOfTheFileAndWithCRLF() {
        XCTAssertEqual(insertRow("| a |\n| - |\n| 1‸ |"), "| a |\n| - |\n| 1 |\n| ‸ |")
        XCTAssertEqual(insertRow("| a |\r\n| - |\r\n| 1‸ |", lineBreak: "\r\n"), "| a |\r\n| - |\r\n| 1 |\r\n| ‸ |")
        XCTAssertEqual(insertRow("| a |\r\n| - |\r\n| 1‸ |\r\nafter"), "| a |\r\n| - |\r\n| 1 |\r\n| ‸ |\r\nafter")
    }

    func testInsertRowNotInATableOrInCode() {
        XCTAssertNil(insertRow("plain‸ text"))
        XCTAssertNil(insertRow("```\n| a |‸\n| - |\n```"))
        XCTAssertNil(insertRow("| a | b |‸\n| c | d |"))      // pipes, but no delimiter row: not a table
        XCTAssertNil(insertRow("| a |‸"))
    }

    // MARK: Delete row

    private func deleteRow(_ marked: String) -> String? {
        var text = ""
        var caret = 0
        for scalar in marked.unicodeScalars {
            if scalar == "‸" { caret = text.utf16.count } else { text.unicodeScalars.append(scalar) }
        }
        guard let edit = TableFormatter.deleteRowEdit(in: text as NSString, caret: caret) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return out.substring(to: edit.selection.location) + "‸" + out.substring(from: edit.selection.location)
    }

    func testDeleteRowTakesTheBodyRowAway() {
        XCTAssertEqual(deleteRow("| a |\n| - |\n| 1‸ |\n| 2 |"), "| a |\n| - |\n‸| 2 |")
        XCTAssertEqual(deleteRow("| a |\r\n| - |\r\n| 1‸ |\r\n| 2 |"), "| a |\r\n| - |\r\n‸| 2 |")
    }

    func testDeleteTheLastRowTakesItsBreakToo() {
        XCTAssertEqual(deleteRow("| a |\n| - |\n| 1 |\n| 2‸ |"), "| a |\n| - |\n| 1 |‸")
        XCTAssertEqual(deleteRow("| a |\r\n| - |\r\n| 2‸ |"), "| a |\r\n| - |‸")
    }

    func testDeleteRowKeepsTheHeaderAndDelimiterRows() {
        XCTAssertNil(deleteRow("| a |‸\n| - |\n| 1 |"))
        XCTAssertNil(deleteRow("| a |\n| - |‸\n| 1 |"))
        XCTAssertNil(deleteRow("plain‸"))
        XCTAssertNil(deleteRow("| a | b |\n| c | d‸ |"))
        XCTAssertNil(deleteRow("```\n| a |\n| - |\n| 1‸ |\n```"))
    }
}
