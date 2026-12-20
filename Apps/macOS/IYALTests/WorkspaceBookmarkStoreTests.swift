// covers: AC-WORK-010
// Reopen last folder (SHIP-07): FR-WS-006 (FR-WS-006-AC-001); UXC-SHELL-01-P06, P17..P19, R03; PR #6 item 4.
// Recent folders and their bookmarks live only in the store's own directory, never in the workspace.
import XCTest
@testable import IYAL

@MainActor
final class WorkspaceBookmarkStoreTests: XCTestCase {
    private func makeDir(_ name: String = UUID().uuidString) throws -> URL {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-b-\(UUID().uuidString)")
        let u = parent.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: parent) }
        return URL(fileURLWithPath: u.resolvingSymlinksInPath().path)
    }

    private func makeStore(_ dir: URL) -> WorkspaceBookmarkStore {
        WorkspaceBookmarkStore(directory: dir, coder: .plain)
    }

    /// Every entry name under `dir`, hidden ones included, with sizes, to prove nothing was added or changed.
    private func snapshot(_ dir: URL) throws -> [String: Int] {
        var out: [String: Int] = [:]
        let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey])!
        for case let u as URL in e {
            out[u.path] = (try u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
        }
        return out
    }

    func testRememberPersistsInStoreDirectoryOnlyAndReloads() throws {
        let storeDir = try makeDir("store")
        let ws = try makeDir("notes")
        try Data("# a\n".utf8).write(to: ws.appendingPathComponent("a.md"))
        let before = try snapshot(ws)

        let store = makeStore(storeDir)
        try store.remember(ws)

        XCTAssertEqual(try snapshot(ws), before, "nothing may be written into the workspace (AC-WORK-010)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeDir.appendingPathComponent("RecentFolders.json").path))
        XCTAssertFalse(store.fileURL.path.hasPrefix(ws.path + "/"))

        let reloaded = makeStore(storeDir)
        XCTAssertEqual(reloaded.recents.map(\.path), [ws.standardizedFileURL.path])
        XCTAssertEqual(reloaded.last?.name, "notes")
    }

    func testKeepsTenMostRecentFirstWithoutDuplicates() throws {
        let store = makeStore(try makeDir("store"))
        var folders: [URL] = []
        for i in 0..<12 {
            let f = try makeDir("f\(i)")
            folders.append(f)
            try store.remember(f)
        }
        try store.remember(folders[5])
        XCTAssertEqual(store.recents.count, WorkspaceBookmarkStore.limit)
        XCTAssertEqual(store.recents.first?.path, folders[5].path)
        XCTAssertEqual(store.recents.filter { $0.path == folders[5].path }.count, 1)
        XCTAssertFalse(store.recents.contains { $0.path == folders[0].path || $0.path == folders[1].path })
        XCTAssertEqual(store.recents[1].path, folders[11].path)
    }

    /// Vignesh N5: the same folder under another letter case is one entry (macOS APFS is case-insensitive).
    func testSameFolderInOtherCaseIsOneEntry() throws {
        let store = makeStore(try makeDir("store"))
        let ws = try makeDir("Notes")
        let otherCase = ws.deletingLastPathComponent().appendingPathComponent("NOTES")
        try store.remember(ws)
        try store.remember(otherCase)
        XCTAssertEqual(store.recents.count, 1)
    }

    func testClearMenuEmptiesAndPersists() throws {
        let storeDir = try makeDir("store")
        let store = makeStore(storeDir)
        try store.remember(try makeDir("a"))
        try store.clear()
        XCTAssertTrue(store.recents.isEmpty)
        XCTAssertTrue(makeStore(storeDir).recents.isEmpty)
    }

    func testUnreadableRecordMeansNoRecents() throws {
        let storeDir = try makeDir("store")
        try Data("not json".utf8).write(to: storeDir.appendingPathComponent(WorkspaceBookmarkStore.fileName))
        XCTAssertTrue(makeStore(storeDir).recents.isEmpty)
    }

    /// R03 with P17 and P19.
    func testLocateRevalidatesFolder() throws {
        let store = makeStore(try makeDir("store"))
        let ws = try makeDir("ws")
        try store.remember(ws)
        let entry = try XCTUnwrap(store.last)

        guard case .found(let url) = store.locate(entry) else { return XCTFail("expected found") }
        XCTAssertEqual(url.standardizedFileURL.path, ws.path)

        // Renamed: the path is gone, so it is reported as moved even if the bookmark could follow it.
        let renamed = ws.deletingLastPathComponent().appendingPathComponent("ws-renamed")
        try FileManager.default.moveItem(at: ws, to: renamed)
        XCTAssertEqual(store.locate(entry), .missing)

        // A file now sits at the old path (P19).
        try Data("x".utf8).write(to: ws)
        XCTAssertEqual(store.locate(entry), .notAFolder)

        try FileManager.default.removeItem(at: ws)
        try FileManager.default.removeItem(at: renamed)
        XCTAssertEqual(store.locate(entry), .missing)
    }

    /// P18: a folder on a disk that is not connected.
    func testFolderOnDisconnectedDiskIsUnavailable() throws {
        let store = makeStore(try makeDir("store"))
        let name = "IYAL-Absent-\(UUID().uuidString)"
        let entry = RecentFolder(path: "/Volumes/\(name)/notes", bookmark: Data())
        XCTAssertEqual(store.locate(entry), .unavailable(volume: name))
        XCTAssertEqual(WorkspaceBookmarkStore.volumeName(of: "/Users/me/notes"), nil)
    }

    func testLaunchRestoreIsClaimedOnceAndCanBeTurnedOff() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "iyal-test-\(UUID().uuidString)"))
        let store = makeStore(try makeDir("store"))
        XCTAssertTrue(store.claimLaunchRestore(defaults: defaults))
        XCTAssertFalse(store.claimLaunchRestore(defaults: defaults))

        defaults.set(false, forKey: WorkspaceBookmarkStore.restoreDefaultsKey)
        XCTAssertFalse(makeStore(try makeDir("store2")).claimLaunchRestore(defaults: defaults))
    }

    // MARK: Model

    /// FR-WS-006-AC-001: open a folder, "quit", and the next launch reopens it without asking.
    func testNextLaunchReopensLastFolder() async throws {
        let storeDir = try makeDir("store")
        let ws = try makeDir("ws")
        try Data("one".utf8).write(to: ws.appendingPathComponent("n.md"))
        let before = try snapshot(ws)

        let first = WorkspaceModel(recentStore: makeStore(storeDir))
        first.open(folder: ws)
        await first.loadTask?.value

        let relaunched = WorkspaceModel(recentStore: makeStore(storeDir))
        relaunched.openRecent(try XCTUnwrap(relaunched.recentFolders.first))
        await relaunched.recentTask?.value
        await relaunched.loadTask?.value
        XCTAssertEqual(relaunched.root?.standardizedFileURL.path, ws.path)
        XCTAssertEqual(relaunched.files.map(\.relativePath), ["n.md"])
        XCTAssertNil(relaunched.missingFolder)
        XCTAssertNil(relaunched.pendingAction)
        XCTAssertEqual(try snapshot(ws), before)
    }

    /// SHIP-07-F: the folder watcher (SHIP-08) can start a new listing while the first one runs. The first listing
    /// task then must not end before the folder is listed and remembered, or a relaunch finds no recent folder
    /// (the flaky macos-tsan failure of testNextLaunchReopensLastFolder in run 49848619579). `refresh()` here is
    /// exactly what the watcher calls.
    func testListingReplacedByWatcherRefreshStillRemembersFolder() async throws {
        let storeDir = try makeDir("store")
        let ws = try makeDir("ws")
        try Data("one".utf8).write(to: ws.appendingPathComponent("n.md"))

        let model = WorkspaceModel(recentStore: makeStore(storeDir))
        model.open(folder: ws)
        let firstListing = try XCTUnwrap(model.loadTask)
        model.refresh()
        await firstListing.value

        XCTAssertEqual(model.recentFolders.map(\.path), [ws.path])
        XCTAssertEqual(makeStore(storeDir).recents.map(\.path), [ws.path], "saved, so the next launch finds it")
        XCTAssertEqual(model.files.map(\.relativePath), ["n.md"])
        XCTAssertFalse(model.isLoading)
    }

    /// P17 at launch: shown in the window, nothing written, and Locate Folder opens the new place.
    func testMissingFolderAtLaunchShowsStateAndLocateOpens() async throws {
        let storeDir = try makeDir("store")
        let ws = try makeDir("ws")
        let first = WorkspaceModel(recentStore: makeStore(storeDir))
        first.open(folder: ws)
        await first.loadTask?.value
        let moved = ws.deletingLastPathComponent().appendingPathComponent("moved")
        try FileManager.default.moveItem(at: ws, to: moved)
        let before = try snapshot(moved)

        let relaunched = WorkspaceModel(recentStore: makeStore(storeDir))
        relaunched.openRecent(try XCTUnwrap(relaunched.recentFolders.first))
        await relaunched.recentTask?.value
        XCTAssertNil(relaunched.root)
        XCTAssertEqual(relaunched.missingFolder?.location, .missing)
        XCTAssertEqual(relaunched.missingFolder?.title, "Can\u{2019}t Find \u{201C}ws\u{201D}")
        XCTAssertEqual(relaunched.windowTitle, "ws")
        XCTAssertNil(relaunched.errorMessage, "R03: no dialog at launch")
        XCTAssertEqual(relaunched.recentFolders.count, 1, "P06: not removed silently")
        XCTAssertFalse(FileManager.default.fileExists(atPath: ws.path), "nothing recreated at the old path")
        XCTAssertEqual(try snapshot(moved), before)

        relaunched.requestOpen(folder: moved)  // what Locate Folder does with the picked folder
        await relaunched.loadTask?.value
        XCTAssertNil(relaunched.missingFolder)
        XCTAssertEqual(relaunched.root, moved)
        XCTAssertEqual(relaunched.recentFolders.first?.path, moved.standardizedFileURL.path)
    }

    /// Open Recent with a folder open: a missing entry is an alert; the open folder and its edits stay.
    func testOpenRecentMissingWhileFolderOpenKeepsWorkspace() async throws {
        let storeDir = try makeDir("store")
        let gone = try makeDir("gone")
        let ws = try makeDir("ws")
        try Data("one".utf8).write(to: ws.appendingPathComponent("n.md"))
        let model = WorkspaceModel(recentStore: makeStore(storeDir))
        model.open(folder: gone)
        await model.loadTask?.value
        model.open(folder: ws)
        await model.loadTask?.value
        model.select(try XCTUnwrap(model.files.first))
        model.text = "one edited"
        try FileManager.default.removeItem(at: gone)

        model.openRecent(try XCTUnwrap(model.recentFolders.first { $0.name == "gone" }))
        await model.recentTask?.value
        XCTAssertEqual(model.root, ws)
        XCTAssertNil(model.missingFolder)
        XCTAssertEqual(model.errorTitle, "Can\u{2019}t Find \u{201C}gone\u{201D}")
        XCTAssertEqual(model.text, "one edited")
        XCTAssertTrue(model.isEdited)
    }

    /// Yazhini R1: the real security-scoped bookmark, made and read inside the app that hosts these tests on the
    /// macOS runner. A relaunch is a new store reading the saved record.
    /// M1-35 (SBX-OFF-001): the app is no longer sandboxed. The product keeps security-scoped bookmarks (so a
    /// sandboxed build stays possible later), so this test now proves they still work without the sandbox.
    func testSecurityScopedBookmarkWorksInAppWithoutSandbox() throws {
        XCTAssertNil(ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"],
                     "SBX-OFF-001: the test host must be the app without the sandbox, as it is shipped")
        let storeDir = try makeDir("store")
        let ws = try makeDir("ws")
        try WorkspaceBookmarkStore(directory: storeDir).remember(ws)

        let relaunched = WorkspaceBookmarkStore(directory: storeDir)
        let entry = try XCTUnwrap(relaunched.last)
        XCTAssertFalse(entry.bookmark.isEmpty)
        guard case .found(let url) = relaunched.locate(entry) else { return XCTFail("expected found") }
        XCTAssertEqual(url.standardizedFileURL.path, ws.path)
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        XCTAssertNoThrow(try FileManager.default.contentsOfDirectory(atPath: url.path))
    }

    /// Yazhini R1: a stale bookmark is made again when the folder is opened.
    func testStaleBookmarkIsMadeAgainOnOpen() async throws {
        let staleCoder = BookmarkCoder(
            make: { Data("\(UUID().uuidString)|\($0.path)".utf8) },
            resolve: { data in
                let path = String(decoding: data, as: UTF8.self).split(separator: "|", maxSplits: 1)[1]
                return (URL(fileURLWithPath: String(path)), true)
            })
        let storeDir = try makeDir("store")
        let ws = try makeDir("ws")
        try WorkspaceBookmarkStore(directory: storeDir, coder: staleCoder).remember(ws)
        let store = WorkspaceBookmarkStore(directory: storeDir, coder: staleCoder)
        let old = try XCTUnwrap(store.last)

        let model = WorkspaceModel(recentStore: store)
        model.openRecent(old)
        await model.recentTask?.value
        await model.loadTask?.value
        XCTAssertEqual(model.root?.standardizedFileURL.path, ws.path)
        XCTAssertEqual(store.last?.path, old.path)
        XCTAssertNotEqual(store.last?.bookmark, old.bookmark, "a stale bookmark must be replaced")
        XCTAssertEqual(WorkspaceBookmarkStore(directory: storeDir).recents.first?.bookmark, store.last?.bookmark)
    }

    /// SHIP-07 review follow-up (SHIP-08): a folder enters Open Recent only after its listing succeeds, so a
    /// folder the app cannot read is not remembered.
    func testFolderIsRememberedOnlyAfterItsListingSucceeds() async throws {
        let storeDir = try makeDir("store")
        let ws = try makeDir("ws")
        let locked = try makeDir("locked")
        let model = WorkspaceModel(recentStore: makeStore(storeDir))
        model.open(folder: ws)
        XCTAssertTrue(model.recentFolders.isEmpty, "not before the listing finishes")
        await model.loadTask?.value
        XCTAssertEqual(model.recentFolders.map(\.name), ["ws"])

        XCTAssertEqual(chmod(locked.path, 0), 0)
        defer { chmod(locked.path, 0o755) }
        model.open(folder: locked)
        await model.loadTask?.value
        XCTAssertTrue(model.tree.rootUnreadable)
        XCTAssertEqual(model.recentFolders.map(\.name), ["ws"], "an unreadable folder is not remembered")
        XCTAssertEqual(makeStore(storeDir).recents.map(\.name), ["ws"])
    }

    /// SHIP-07 review follow-up 1 (Vignesh): a recent-folder check that ends after the user opened another
    /// folder does not replace it.
    func testLateRecentCheckDoesNotReplaceFolderOpenedMeanwhile() async throws {
        let storeDir = try makeDir("store")
        let old = try makeDir("old")
        let chosen = try makeDir("chosen")
        let first = WorkspaceModel(recentStore: makeStore(storeDir))
        first.open(folder: old)
        await first.loadTask?.value

        let model = WorkspaceModel(recentStore: makeStore(storeDir))
        model.openRecent(try XCTUnwrap(model.recentFolders.first))
        model.open(folder: chosen)  // the user chose a folder before the check finished
        await model.recentTask?.value
        await model.loadTask?.value
        XCTAssertEqual(model.root, chosen)
        XCTAssertNil(model.missingFolder)
        XCTAssertNil(model.pendingAction)
    }

    func testModelWithoutStoreRemembersNothing() throws {
        let model = WorkspaceModel()
        model.open(folder: try makeDir("ws"))
        XCTAssertTrue(model.recentFolders.isEmpty)
        model.restoreAtLaunch()
        XCTAssertNil(model.missingFolder)
    }
}
