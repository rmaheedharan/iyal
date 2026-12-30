// covers: AC-DOC-009
// covers: AC-DOC-011
// FR-DOC-006: the outline lists headings and skips front matter and fenced code. It reads text only.
import XCTest
@testable import IYAL

final class DocumentOutlineTests: XCTestCase {
    private func titles(_ text: String) -> [String] { DocumentOutline.items(in: text).map(\.title) }
    private func levels(_ text: String) -> [Int] { DocumentOutline.items(in: text).map(\.level) }

    func testListsAtxHeadingsWithLevelsLinesAndOffsets() {
        let text = "# One\nbody\n## Two\n###### Six\n####### seven marks\n"
        let items = DocumentOutline.items(in: text)
        XCTAssertEqual(items.map(\.title), ["One", "Two", "Six"])
        XCTAssertEqual(items.map(\.level), [1, 2, 6])
        XCTAssertEqual(items.map(\.line), [1, 3, 4])
        XCTAssertEqual(items.map(\.location), [0, 11, 18])
    }

    func testAMarkWithoutASpaceIsNotAHeading() {
        XCTAssertEqual(titles("#hashtag\n#\n# ok"), ["", "ok"])   // `#` alone is an empty heading
        XCTAssertEqual(DocumentOutline.items(in: "#")[0].displayTitle, "Untitled heading")
    }

    func testIndentAndClosingMarks() {
        XCTAssertEqual(titles("   # three spaces\n    # four spaces is code"), ["three spaces"])
        XCTAssertEqual(titles("## Closed ##\n## Hash#inside\n## trailing # \n# #"), ["Closed", "Hash#inside", "trailing", ""])
    }

    func testFencedCodeAndMermaidAreSkipped() {
        XCTAssertEqual(titles("# a\n```\n# not\n```\n# b\n~~~mermaid\n# no\n~~~\n# c"), ["a", "b", "c"])
        XCTAssertEqual(titles("````\n```\n# still code\n````\n# real"), ["real"])
        XCTAssertEqual(titles("```\n# never closed"), [])
        XCTAssertEqual(titles("a ``` b\n# yes"), ["yes"])   // backticks in the info string: not a fence
    }

    func testFrontMatterIsSkippedOnlyWhenItCloses() {
        XCTAssertEqual(titles("---\n# title: x\n---\n# real"), ["real"])
        XCTAssertEqual(titles("---\n# k\n...\n# real"), ["real"])
        XCTAssertEqual(titles("\u{FEFF}---\n# k\n---\n# real"), ["real"])
        XCTAssertEqual(titles("---\n# no closer\n# still headings"), ["no closer", "still headings"])
        XCTAssertEqual(titles("# first\n---\n# second\n---\n"), ["first", "second"])   // a rule is not front matter
    }

    func testLineBreaksAndOffsetsInUTF16() {
        let items = DocumentOutline.items(in: "# \u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}\r\n# \u{1F600} smile\r# end")
        XCTAssertEqual(items.map(\.line), [1, 2, 3])
        XCTAssertEqual(items.map(\.location), [0, 9, 20])   // the emoji is 2 UTF-16 units
        XCTAssertEqual(items[0].title, "\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}")
    }

    func testEmptyAndHugeTextGiveNoCrash() {
        XCTAssertEqual(titles(""), [])
        XCTAssertEqual(titles("\n\n"), [])
        let many = String(repeating: "# h\ntext\n", count: 50_000)
        XCTAssertEqual(DocumentOutline.items(in: many).count, 50_000)
    }

    // FINDWS-F4: a caret move that waits for the editor to load a newly opened file.
    @MainActor func testTheCaretMovesWhenTheEditorHasLoadedTheText() async {
        let controller = OutlineController()
        var moved: [Int] = []
        controller.reveal = { moved.append($0) }
        controller.revealWhenLoaded(42, fallback: .seconds(30))
        XCTAssertEqual(moved, [])          // nothing yet: the text is not loaded
        controller.textLoaded()
        XCTAssertEqual(moved, [42])
        controller.textLoaded()            // a later load does not move it again
        XCTAssertEqual(moved, [42])
    }

    @MainActor func testWithoutALoadTheCaretStillMovesAfterTheFallback() async throws {
        let controller = OutlineController()
        var moved: [Int] = []
        controller.reveal = { moved.append($0) }
        controller.revealWhenLoaded(7, fallback: .milliseconds(20))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(moved, [7])
    }

    @MainActor func testANewerRequestReplacesAnOlderOneAndTheOldFallbackDoesNothing() async throws {
        let controller = OutlineController()
        var moved: [Int] = []
        controller.reveal = { moved.append($0) }
        controller.revealWhenLoaded(1, fallback: .milliseconds(20))
        controller.revealWhenLoaded(2, fallback: .seconds(30))
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(moved, [])          // the first fallback saw a newer request and stood down
        controller.textLoaded()
        XCTAssertEqual(moved, [2])
    }
}
