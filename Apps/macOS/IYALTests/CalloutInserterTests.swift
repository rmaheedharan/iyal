// covers: AC-DOC-009
// FR-DOC-002: Insert > Callout makes a GitHub alert (a quote whose first line is [!KIND]) around the selection.
import XCTest
@testable import IYAL

final class CalloutInserterTests: XCTestCase {
    private func run(_ kind: String, _ marked: String, lineBreak: String = "\n") -> String? {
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
        guard let edit = CalloutInserter.edit(kind: kind, in: text as NSString,
                                              selection: NSRange(location: start, length: end - start), lineBreak: lineBreak) else {
            return nil
        }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    func testEmptyLineStartsAnAlert() {
        XCTAssertEqual(run("NOTE", "‸"), "> [!NOTE]\n> ‸")
        XCTAssertEqual(run("TIP", "a\n‸\nb"), "a\n> [!TIP]\n> ‸\nb")
        XCTAssertEqual(run("WARNING", "‸", lineBreak: "\r\n"), "> [!WARNING]\r\n> ‸")
    }

    func testSelectedLinesAreQuotedUnderAHeader() {
        XCTAssertEqual(run("NOTE", "⟦one\ntwo⟧"), "⟦> [!NOTE]\n> one\n> two⟧")
        XCTAssertEqual(run("IMPORTANT", "x\n⟦one\n\ntwo⟧\ny"), "x\n⟦> [!IMPORTANT]\n> one\n>\n> two⟧\ny")
        XCTAssertEqual(run("CAUTION", "‸one"), "⟦> [!CAUTION]\n> one⟧")
    }

    func testQuotedLinesKeepTheirMarksAndIndentStays() {
        XCTAssertEqual(run("NOTE", "⟦> a\nb⟧"), "⟦> [!NOTE]\n> a\n> b⟧")
        XCTAssertEqual(run("NOTE", "⟦  - item⟧"), "⟦> [!NOTE]\n  > - item⟧")
    }

    func testAnAlertOnlyChangesItsKind() {
        XCTAssertEqual(run("WARNING", "⟦> [!NOTE]\n> text⟧"), "⟦> [!WARNING]\n> text⟧")
        XCTAssertEqual(run("WARNING", "> [!note]‸\n> text"), "⟦> [!WARNING]⟧\n> text")
        XCTAssertNil(run("NOTE", "⟦> [!NOTE]\n> text⟧"))
    }

    func testInsideTheBodyOfAnAlertTheHeaderChanges() {
        XCTAssertEqual(run("WARNING", "> [!NOTE]\n> one\n> t‸wo\n\nafter"), "> [!WARNING]\n> one\n> t‸wo\n\nafter")
        XCTAssertEqual(run("TIP", "> [!NOTE]\n> ⟦one\n> two⟧"), "> [!TIP]\n> ⟦one\n> two⟧")
        XCTAssertNil(run("NOTE", "> [!NOTE]\n> t‸wo"))
        // A plain quote is not an alert: it becomes one.
        XCTAssertEqual(run("NOTE", "> o‸ne"), "⟦> [!NOTE]\n> one⟧")
    }

    func testCodeFrontMatterAndBadKinds() {
        XCTAssertNil(run("NOTE", "```\n‸code\n```"))
        XCTAssertNil(run("NOTE", "---\ntitle: x‸\n---"))
        XCTAssertNil(run("DANGER", "⟦a⟧"))
    }

    func testLineEndingsAndTamilText() {
        XCTAssertEqual(run("TIP", "⟦தமிழ்\r\nb⟧", lineBreak: "\r\n"), "⟦> [!TIP]\r\n> தமிழ்\r\n> b⟧")
    }

    func testAnEmptyLastLineInsideAnOpenFenceIsLeftAlone() {
        XCTAssertNil(run("NOTE", "```\ncode\n‸"))
    }
}
