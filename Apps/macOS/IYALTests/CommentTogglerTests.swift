// covers: AC-DOC-009
// FR-DOC-002: Toggle Comment wraps each selected non-blank line in an HTML comment, or takes the marks away again.
import XCTest
@testable import IYAL

final class CommentTogglerTests: XCTestCase {
    private func run(_ marked: String) -> String? {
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
        guard let edit = CommentToggler.edit(in: text as NSString, selection: NSRange(location: start, length: end - start)) else {
            return nil
        }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    func testCommentsAndUncommentsOneLine() {
        XCTAssertEqual(run("hello‸"), "⟦<!-- hello -->⟧")
        XCTAssertEqual(run("<!-- hello -->‸"), "⟦hello⟧")
        XCTAssertEqual(run("<!--hello-->‸"), "⟦hello⟧")
    }

    func testIndentIsKept() {
        XCTAssertEqual(run("  - item‸"), "⟦  <!-- - item -->⟧")
        XCTAssertEqual(run("  <!-- - item -->‸"), "⟦  - item⟧")
    }

    func testSeveralLinesSkipBlankOnes() {
        XCTAssertEqual(run("⟦a\n\nb⟧"), "⟦<!-- a -->\n\n<!-- b -->⟧")
        XCTAssertEqual(run("⟦<!-- a -->\n\n<!-- b -->⟧"), "⟦a\n\nb⟧")
    }

    func testMixedLinesAreAllCommented() {
        XCTAssertEqual(run("⟦<!-- a -->\nb⟧"), nil)   // the first line holds a comment mark: nothing is wrapped
    }

    func testLinesThatCannotHoldAComment() {
        XCTAssertNil(run("a -- b‸"))
        XCTAssertNil(run("a --> b‸"))
        XCTAssertNil(run("<!-- a -->‸ b"))
        XCTAssertNil(run("‸"))
        XCTAssertNil(run("   ‸"))
    }

    func testCodeAndFrontMatterAreLeftAlone() {
        XCTAssertNil(run("```\ncode‸\n```"))
        XCTAssertNil(run("---\ntitle: x‸\n---\nbody"))
    }

    func testLineEndingsAndTamilText() {
        XCTAssertEqual(run("⟦தமிழ்\r\nb⟧"), "⟦<!-- தமிழ் -->\r\n<!-- b -->⟧")
        XCTAssertEqual(run("a‸\n"), "⟦<!-- a -->⟧\n")
    }

    func testTrailingBlanksStayAfterTheComment() {
        XCTAssertEqual(run("a  ‸"), "⟦<!-- a -->  ⟧")
        XCTAssertEqual(run("<!-- a -->  ‸"), "⟦a  ⟧")
    }

    func testAFenceThatOpensInsideTheSelectionBlocksIt() {
        XCTAssertNil(run("⟦a\n```\ncode\n```⟧"))
        XCTAssertNil(run("⟦a\n```⟧"))
        XCTAssertEqual(run("⟦a\nb⟧\n```\ncode\n```"), "⟦<!-- a -->\n<!-- b -->⟧\n```\ncode\n```")
    }

    func testInsideAMultiLineCommentNothingHappens() {
        XCTAssertNil(run("<!--\nnote‸\n-->"))
        XCTAssertNil(run("<!-- start\n⟦a\nb⟧\n-->"))
        // After the comment ended, or when the opener is in code, lines are ordinary again.
        XCTAssertEqual(run("<!--\nx\n-->\nnote‸"), "<!--\nx\n-->\n⟦<!-- note -->⟧")
        XCTAssertEqual(run("```\n<!--\n```\nnote‸"), "```\n<!--\n```\n⟦<!-- note -->⟧")
    }
}
