// covers: AC-DOC-007
// covers: AC-DOC-009
// M1-33 (TEXTSUBST-001): where automatic text changes stay off. The guard reads text only.
import XCTest
@testable import IYAL

final class AutomaticTextGuardTests: XCTestCase {
    /// `|` marks the caret.
    private func guarded(_ marked: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let range = marked.range(of: "|")!
        let caret = marked[..<range.lowerBound].utf16.count
        return AutomaticTextGuard.isGuarded(marked.replacingOccurrences(of: "|", with: ""), caret: caret)
    }

    func testProseIsNotGuarded() {
        XCTAssertFalse(guarded("hello \"|"))
        XCTAssertFalse(guarded("a < b \"|"))
        XCTAssertFalse(guarded("para\n---\nx \"|"))          // a rule, not front matter
        XCTAssertFalse(guarded("tilde ~~~ in text \"|"))
    }

    func testFrontMatterIsGuardedUntilItCloses() {
        XCTAssertTrue(guarded("---\ntitle: \"x|\n---\nbody"))
        XCTAssertFalse(guarded("---\ntitle: x\n---\nbody \"|"))
        XCTAssertTrue(guarded("\u{FEFF}---\nk: v|\n---\n"))
    }

    func testFencedCodeAndMermaidAreGuarded() {
        XCTAssertTrue(guarded("```swift\nlet a = \"|\n```\n"))
        XCTAssertTrue(guarded("```mer|maid\ngraph TD\n```"))     // the info string
        XCTAssertFalse(guarded("```swift\nlet a\n```\nafter \"|"))
        XCTAssertTrue(guarded("~~~mermaid\ngraph TD\n|"))          // not closed yet
        XCTAssertFalse(guarded("~~~mermaid\ngraph TD\n~~~\n|"))
        XCTAssertTrue(guarded("line one\r\n```\r\ncode |\r\n```\r\n"))
    }

    func testInlineCodeIsGuarded() {
        XCTAssertTrue(guarded("a `b|` c"))
        XCTAssertTrue(guarded("a ``b ` c|`` d"))
        XCTAssertTrue(guarded("a `unterminated |"))
        XCTAssertFalse(guarded("a `b` c \"|"))
    }

    func testLinkImageAndHTMLSyntaxIsGuarded() {
        XCTAssertTrue(guarded("[x](http://a|b) tail"))
        XCTAssertFalse(guarded("[x](http://a) \"|"))
        XCTAssertTrue(guarded("[id]: http://x \"|t\""))
        XCTAssertTrue(guarded("<a href=\"|"))
    }

    func testVeryLargeTextIsGuardedWithoutScanning() {
        let big = String(repeating: "a", count: AutomaticTextGuard.maxScanUnits + 1)
        XCTAssertTrue(AutomaticTextGuard.isGuarded(big, caret: 5))
    }

    /// Vignesh PR 116, 1: a file of 1 to 2 MB is scanned right to its end, with the fences far above the caret.
    func testLargeTextIsScannedToTheEnd() {
        let paragraph = String(repeating: "தமிழ் words and more words\n  ~ not a fence\n", count: 25_000)
        XCTAssertGreaterThan(paragraph.utf8.count, 1024 * 1024)
        XCTAssertFalse(guarded("```\ncode\n```\n" + paragraph + "end \"|"))
        XCTAssertTrue(guarded("```\ncode\n" + paragraph + "still code |"))
        XCTAssertTrue(guarded("   ~~~~\r\n~~~\r\n" + paragraph + "a shorter fence does not close |"))
    }

    func testCaretAtTheEdges() {
        XCTAssertFalse(guarded("|"))
        XCTAssertFalse(guarded("|\r\n"))
        XCTAssertTrue(guarded("|---\nk: v\n---\n"))
        XCTAssertTrue(guarded("```\r\n|"))
        XCTAssertFalse(guarded("```\r\n```\r\n|"))
    }
}
