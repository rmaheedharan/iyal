// covers: AC-DOC-004
// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class TableExporterTests: XCTestCase {
    private let table = "| Name | Note |\n| --- | :-: |\n| a,b | say \"hi\" |\n| தமிழ் | x\\|y |\n"

    func testCsvQuotesCommasAndQuotesAndSkipsTheDelimiterRow() {
        XCTAssertEqual(TableExporter.export(in: table as NSString, caret: 3, as: .csv),
                       "Name,Note\n\"a,b\",\"say \"\"hi\"\"\"\nதமிழ்,x|y\n")
    }

    func testTsvUsesTabsAndFlattensCells() {
        let text = "| A | B |\n| - | - |\n| x<br>y | z |\n"
        XCTAssertEqual(TableExporter.export(in: text as NSString, caret: 3, as: .tsv), "A\tB\nx y\tz\n")
        XCTAssertEqual(TableExporter.export(in: text as NSString, caret: 3, as: .csv), "A,B\n\"x\ny\",z\n")
    }

    func testShortRowsArePaddedAndAnyRowOfTheTableWorks() {
        let text = "intro\n\n| A | B | C |\n| - | - | - |\n| 1 |\n\nafter\n"
        let at = (text as NSString).range(of: "| 1").location + 2
        XCTAssertEqual(TableExporter.export(in: text as NSString, caret: at, as: .csv), "A,B,C\n1,,\n")
    }

    func testNotATableAndCodeGiveNothing() {
        XCTAssertNil(TableExporter.export(in: "hello | world\n" as NSString, caret: 2, as: .csv))
        XCTAssertNil(TableExporter.export(in: "text\n" as NSString, caret: 1, as: .csv))
        let code = "```\n| A |\n| - |\n| b |\n```\n"
        XCTAssertNil(TableExporter.export(in: code as NSString, caret: 6, as: .csv))
    }
}
