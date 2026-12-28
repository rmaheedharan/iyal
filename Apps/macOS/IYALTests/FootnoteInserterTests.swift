// covers: AC-DOC-009
// FR-DOC-002: Insert > Footnote puts `[^n]` at the caret and a `[^n]: ` definition at the end of the text.
import XCTest
@testable import IYAL

final class FootnoteInserterTests: XCTestCase {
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
        guard let edit = FootnoteInserter.edit(in: text as NSString, selection: NSRange(location: start, length: end - start),
                                               lineBreak: lineBreak) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return out.substring(to: edit.selection.location) + "‸" + out.substring(from: edit.selection.location)
    }

    func testFirstFootnote() {
        XCTAssertEqual(run("Hello world‸"), "Hello world[^1]\n\n[^1]: ‸")
        XCTAssertEqual(run("Hello world‸\n"), "Hello world[^1]\n\n[^1]: ‸")
        XCTAssertEqual(run("Hello‸ world\nmore\n"), "Hello[^1] world\nmore\n\n[^1]: ‸")
    }

    func testReferenceGoesAfterTheSelection() {
        XCTAssertEqual(run("a ⟦b c⟧ d"), "a b c[^1] d\n\n[^1]: ‸")
    }

    func testNumberFollowsTheLargestOne() {
        XCTAssertEqual(run("x[^1] y[^7]‸\n\n[^1]: one\n[^7]: seven\n"), "x[^1] y[^7][^8]\n\n[^1]: one\n[^7]: seven\n[^8]: ‸")
        XCTAssertEqual(run("[^note] ‸"), "[^note] [^1]\n\n[^1]: ‸")
    }

    func testDefinitionsAreKeptTogether() {
        XCTAssertEqual(run("a‸ [^1]\n\n[^1]: one"), "a[^2] [^1]\n\n[^1]: one\n[^2]: ‸")
        XCTAssertEqual(run("a‸ [^1]\n\n[^1]: one\n\n"), "a[^2] [^1]\n\n[^1]: one\n\n[^2]: ‸")
    }

    func testCodeAndFrontMatterAreLeftAlone() {
        XCTAssertNil(run("```\ncode‸\n```"))
        XCTAssertNil(run("---\ntitle: x‸\n---\n"))
    }

    func testLineEndingsAndTamilText() {
        XCTAssertEqual(run("வணக்கம்‸\r\n", lineBreak: "\r\n"), "வணக்கம்[^1]\r\n\r\n[^1]: ‸")
        XCTAssertEqual(run("வணக்கம்‸", lineBreak: "\r\n"), "வணக்கம்[^1]\r\n\r\n[^1]: ‸")
    }

    func testEmptyText() {
        XCTAssertEqual(run("‸"), "[^1]\n\n[^1]: ‸")
    }

    func testATripleClickSelectionKeepsTheReferenceOnItsLine() {
        XCTAssertEqual(run("⟦first line\n⟧second"), "first line[^1]\nsecond\n\n[^1]: ‸")
        XCTAssertEqual(run("⟦first line\r\n⟧second", lineBreak: "\r\n"), "first line[^1]\r\nsecond\r\n\r\n[^1]: ‸")
    }

    func testATextThatEndsInsideAFenceIsLeftAlone() {
        XCTAssertNil(run("note‸\n```\ncode"))
        XCTAssertEqual(run("note‸\n```\ncode\n```"), "note[^1]\n```\ncode\n```\n\n[^1]: ‸")
    }

    func testAnEmptyLastLineInsideAnOpenFenceIsLeftAlone() {
        XCTAssertNil(run("```\ncode\n‸"))
    }
}
