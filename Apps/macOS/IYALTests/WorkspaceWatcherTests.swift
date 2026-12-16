// covers: AC-WORK-008
// Live folder updates (SHIP-08): FR-WS-002; UXC-SHELL-01-S24 (within 2 s, selection kept), which is related to
// AC-WORK-006 (the open-document notice and its tests are SHIP-10). The watcher writes nothing in the folder.
import CoreServices
import XCTest
@testable import IYAL

@MainActor
final class WorkspaceWatcherTests: XCTestCase {
    /// UXC-SHELL-01-S24: a change shows in the sidebar within 2 s of the change on disk.
    private static let limit: TimeInterval = 2

    private func makeDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-w-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    private func write(_ dir: URL, _ rel: String, _ s: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }

    private func paths(_ model: WorkspaceModel) -> [String] {
        model.tree.allFiles.map(\.relativePath)
    }

    /// Waits on the main actor until `condition` holds or `seconds` pass. Returns whether it held.
    private func waitUntil(_ seconds: TimeInterval = limit, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func openAndList(_ dir: URL) async -> WorkspaceModel {
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        return model
    }

    // MARK: Sidebar follows the disk (S24)

    func testFileAddedOutsideTheAppAppearsWithinTwoSeconds() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "a")
        let model = await openAndList(dir)
        XCTAssertEqual(paths(model), ["a.md"])

