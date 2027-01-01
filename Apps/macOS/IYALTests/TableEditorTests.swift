// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class TableEditorTests: XCTestCase {
    private func apply(_ edit: FormatEdit?, to text: String) -> String? {
        guard let edit else { return nil }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func caret(_ text: String, in marker: String, offset: Int = 0) -> Int {
        (text as NSString).range(of: marker).location + offset
    }

    private let table = "| Name | Qty |\n| --- | ---: |\n| pear | 10 |\n| apple | 2 |\n| fig | 33 |\n"

    func testSortAscendingByTheCaretsColumnUsingNumbers() {
        let c = caret(table, in: "10")
        let out = apply(TableEditor.sortEdit(in: table as NSString, caret: c, descending: false), to: table)
        XCTAssertEqual(out, "| Name  | Qty |\n| ----- | --: |\n| apple |   2 |\n| pear  |  10 |\n| fig   |  33 |\n")
    }

    func testSortDescendingAndTextColumnAndStable() {
        let c = caret(table, in: "pear")
        let down = apply(TableEditor.sortEdit(in: table as NSString, caret: c, descending: true), to: table)
        XCTAssertEqual(down?.components(separatedBy: "\n").dropFirst(2).prefix(3).map { $0.prefix(7) }.joined(), "| pear || fig  || apple".replacingOccurrences(of: "||", with: "|"))
        let same = "| A | B |\n| - | - |\n| x | 1 |\n| x | 2 |\n"
        XCTAssertNil(TableEditor.sortEdit(in: same as NSString, caret: caret(same, in: "x"), descending: false), "equal keys keep their order")
    }

    func testSortDoesNothingWhenAlreadySortedOrNoBodyRows() {
        let sorted = "| A |\n| - |\n| a |\n| b |\n"
        XCTAssertNil(TableEditor.sortEdit(in: sorted as NSString, caret: caret(sorted, in: "a"), descending: false))
        let none = "| A |\n| - |\n"
        XCTAssertNil(TableEditor.sortEdit(in: none as NSString, caret: 2, descending: false))
    }

    func testInsertColumnRightOfTheCaretsColumn() {
        let c = caret(table, in: "Name", offset: 1)
        let out = apply(TableEditor.insertColumnEdit(in: table as NSString, caret: c), to: table)
        XCTAssertEqual(out, "| Name  |     | Qty |\n| ----- | --- | --: |\n| pear  |     |  10 |\n| apple |     |   2 |\n| fig   |     |  33 |\n")
    }

    func testDeleteColumnAndLastColumnStays() {
        let c = caret(table, in: "Qty")
        let out = apply(TableEditor.deleteColumnEdit(in: table as NSString, caret: c), to: table)
        XCTAssertEqual(out, "| Name  |\n| ----- |\n| pear  |\n| apple |\n| fig   |\n")
        let one = "| A |\n| - |\n| x |\n"
        XCTAssertNil(TableEditor.deleteColumnEdit(in: one as NSString, caret: 2))
    }

    func testNotATableCodeAndLastLineWithoutBreak() {
        let plain = "hello | world\n"
        XCTAssertNil(TableEditor.sortEdit(in: plain as NSString, caret: 2, descending: false))
        let code = "```\n| A |\n| - |\n| b |\n| a |\n```\n"
        XCTAssertNil(TableEditor.sortEdit(in: code as NSString, caret: caret(code, in: "| b"), descending: false))
        let tail = "| A |\n| - |\n| b |\n| a |"
        let out = apply(TableEditor.sortEdit(in: tail as NSString, caret: caret(tail, in: "| b"), descending: false), to: tail)
        XCTAssertEqual(out, "| A   |\n| --- |\n| a   |\n| b   |")
    }

    func testEscapedPipesAndCodeSpansStayInOneCell() {
        let text = "| A | B |\n| - | - |\n| `x|y` | 2 |\n| a\\|b | 1 |\n"
        let c = caret(text, in: "2")
        let out = apply(TableEditor.sortEdit(in: text as NSString, caret: c, descending: false), to: text)
        XCTAssertNotNil(out)
        XCTAssertTrue(out!.contains("`x|y`") && out!.contains("a\\|b"))
        XCTAssertEqual(out!.components(separatedBy: "\n").dropFirst(2).first?.contains("a\\|b"), true)
    }

    func testCRLFLineEndingsAreKept() {
        let text = "| A |\r\n| - |\r\n| b |\r\n| a |\r\n"
        let out = apply(TableEditor.sortEdit(in: text as NSString, caret: caret(text, in: "| b"), descending: false), to: text)
        XCTAssertEqual(out, "| A   |\r\n| --- |\r\n| a   |\r\n| b   |\r\n")
    }

    func testOnlyDecimalNumbersSortAsNumbers() {
        XCTAssertEqual(TableEditor.compare("2", "10"), .orderedAscending)
        XCTAssertEqual(TableEditor.compare("-1.5", "+2e1"), .orderedAscending)
        XCTAssertEqual(TableEditor.compare(".5", "1."), .orderedAscending)
        for text in ["nan", "inf", "-inf", "0x10", "1_000", "infinity", "1e", "--1"] { XCTAssertFalse(TableEditor.isPlainNumber(text), text) }
        XCTAssertEqual(TableEditor.compare("nan", "inf"), "nan".localizedStandardCompare("inf"))
        XCTAssertEqual(TableEditor.compare("0x10", "9"), "0x10".localizedStandardCompare("9"))
    }
}
