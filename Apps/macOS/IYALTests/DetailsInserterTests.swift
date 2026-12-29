// covers: AC-DOC-009
// FR-DOC-002: Insert > Collapsible Section wraps the selected lines in a `<details>` block and selects "Summary".
import XCTest
@testable import IYAL

final class DetailsInserterTests: XCTestCase {
    private func run(_ marked: String, lineBreak: String = "\n") -> String? {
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
        guard let edit = DetailsInserter.edit(in: text as NSString, selection: NSRange(location: start, length: end - start),
                                              lineBreak: lineBreak) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return out.substring(to: edit.selection.location) + "⟦" + out.substring(with: edit.selection) + "⟧"
            + out.substring(from: edit.selection.location + edit.selection.length)
    }

    func testAnEmptyLineGetsAnEmptyBlock() {
        XCTAssertEqual(run("‸"), "<details>\n<summary>⟦Summary⟧</summary>\n\n</details>")
        XCTAssertEqual(run("a\n‸\nb"), "a\n<details>\n<summary>⟦Summary⟧</summary>\n\n</details>\nb")
    }

    func testSelectedLinesGoInsideTheBlock() {
        XCTAssertEqual(run("⟦one\ntwo⟧"), "<details>\n<summary>⟦Summary⟧</summary>\n\none\ntwo\n\n</details>")
        XCTAssertEqual(run("x\ny‸ z\nw"), "x\n<details>\n<summary>⟦Summary⟧</summary>\n\ny z\n\n</details>\nw")
    }

    func testTheLineEndingOfTheLastLineIsKept() {
        XCTAssertEqual(run("⟦a\nb\n⟧c"), "<details>\n<summary>⟦Summary⟧</summary>\n\na\nb\n\n</details>\nc")
    }

    func testCodeAndFrontMatterAreLeftAlone() {
        XCTAssertNil(run("```\ncode‸\n```"))
        XCTAssertNil(run("---\ntitle: x‸\n---\n"))
    }

    func testLineEndingsAndTamilText() {
        XCTAssertEqual(run("வணக்கம்‸\r\nb", lineBreak: "\r\n"),
                       "<details>\r\n<summary>⟦Summary⟧</summary>\r\n\r\nவணக்கம்\r\n\r\n</details>\r\nb")
    }

    func testQuotesAndTablesAreLeftAlone() {
        XCTAssertNil(run("> quoted‸"))
        XCTAssertNil(run("⟦a\n> b⟧"))
        XCTAssertNil(run("| a | b |\n|---|---|\n| 1 | 2‸ |"))
    }

    func testAnEmptyLastLineInsideAnOpenFenceIsLeftAlone() {
        XCTAssertNil(run("```\ncode\n‸"))
    }
}
