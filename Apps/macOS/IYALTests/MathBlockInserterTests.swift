// covers: AC-DOC-009
// FR-DOC-002: Insert > Math Block puts the selected lines between two `$$` lines, or takes them away again.
import XCTest
@testable import IYAL

final class MathBlockInserterTests: XCTestCase {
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
        guard let edit = MathBlockInserter.edit(in: text as NSString, selection: NSRange(location: start, length: end - start),
                                                lineBreak: lineBreak) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    func testAnEmptyLineGetsAnEmptyBlock() {
        XCTAssertEqual(run("‸"), "$$\n‸\n$$")
        XCTAssertEqual(run("a\n‸\nb"), "a\n$$\n‸\n$$\nb")
    }

    func testSelectedLinesGoBetweenTheMarks() {
        XCTAssertEqual(run("⟦x = 1\ny = 2⟧"), "$$\n⟦x = 1\ny = 2⟧\n$$")
        XCTAssertEqual(run("a\nE = m‸c^2\nb"), "a\n$$\n⟦E = mc^2⟧\n$$\nb")
    }

    func testAWholeBlockIsUnwrapped() {
        XCTAssertEqual(run("⟦$$\nx\n$$⟧"), "⟦x⟧")
        XCTAssertEqual(run("a\n⟦$$\nx\ny\n$$\n⟧b"), "a\n⟦x\ny⟧\nb")
    }

    func testOddSelectionsAndInsideABlockAreLeftAlone() {
        XCTAssertNil(run("⟦$$\nx⟧"))
        XCTAssertNil(run("$$\nx‸\n$$"))
        XCTAssertEqual(run("$$\nx\n$$\ny‸"), "$$\nx\n$$\n$$\n⟦y⟧\n$$")
    }

    func testCodeFrontMatterQuotesAndTablesAreLeftAlone() {
        XCTAssertNil(run("```\ncode‸\n```"))
        XCTAssertNil(run("---\ntitle: x‸\n---\n"))
        XCTAssertNil(run("> quoted‸"))
        XCTAssertNil(run("| a | b |\n|---|---|\n| 1 | 2‸ |"))
    }

    func testLineEndingsAndTamilText() {
        XCTAssertEqual(run("வணக்கம்‸\r\nb", lineBreak: "\r\n"), "$$\r\n⟦வணக்கம்⟧\r\n$$\r\nb")
    }

    func testAnEmptyLastLineInsideAnOpenFenceIsLeftAlone() {
        XCTAssertNil(run("```\ncode\n‸"))
        XCTAssertEqual(run("```\ncode\n```\n‸"), "```\ncode\n```\n$$\n‸\n$$")
    }

    func testABlockClosedByALineEndingInDollarsIsClosed() {
        XCTAssertEqual(run("$$\nx = 1$$\ny‸"), "$$\nx = 1$$\n$$\n⟦y⟧\n$$")
        XCTAssertNil(run("$$\nx = 1\ny‸"))
    }

    func testABlankLineBetweenSelectedLinesBlocksIt() {
        XCTAssertNil(run("⟦a\n\nb⟧"))
        XCTAssertEqual(run("⟦a\nb\n⟧"), "$$\n⟦a\nb⟧\n$$\n")
        // Blank lines at the edges of the selection stay outside the marks.
        XCTAssertEqual(run("⟦\na\n\n⟧"), "\n$$\n⟦a⟧\n$$\n\n")
        XCTAssertEqual(run("⟦a\n\n⟧"), "$$\n⟦a⟧\n$$\n\n")
    }
}
