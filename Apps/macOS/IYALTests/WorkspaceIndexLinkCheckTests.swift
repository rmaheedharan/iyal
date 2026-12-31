// covers: AC-WORK-006
// covers: AC-WORK-010
// covers: AC-WORK-011
// Check Links and Linked From through the per-file cache (WSINDEX-1): the same result with the cache, without it and after a
// change; the cache is only in the app's own storage folder.
import XCTest
import MarkdownParser
@testable import IYAL

final class WorkspaceIndexLinkCheckTests: XCTestCase {
    private var dirs: [URL] = []
    override func tearDownWithError() throws { for d in dirs { try? FileManager.default.removeItem(at: d) } }

    private func makeDir(_ name: String) throws -> URL {
        let d = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("iyal-wsi-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        dirs.append(d)
        return d
    }

    private func write(_ dir: URL, _ rel: String, _ text: String, age: TimeInterval = 600) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
        // An old file, so the cache may keep it (a file younger than two seconds is read again).
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: u.path)
    }

    private func files(_ dir: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() }

    func testTheResultIsTheSameWithTheCacheWithoutItAndAfterDeletingIt() throws {
        let ws = try makeDir("ws"), storage = try makeDir("app")
        try write(ws, "a.md", "# A\n[b](b.md#intro) [gone](nothing.md)\n")
        try write(ws, "b.md", "# Intro\ntext\n")
        let store = WorkspaceIndexStore(directory: storage)
        let plain = WorkspaceLinkCheck.run(root: ws, index: nil)
        let first = WorkspaceLinkCheck.run(root: ws, index: store)
        XCTAssertEqual(first.result.diagnostics, plain.result.diagnostics)
        XCTAssertEqual(first.result.diagnostics.map(\.problem), [.missingTarget])
        XCTAssertFalse(try files(storage).isEmpty, "the cache is written in app storage")
        let second = WorkspaceLinkCheck.run(root: ws, index: store)
        XCTAssertEqual(second, first)
        store.delete(root: PathKey.of(ws))
        XCTAssertEqual(WorkspaceLinkCheck.run(root: ws, index: store), first, "no cache: the same result")
        XCTAssertEqual(try files(ws), ["a.md", "b.md"], "nothing is written in the workspace")
    }

    func testAChangedFileIsSeenAndALinkedFromRunUsesTheCacheToo() throws {
        let ws = try makeDir("ws"), storage = try makeDir("app")
        try write(ws, "a.md", "# A\n[b](b.md)\n")
        try write(ws, "b.md", "# B\n")
        let store = WorkspaceIndexStore(directory: storage)
        XCTAssertEqual(WorkspaceLinkCheck.backlinks(root: ws, to: "b.md", index: store).links.map(\.document), ["a.md"])
        try write(ws, "a.md", "# A\nno links here any more, and a longer text\n")
        XCTAssertTrue(WorkspaceLinkCheck.backlinks(root: ws, to: "b.md", index: store).links.isEmpty, "the changed file is read again")
        try write(ws, "c.md", "[b](b.md)\n")
        XCTAssertEqual(WorkspaceLinkCheck.backlinks(root: ws, to: "b.md", index: store).links.map(\.document), ["c.md"])
    }

    func testTheOpenFileUsesItsUnsavedTextAndThatTextIsNeverCached() throws {
        let ws = try makeDir("ws"), storage = try makeDir("app")
        try write(ws, "a.md", "# A\nplain\n")
        let store = WorkspaceIndexStore(directory: storage)
        let live = WorkspaceLinkCheck.run(root: ws, live: { $0 == "a.md" ? "[x](missing.md)\n" : nil }, index: store)
        XCTAssertEqual(live.result.diagnostics.count, 1)
        let saved = WorkspaceLinkCheck.run(root: ws, index: store)
        XCTAssertTrue(saved.result.diagnostics.isEmpty, "the typed text did not leak into the cache")
    }

    // WSINDEX-F1: a forgotten workspace loses its cache.
    func testForgettingAWorkspaceRemovesItsCacheAndOnlyThat() throws {
        let one = try makeDir("one"), two = try makeDir("two"), storage = try makeDir("app")
        try write(one, "a.md", "# A\n")
        try write(two, "a.md", "# A\n")
        let store = WorkspaceIndexStore(directory: storage)
        _ = WorkspaceLinkCheck.run(root: one, index: store)
        _ = WorkspaceLinkCheck.run(root: two, index: store)
        XCTAssertEqual(try files(storage).count, 2)
        WorkspaceLinkCheck.forget(paths: [one.path], index: store)
        XCTAssertEqual(try files(storage).count, 1)
        WorkspaceLinkCheck.forget(paths: [one.path], index: store)   // again: nothing to remove, no failure
        XCTAssertEqual(try files(storage).count, 1)
    }
}
