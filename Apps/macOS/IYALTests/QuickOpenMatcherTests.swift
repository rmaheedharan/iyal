// covers: AC-IO-001
// Quick Open ranking (P1: search filenames). Pure text; no disk.
import XCTest
@testable import IYAL

final class QuickOpenMatcherTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/tmp/ws", isDirectory: true)
    private func f(_ rel: String) -> WorkspaceFile { WorkspaceFile(relativePath: rel, url: root.appendingPathComponent(rel)) }
    private func names(_ files: [WorkspaceFile], _ q: String) -> [String] {
        QuickOpenMatcher.rank(files, query: q).map(\.file.relativePath)
    }

    func testEmptyQueryKeepsGivenOrder() {
        XCTAssertEqual(names([f("b.md"), f("a.md")], "  "), ["b.md", "a.md"])
    }

    func testNameBeatsFolderAndPrefixBeatsContains() {
        let files = [f("plan/readme.md"), f("my-plan.md"), f("plan.md"), f("planet.md")]
        XCTAssertEqual(names(files, "plan"), ["plan.md", "planet.md", "my-plan.md", "plan/readme.md"])
    }

    func testIgnoresCaseAndAccents() {
        XCTAssertEqual(names([f("Café Notes.md")], "CAFE"), ["Café Notes.md"])
    }

    func testLettersInOrderMatchesAndOthersDoNot() {
        let files = [f("meeting-notes.md"), f("todo.md")]
        XCTAssertEqual(names(files, "mtn"), ["meeting-notes.md"])
        XCTAssertEqual(names(files, "zzz"), [])
    }

    func testTamilNameMatches() {
        XCTAssertEqual(names([f("கட்டுரை.md"), f("a.md")], "கட்டு"), ["கட்டுரை.md"])
    }

    func testResultsAreLimited() {
        let many = (0..<80).map { f("n\($0).md") }
        XCTAssertEqual(QuickOpenMatcher.rank(many, query: "n").count, QuickOpenMatcher.maxResults)
    }

    // AC-WORK-017: pinned documents come first.
    func testPinnedFilesComeFirstInTheUsersOrderWhenNothingIsTyped() {
        let files = [f("a.md"), f("b.md"), f("c.md"), f("d.md")]
        let r = QuickOpenMatcher.rank(files, query: "", pinned: ["c.md", "missing.md", "a.md"]).map(\.file.relativePath)
        XCTAssertEqual(r, ["c.md", "a.md", "b.md", "d.md"])
    }

    func testAPinnedFileWinsATieButNotABetterMatch() {
        let files = [f("plan-b.md"), f("plan-a.md"), f("plan.md")]
        XCTAssertEqual(names(files, "plan"), ["plan.md", "plan-a.md", "plan-b.md"])
        let r = QuickOpenMatcher.rank(files, query: "plan", pinned: ["plan-b.md"]).map(\.file.relativePath)
        XCTAssertEqual(r, ["plan.md", "plan-b.md", "plan-a.md"])
    }

    func testTamilNamesInAnotherUnicodeFormCountAsPinned() {
        let nfc = "\u{0B95}\u{0BCA}.md", nfd = "\u{0B95}\u{0BC6}\u{0BBE}.md"
        let r = QuickOpenMatcher.rank([f("a.md"), f(nfc)], query: "", pinned: [nfd]).map(\.file.relativePath)
        XCTAssertEqual(r.first, nfc)
    }

    // PIN-F3: a missing pin row has its own id in the list selection.
    func testMissingPinRowsHaveTheirOwnIdsThatNoFileCanHave() {
        let ids = ["a.md", "A.md", "folder/a.md", "folder a.md", "\u{0B95}\u{0BCA}.md", "a/b c#d?.md"].map { QuickOpenView.missingID($0) }
        XCTAssertEqual(Set(ids).count, ids.count)
        for id in ids {
            XCTAssertFalse(id.isFileURL)
            XCTAssertEqual(id.scheme, "iyal-missing-pin")
        }
        XCTAssertNotEqual(QuickOpenView.missingID("a.md"), f("a.md").id)
    }

    // TAMIL-FOLD-1: a joiner in the query or in the name does not stop a match.
    func testJoinersInTheQueryOrTheNameAreIgnored() {
        let files = [f("\u{0B95}\u{0BCD}\u{0BB7}.md"), f("other.md")]
        XCTAssertEqual(QuickOpenMatcher.rank(files, query: "\u{0B95}\u{0BCD}\u{200D}\u{0BB7}").first?.file.relativePath, "\u{0B95}\u{0BCD}\u{0BB7}.md")
        let joined = [f("a\u{200C}b.md")]
        XCTAssertEqual(QuickOpenMatcher.rank(joined, query: "ab").count, 1)
    }

    func testPrecomposedAndCombinedTamilQueriesFindTheSameFile() {
        let files = [f("\u{0B95}\u{0BC6}\u{0BBE}.md")]
        XCTAssertEqual(QuickOpenMatcher.rank(files, query: "\u{0B95}\u{0BCA}").count, 1)
    }
}

