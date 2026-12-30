// covers: AC-WORK-010
// covers: AC-WORK-017
// QOPEN-2: the list of recently opened documents. Pure rules and the JSON file format; no workspace is touched.
import XCTest
@testable import IYAL

final class RecentFilesTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/tmp/ws", isDirectory: true)
    private func f(_ rel: String) -> WorkspaceFile { WorkspaceFile(relativePath: rel, url: root.appendingPathComponent(rel)) }

    func testOpenedMovesAFileToTheTopWithoutACopy() {
        var r = RecentFiles()
        r.opened("a.md"); r.opened("b.md"); r.opened("c.md"); r.opened("a.md")
        XCTAssertEqual(r.paths, ["a.md", "c.md", "b.md"])
    }

    func testTheListKeepsTheNewestTen() {
        var r = RecentFiles()
        for i in 1...14 { r.opened("n\(i).md") }
        XCTAssertEqual(r.paths.count, 10)
        XCTAssertEqual(r.paths.first, "n14.md")
        XCTAssertEqual(r.paths.last, "n5.md")
        XCTAssertEqual(RecentFiles(paths: (1...30).map { "p\($0).md" }).paths.count, 10)
    }

    func testPresentLeavesOutMissingFiles() {
        let r = RecentFiles(paths: ["a.md", "gone.md", "b.md"])
        XCTAssertEqual(r.present(existing: ["a.md", "b.md", "z.md"]), ["a.md", "b.md"])
    }

    func testTamilNamesAreTheSameInEitherSpelling() {
        let composed = "\u{0BCA}.md", decomposed = "\u{0BC6}\u{0BBE}.md"   // two ways to write the same Tamil vowel
        var r = RecentFiles()
        r.opened(composed); r.opened(decomposed)
        XCTAssertEqual(r.paths.count, 1)
        XCTAssertEqual(r.present(existing: [composed]).count, 1)
    }

    func testRenameAndFolderMoveFollowTheList() {
        var r = RecentFiles(paths: ["a.md", "old/b.md", "old2/c.md"])
        r.renamed(from: "a.md", to: "z.md")
        r.renamed(from: "old", to: "new/old")
        XCTAssertEqual(r.paths, ["z.md", "new/old/b.md", "old2/c.md"])
    }

    func testTheFileFormatRoundTripsAndANewerFileIsNotUsed() throws {
        var lib = RecentFilesLibrary()
        lib.set(RecentFiles(paths: ["a.md", "b.md"]), for: "/ws")
        let back = RecentFilesLibrary.decoded(from: try lib.encoded())
        XCTAssertEqual(back.list(for: "/ws").paths, ["a.md", "b.md"])
        XCTAssertTrue(back.list(for: "/other").paths.isEmpty)
        let newer = Data(#"{"version":99,"lists":{"/ws":{"paths":["a.md"]}}}"#.utf8)
        XCTAssertFalse(RecentFilesLibrary.isReadable(newer))
        XCTAssertTrue(RecentFilesLibrary.decoded(from: newer).lists.isEmpty)
        XCTAssertFalse(RecentFilesLibrary.isReadable(Data("not json".utf8)))
    }

    func testEmptyQueryShowsPinsThenRecentThenTheRest() {
        let files = ["a.md", "b.md", "c.md", "d.md", "e.md"].map(f)
        let out = QuickOpenMatcher.rank(files, query: "", pinned: ["d.md"], recent: ["c.md", "d.md", "a.md"]).map(\.file.relativePath)
        XCTAssertEqual(out, ["d.md", "c.md", "a.md", "b.md", "e.md"])
    }

    func testRecentListIsIgnoredWhenSomethingIsTyped() {
        let files = ["a.md", "b.md", "bb.md"].map(f)
        let out = QuickOpenMatcher.rank(files, query: "b", pinned: [], recent: ["a.md"]).map(\.file.relativePath)
        XCTAssertEqual(out, ["b.md", "bb.md"])
    }

    func testRecentFilesThatAreNotInTheListingAreSkipped() {
        let files = ["a.md", "b.md"].map(f)
        XCTAssertEqual(QuickOpenMatcher.rank(files, query: "", recent: ["gone.md", "b.md"]).map(\.file.relativePath), ["b.md", "a.md"])
    }

    func testAtMostTenRecentFilesAreMovedUp() {
        let files = (1...15).map { f("f\($0).md") }
        let recent = (1...15).reversed().map { "f\($0).md" }   // 15 given: f15 is the newest, only the first 10 count
        let out = QuickOpenMatcher.rank(files, query: "", recent: recent).map(\.file.relativePath)
        XCTAssertEqual(Array(out.prefix(10)), (6...15).reversed().map { "f\($0).md" })
        XCTAssertEqual(out.count, 15)
        XCTAssertEqual(Array(out.suffix(5)), (1...5).map { "f\($0).md" })
    }
}