        let start = Date()
        try write(dir, "b.md", "b")
        let seen = await waitUntil { self.paths(model) == ["a.md", "b.md"] }
        XCTAssertTrue(seen, "sidebar is \(paths(model)) after \(Date().timeIntervalSince(start)) s")
    }

    func testRenameRemoveAndNewFolderAreShown() async throws {
        let dir = try makeDir()
        try write(dir, "keep.md", "k")
        try write(dir, "old.md", "o")
        try write(dir, "gone.md", "g")
        let model = await openAndList(dir)
        XCTAssertEqual(paths(model), ["gone.md", "keep.md", "old.md"])

        let fm = FileManager.default
        try fm.moveItem(at: dir.appendingPathComponent("old.md"), to: dir.appendingPathComponent("new.md"))
        try fm.removeItem(at: dir.appendingPathComponent("gone.md"))
        try write(dir, "notes/inside.md", "i")
        let seen = await waitUntil { self.paths(model) == ["notes/inside.md", "keep.md", "new.md"] }
        XCTAssertTrue(seen, "sidebar is \(paths(model))")
        XCTAssertEqual(model.tree.nodes.first?.kind, .folder, "folders first (S03)")
    }

    /// S24: the selection, the open document and its unsaved text stay; the list is never cleared or shown as
    /// loading while it is listed again.
    func testSelectionAndOpenDocumentStayWhileTheListUpdates() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "a")
        try write(dir, "z.md", "z")
        let model = await openAndList(dir)
        model.select(try XCTUnwrap(model.files.last))
        model.text = "z edited"
        let selected = model.sidebarSelection
        XCTAssertEqual(selected, "z.md")

        try write(dir, "m.md", "m")
        var sawEmptyOrLoading = false
        let seen = await waitUntil {
            if model.isLoading || model.tree.nodes.isEmpty { sawEmptyOrLoading = true }
            return self.paths(model) == ["a.md", "m.md", "z.md"]
        }
        XCTAssertTrue(seen, "sidebar is \(paths(model))")
        XCTAssertFalse(sawEmptyOrLoading, "rows must stay while the folder is listed again")
        XCTAssertEqual(model.sidebarSelection, selected)
        XCTAssertEqual(model.selection?.relativePath, "z.md")
        XCTAssertEqual(model.text, "z edited")
        XCTAssertTrue(model.isEdited)
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("z.md"), encoding: .utf8), "z",
                       "an update never saves")
    }

    /// Git and other tools write inside `.git` all the time; the sidebar does not show it, so it is not listed again.
    func testChangesInsideHiddenFoldersDoNotRelist() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "a")
        try write(dir, ".git/HEAD", "ref: refs/heads/main\n")
        let model = await openAndList(dir)
        _ = await waitUntil(1) { false }  // let any event from the setup pass
        let before = model.liveRefreshCount

        for i in 0..<5 { try write(dir, ".git/objects/\(i)/obj", "\(i)") }
        _ = await waitUntil(1.5) { false }
        XCTAssertEqual(model.liveRefreshCount, before)
        XCTAssertEqual(paths(model), ["a.md"])

        try write(dir, "b.md", "b")  // the watcher still works afterwards
        let seen = await waitUntil { self.paths(model) == ["a.md", "b.md"] }
        XCTAssertTrue(seen, "sidebar is \(paths(model))")
    }

    /// After Open Folder, changes in the previous folder no longer touch the sidebar.
    func testOpeningAnotherFolderStopsWatchingTheOldOne() async throws {
        let a = try makeDir()
        let b = try makeDir()
        try write(a, "a.md", "a")
        try write(b, "b.md", "b")
        let model = await openAndList(a)
        weak var oldWatcher = model.watcher
        XCTAssertNotNil(oldWatcher)
        model.open(folder: b)
        await model.loadTask?.value
        XCTAssertNil(oldWatcher, "the old folder's stream must be released (Vignesh N2)")
        XCTAssertNotNil(model.watcher)
        _ = await waitUntil(1) { false }
        let before = model.liveRefreshCount

        try write(a, "late.md", "x")
        _ = await waitUntil(1.5) { false }
        XCTAssertEqual(model.root, b)
        XCTAssertEqual(paths(model), ["b.md"])
        XCTAssertEqual(model.liveRefreshCount, before)
    }

    // MARK: Event filter

    func testOnlyEventsInsideHiddenFoldersAreSkipped() {
        let root = "/Users/u/ws"
        let none = FSEventStreamEventFlags(0)
        XCTAssertFalse(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws/.git/objects/"], flags: [none], realRoot: root))
        XCTAssertFalse(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws/notes/.cache/x/"], flags: [none], realRoot: root))
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws/"], flags: [none], realRoot: root))
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws"], flags: [none], realRoot: root))
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws/notes/"], flags: [none], realRoot: root))
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws/a.b/"], flags: [none], realRoot: root))
        // A path that is not plainly below the root is unclear, so it refreshes.
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/wsx/.git/"], flags: [none], realRoot: root))
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/other/.git/"], flags: [none], realRoot: root))
        // One visible change among hidden ones refreshes.
        XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: ["/Users/u/ws/.git/", "/Users/u/ws/notes/"],
                                                    flags: [none, none], realRoot: root))
        XCTAssertFalse(WorkspaceWatcher.needsRefresh(paths: [], flags: [], realRoot: root))
    }

    func testDroppedOrRootEventsAlwaysRefresh() {
        let root = "/Users/u/ws"
        let hidden = "/Users/u/ws/.git/"
        for raw in [kFSEventStreamEventFlagMustScanSubDirs, kFSEventStreamEventFlagUserDropped,
                    kFSEventStreamEventFlagKernelDropped, kFSEventStreamEventFlagRootChanged,
                    kFSEventStreamEventFlagMount, kFSEventStreamEventFlagUnmount] {
            XCTAssertTrue(WorkspaceWatcher.needsRefresh(paths: [hidden], flags: [FSEventStreamEventFlags(raw)],
                                                        realRoot: root), "flag \(raw)")
        }
    }

    // MARK: Nothing written in the folder (AC-WORK-008, M0-19 method)

    /// The same outside changes are made in two identical repositories; only one is open in the app. The app's
    /// folder must end with exactly the changes of the other one: the watcher adds no file, attribute or time.
    func testWatchingAddsNothingBeyondTheOutsideChange() async throws {
        let fx = try IsolationFixture.make()
        defer { fx.remove() }
        let appBefore = try WorkspaceIsolationProbe.snapshot(fx.app)
        let baseBefore = try WorkspaceIsolationProbe.snapshot(fx.withoutApp)

        var model: WorkspaceModel? = await openAndList(fx.app)
        for root in [fx.app, fx.withoutApp] {
            try write(root, "added.md", "new\n")
            try FileManager.default.moveItem(at: root.appendingPathComponent("notes/2.md"),
                                             to: root.appendingPathComponent("notes/two.md"))
            try FileManager.default.removeItem(at: root.appendingPathComponent("notes/10.md"))
        }
        let seen = await waitUntil {
            let p = model.map(self.paths) ?? []
            return p.contains("added.md") && p.contains("notes/two.md") && !p.contains("notes/10.md")
        }
        XCTAssertTrue(seen, "sidebar is \(model.map(paths) ?? [])")
        _ = await waitUntil(0.5) { false }
        XCTAssertTrue(model?.requestClose() ?? false)
        model = nil

        let appChanges = WorkspaceIsolationProbe.changes(from: appBefore, to: try WorkspaceIsolationProbe.snapshot(fx.app))
        let baseChanges = WorkspaceIsolationProbe.changes(
            from: baseBefore, to: try WorkspaceIsolationProbe.snapshot(fx.withoutApp))
        XCTAssertFalse(baseChanges.isEmpty, "the outside change must show in the check")
        XCTAssertEqual(Set(appChanges.map(\.description)).subtracting(baseChanges.map(\.description)), [],
                       "the app added changes")
        XCTAssertEqual(Set(baseChanges.map(\.description)).subtracting(appChanges.map(\.description)), [])
        XCTAssertEqual(try fx.status(fx.app), try fx.status(fx.withoutApp))
    }
}
