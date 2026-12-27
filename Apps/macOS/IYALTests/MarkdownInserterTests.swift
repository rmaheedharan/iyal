// covers: AC-DOC-009
// FR-DOC-002: the Insert menu puts plain Markdown blocks at the caret, with blank lines around them.
import XCTest
@testable import IYAL

final class MarkdownInserterTests: XCTestCase {
    /// Caret ‸ or selection ⟦ ⟧ in, the same notation out.
    private func run(_ insert: MarkdownInsert, _ marked: String, lineBreak: String = "\n") -> String? {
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
        guard let edit = MarkdownInserter.edit(insert, in: text as NSString, selection: NSRange(location: start, length: end - start),
                                                lineBreak: lineBreak) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    func testCodeBlockInAnEmptyDocument() {
        XCTAssertEqual(run(.codeBlock, "‸"), "```\n‸\n```\n")
    }

    func testBlockAfterATextLineGetsABlankLineBefore() {
        XCTAssertEqual(run(.codeBlock, "text‸"), "text\n\n```\n‸\n```\n")
        XCTAssertEqual(run(.codeBlock, "te‸xt\nmore"), "text\n\n```\n‸\n```\n\nmore")
    }

    func testBlockOnABlankLineBetweenParagraphsKeepsOneBlankOnEachSide() {
        XCTAssertEqual(run(.codeBlock, "a\n\n‸\n\nb"), "a\n\n```\n‸\n```\n\nb")
        XCTAssertEqual(run(.codeBlock, "a\n‸\nb"), "a\n\n```\n‸\n```\n\nb")
    }

    func testMermaidSelectsTheStarterDiagram() {
        XCTAssertEqual(run(.mermaid, "‸"), "```mermaid\n⟦flowchart TD\n    A[Start] --> B[End]⟧\n```\n")
    }

    func testTableSelectsTheFirstHeaderCell() {
        XCTAssertEqual(run(.table, "‸"),
                       "| ⟦Column 1⟧ | Column 2 | Column 3 |\n| --- | --- | --- |\n|  |  |  |\n")
    }

    func testRuleIsSeparatedAndNeverReadsAsASetextHeading() {
        XCTAssertEqual(run(.rule, "text‸"), "text\n\n---‸\n")
        XCTAssertEqual(run(.rule, "‸"), "***‸\n")                    // at the very start `---` could read as front matter
    }

    func testSelectedLinesGoInsideAFence() {
        XCTAssertEqual(run(.codeBlock, "a\n⟦b\nc⟧\nd"), "a\n```\n⟦b\nc⟧\n```\nd")
        XCTAssertEqual(run(.mermaid, "⟦A --> B⟧"), "```mermaid\n⟦A --> B⟧\n```")
    }

    func testFenceIsLongerThanBackticksInsideTheSelection() {
        XCTAssertEqual(run(.codeBlock, "⟦```\ncode\n```⟧"), "````\n⟦```\ncode\n```⟧\n````")
    }

    func testLineEndingsFollowTheFile() {
        XCTAssertEqual(run(.codeBlock, "text‸", lineBreak: "\r\n"), "text\r\n\r\n```\r\n‸\r\n```\r\n")
        XCTAssertEqual(run(.table, "a\r\n\r\n‸", lineBreak: "\r\n"),
                       "a\r\n\r\n| ⟦Column 1⟧ | Column 2 | Column 3 |\r\n| --- | --- | --- |\r\n|  |  |  |\r\n")
    }

    func testTamilTextBeforeTheBlock() {
        XCTAssertEqual(run(.rule, "தமிழ்‸"), "தமிழ்\n\n---‸\n")
    }

    func testCRLFSelectedLinesKeepEveryCharacterInsideTheFence() {
        XCTAssertEqual(run(.codeBlock, "a\r\n⟦bc\r\nde⟧\r\nf", lineBreak: "\r\n"), "a\r\n```\r\n⟦bc\r\nde⟧\r\n```\r\nf")
        XCTAssertEqual(run(.mermaid, "⟦A --> B\r\n⟧", lineBreak: "\r\n"), "```mermaid\r\n⟦A --> B⟧\r\n```\r\n")
        XCTAssertEqual(run(.codeBlock, "⟦xy⟧", lineBreak: "\r\n"), "```\r\n⟦xy⟧\r\n```")
    }

    func testBadSelectionDoesNothing() {
        XCTAssertNil(MarkdownInserter.edit(.table, in: "ab" as NSString, selection: NSRange(location: 5, length: 0), lineBreak: "\n"))
    }
}
