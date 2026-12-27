// covers: AC-DOC-009
// FR-DOC-002: Promote and Demote Heading move heading lines one level and leave other lines alone.
import XCTest
@testable import IYAL

final class HeadingShifterTests: XCTestCase {
    private func run(_ marked: String, promote: Bool) -> String? {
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
        guard let edit = HeadingShifter.edit(in: text as NSString, selection: NSRange(location: start, length: end - start), promote: promote) else {
            return nil
        }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return before + "⟦" + inside + "⟧" + after
    }

    func testDemoteAndPromoteOneHeading() {
        XCTAssertEqual(run("## Title‸", promote: false), "⟦### Title⟧")
        XCTAssertEqual(run("## Title‸", promote: true), "⟦# Title⟧")
        XCTAssertEqual(run("  ## Title‸", promote: true), "⟦  # Title⟧")
    }

    func testLevelsStayBetweenOneAndSix() {
        XCTAssertNil(run("# Title‸", promote: true))
        XCTAssertNil(run("###### Title‸", promote: false))
    }

    func testOnlyHeadingLinesMove() {
        XCTAssertEqual(run("⟦# One\ntext\n## Two⟧", promote: false), "⟦## One\ntext\n### Two⟧")
        XCTAssertNil(run("plain text‸", promote: false))
        XCTAssertNil(run("#hashtag‸", promote: false))
        XCTAssertNil(run("    # code‸", promote: false))
        XCTAssertNil(run("####### seven‸", promote: false))
    }

    func testEmptyHeadingAndLineEndings() {
        XCTAssertEqual(run("#‸", promote: false), "⟦##⟧")
        XCTAssertEqual(run("⟦# தமிழ்\r\n## b⟧", promote: false), "⟦## தமிழ்\r\n### b⟧")
    }

    func testCodeAndFrontMatterAreLeftAlone() {
        XCTAssertNil(run("```\n# comment‸\n```", promote: false))
        XCTAssertNil(run("---\n# x‸\n---\nbody", promote: false))
        XCTAssertEqual(run("⟦# a\n```\n# b\n```\n# c⟧", promote: false), "⟦## a\n```\n# b\n```\n## c⟧")
    }

    /// Vignesh 325a468: the guard used to rescan the text for every line. A big document must finish at once.
    func testAHugeDocumentIsOnePass() {
        var text = "```\n# in code\n```\n"
        for i in 0..<30_000 { text += "## Heading \(i)\nbody text\n" }
        let ns = text as NSString
        let edit = HeadingShifter.edit(in: ns, selection: NSRange(location: 0, length: ns.length), promote: false)
        XCTAssertNotNil(edit)
        let out = ns.replacingCharacters(in: edit!.range, with: edit!.replacement)
        XCTAssertTrue(out.hasPrefix("```\n# in code\n```\n### Heading 0\n"))
        XCTAssertTrue(out.hasSuffix("### Heading 29999\nbody text\n"))
    }

    func testBlockGuardedLineStartsMatchTheGuard() {
        let text = "---\ntitle: x\n---\n# a\n```\n# b\n```\n~~~\n# c\n~~~\n# d\n"
        let ns = text as NSString
        let set = AutomaticTextGuard.blockGuardedLineStarts(ns, in: NSRange(location: 0, length: ns.length))!
        var position = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast() {
            XCTAssertEqual(set.contains(position), AutomaticTextGuard.isGuarded(ns, caret: position), "line at \(position): \(line)")
            position += line.utf16.count + 1
        }
    }
}
