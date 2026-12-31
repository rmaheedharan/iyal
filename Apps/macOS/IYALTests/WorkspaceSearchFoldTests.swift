// covers: AC-IO-001
// TAMIL-FOLD-1-F1: Find in Workspace ignores the joiners ZWJ/ZWNJ and equal Tamil spellings. Every hit still points at
// the original text (line, UTF-16 location and snippet), and files are only read.
import XCTest
@testable import IYAL

final class WorkspaceSearchFoldTests: XCTestCase {
    private let zwj = "\u{200D}"
    private let zwnj = "\u{200C}"
    private let root = URL(fileURLWithPath: "/tmp/ws", isDirectory: true)

    private func run(_ text: String, _ query: String, _ options: SearchOptions = SearchOptions()) -> SearchOutcome {
        let file = WorkspaceFile(relativePath: "a.md", url: root.appendingPathComponent("a.md"))
        return WorkspaceSearch.search([file], query: query, options: options, size: { _ in nil }, read: { _ in text })
    }

    func testAWordWithAndWithoutJoinersMatchesBothWays() {
        XCTAssertEqual(run("ஸ்\(zwj)ரீ", "ஸ்ரீ").hits.count, 1)
        XCTAssertEqual(run("ஸ்ரீ", "ஸ்\(zwj)ரீ").hits.count, 1)
        XCTAssertEqual(run("க்\(zwnj)ஷ", "க்ஷ").hits.count, 1)
    }

    func testTwoSpellingsOfASyllableMatchBothWays() {
        XCTAssertEqual(run("கொண்டு", "கெ\u{0BBE}ண்டு").hits.count, 1)
        XCTAssertEqual(run("கெ\u{0BBE}ண்டு", "கொண்டு").hits.count, 1)
    }

    func testTheHitPointsAtTheOriginalText() {
        let text = "முதல் வரி\nஅடுத்த ஸ்\(zwj)ரீ இங்கே"
        let o = run(text, "ஸ்ரீ")
        XCTAssertEqual(o.hits.count, 1)
        let ns = text as NSString
        let hit = o.hits[0]
        XCTAssertEqual(hit.line, 2)
        let expected = "ஸ்\(zwj)ரீ"
        XCTAssertEqual(ns.substring(with: NSRange(location: hit.location, length: (expected as NSString).length)), expected)
        XCTAssertEqual(hit.snippet, "அடுத்த ஸ்\(zwj)ரீ இங்கே")
        XCTAssertEqual((hit.snippet as NSString).substring(with: hit.snippetMatch), "ஸ்\(zwj)ரீ")
    }

    func testTwoHitsOnTwoLinesAndCRLF() {
        let o = run("ஸ்ரீ\r\nx ஸ்\(zwj)ரீ", "ஸ்ரீ")
        XCTAssertEqual(o.hits.map(\.line), [1, 2])
    }

    func testMatchCaseStillWorksNextToTamil() {
        XCTAssertEqual(run("Plan ஸ்ரீ plan", "Plan", SearchOptions(matchCase: true)).hits.count, 1)
        XCTAssertEqual(run("Plan ஸ்ரீ plan", "plan").hits.count, 2)
    }

    func testWholeWordWithAJoinerInsideTheWord() {
        let o = run("ஸ்\(zwj)ரீ ஸ்ரீராம்", "ஸ்ரீ", SearchOptions(wholeWord: true))
        XCTAssertEqual(o.hits.count, 1)
        XCTAssertEqual(o.hits[0].location, 0)
    }

    func testAQueryOfOnlyJoinersFindsNothing() {
        XCTAssertEqual(run("abc", zwj).hits.count, 0)
    }

    func testLatinSearchIsUnchanged() {
        XCTAssertEqual(run("Café and CAFE", "cafe").hits.map(\.location), [0, 9])
    }

    func testBigTamilFileStaysInTheBudget() {
        let line = "தமிழ் ஸ்\(zwj)ரீ கொண்டு வணக்கம்\n"
        let text = String(repeating: line, count: 20_000)
        let start = ProcessInfo.processInfo.systemUptime
        let o = run(text, "ஸ்ரீ")
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 10.0)
        XCTAssertTrue(o.hits.count > 0 && o.truncated)
    }
}
