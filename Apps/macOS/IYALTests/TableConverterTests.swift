// covers: AC-DOC-009
// FR-DOC-002: Convert Selection to Table turns tab or comma separated lines into an aligned Markdown table.
import XCTest
@testable import IYAL

final class TableConverterTests: XCTestCase {
    private func run(_ marked: String) -> String? {
        var text = ""
        var start = 0, end = 0
        for scalar in marked.unicodeScalars {
            switch scalar {
            case "⟦": start = text.utf16.count
            case "⟧": end = text.utf16.count
            default: text.unicodeScalars.append(scalar)
            }
        }
        guard let edit = TableConverter.edit(in: text as NSString, selection: NSRange(location: start, length: end - start)) else {
            return nil
        }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return out.substring(to: edit.selection.location) + "⟦" + out.substring(with: edit.selection) + "⟧"
            + out.substring(from: edit.selection.location + edit.selection.length)
    }

    func testCommaSeparatedLinesBecomeATable() {
        XCTAssertEqual(run("⟦name,age\nAnu,30\nRaj,4⟧"),
                       "⟦| name | age |\n| ---- | --- |\n| Anu  | 30  |\n| Raj  | 4   |⟧")
    }

    func testTabsWinOverCommas() {
        XCTAssertEqual(run("⟦a,b\tc\n1\t2⟧"), "⟦| a,b | c   |\n| --- | --- |\n| 1   | 2   |⟧")
    }

    func testQuotedCellsAndPipes() {
        XCTAssertEqual(run("⟦x,y\n\"1,5\",a|b⟧"), "⟦| x   | y    |\n| --- | ---- |\n| 1,5 | a\\|b |⟧")
        XCTAssertEqual(run("⟦x,y\n\"say \"\"hi\"\"\",2⟧"), "⟦| x        | y   |\n| -------- | --- |\n| say \"hi\" | 2   |⟧")
    }

    func testShortRowsGetEmptyCellsAndBlankLinesAreSkipped() {
        XCTAssertEqual(run("⟦a,b,c\n\n1⟧"), "⟦| a   | b   | c   |\n| --- | --- | --- |\n| 1   |     |     |⟧")
    }

    func testLineEndingsAndTheLastBreakStay() {
        XCTAssertEqual(run("⟦a,b\r\n1,2⟧\r\nafter"), "⟦| a   | b   |\r\n| --- | --- |\r\n| 1   | 2   |⟧\r\nafter")
        XCTAssertEqual(run("⟦a,b\n1,2\n⟧tail"), "⟦| a   | b   |\n| --- | --- |\n| 1   | 2   |⟧\ntail")
    }

    func testNothingToConvert() {
        XCTAssertNil(run("⟦just words⟧"))
        XCTAssertNil(run("⟦⟧a,b"))
        XCTAssertNil(run("⟦```\na,b\n```⟧"))
        XCTAssertNil(run("⟦---\na: b,c\n---⟧\nbody"))
    }

    func testTamilTextIsAligned() {
        XCTAssertEqual(run("⟦பெயர்,வயது\nஅனு,3⟧")?.contains("| ---"), true)
    }

    func testBlanksAfterAClosingQuoteAreDropped() {
        XCTAssertEqual(run("⟦x,y\n\"a\"  ,b⟧"), "⟦| x   | y   |\n| --- | --- |\n| a   | b   |⟧")
    }
}
