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
}
