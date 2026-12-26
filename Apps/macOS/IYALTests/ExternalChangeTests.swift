// covers: AC-WORK-006
// Changed on disk (SHIP-10): UXC-SHELL-01-X01, X02 (retry part), X04, X05, X13, X15; decision P-1 / D9(b).
// The app never writes over a version another app wrote unless the user chooses Keep My Version and saves.
// Unreadable file (M1-06, SHIP-10-F9): DR-K4-001; UXC-SHELL-01-X16, X17.
// Deleted banner at once and the 500 ms retry for a short "missing" state (M1-07, SHIP-10-F2, F10): X02, X05.
import XCTest
@testable import IYAL

@MainActor
final class ExternalChangeTests: XCTestCase {
    private func makeDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-x-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    private func write(_ dir: URL, _ rel: String, _ s: String) throws {
        try Data(s.utf8).write(to: dir.appendingPathComponent(rel))
    }

    private func onDisk(_ dir: URL, _ rel: String) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)
    }

    /// Opens `dir` and shows `rel`.
    private func openFile(_ dir: URL, _ rel: String) async throws -> WorkspaceModel {
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.select(try XCTUnwrap(model.files.first { $0.relativePath == rel }))
        XCTAssertEqual(model.selection?.relativePath, rel)
        return model
    }

    /// Runs a disk check and waits for the newest one. The live watcher may start its own check while this one
    /// runs; the newest check wins (older results are dropped), so wait until no newer check replaced it.
    private func check(_ model: WorkspaceModel) async {
        model.checkOpenDocument()
        while let task = model.diskCheckTask {
            await task.value
            if model.diskCheckTask == task { return }
        }
    }

    private func waitUntil(_ seconds: TimeInterval = 2, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    // MARK: Clean document (X01, P-1)

    /// P-1: no edits and no undo history: the window reloads by itself, says "Updated from disk" and announces it.
    func testCleanDocumentReloadsWithNotice() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")

        try write(dir, "a.md", "new from git")
        await check(model)
        XCTAssertEqual(model.text, "new from git")
        XCTAssertFalse(model.isEdited)
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.statusNotice, "Updated from disk")
        XCTAssertEqual(model.announcement?.text, "a.md updated from disk")
        XCTAssertEqual(model.textBeforeReload, "old", "P-1: the text before the reload stays reachable")
        XCTAssertEqual(try onDisk(dir, "a.md"), "new from git")

        model.undoReloadFromDisk()
        XCTAssertEqual(model.text, "old")
        XCTAssertTrue(model.isEdited, "the restored text is an unsaved edit; nothing is written")
        XCTAssertNil(model.textBeforeReload)
        XCTAssertEqual(try onDisk(dir, "a.md"), "new from git")
    }

    /// End to end with the real folder watcher: an edit by another app shows within 2 s (S24 timing).
    func testWatcherReloadsTheOpenFile() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "one")
        let model = try await openFile(dir, "a.md")
        try write(dir, "a.md", "two")
        let seen = await waitUntil { model.text == "two" }
        XCTAssertTrue(seen, "text is \(model.text)")
        XCTAssertEqual(model.statusNotice, "Updated from disk")
    }

    /// P-1: the user typed and undid, so the text is clean but has undo history: ask, do not reload.
    func testCleanDocumentWithUndoHistoryShowsBanner() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "old!"
        model.text = "old"
        XCTAssertFalse(model.isEdited)

        try write(dir, "a.md", "new")
        await check(model)
        XCTAssertEqual(model.text, "old")
        XCTAssertEqual(model.externalChange, .changed(diskText: "new", diskData: Data("new".utf8)))
        XCTAssertNil(model.statusNotice)

        model.reloadFromDisk()
        XCTAssertEqual(model.text, "new")
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.statusNotice, "Updated from disk")
        XCTAssertEqual(model.textBeforeReload, "old")
    }

    // MARK: Unsaved edits (AC-WORK-006: no silent overwrite)

    func testEditedDocumentKeepsEditsAndSaveDoesNotOverwrite() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "mine"

        try write(dir, "a.md", "theirs")
        await check(model)
        XCTAssertEqual(model.text, "mine")
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.externalChange, .changed(diskText: "theirs", diskData: Data("theirs".utf8)))

        model.save()
        await model.waitForSaves()
        XCTAssertEqual(try onDisk(dir, "a.md"), "theirs", "Save must not write over the other app's version")
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.text, "mine")
        XCTAssertTrue(model.isEdited)

        model.errorMessage = nil
        model.keepMyVersion()
        XCTAssertNil(model.externalChange)
        XCTAssertTrue(model.isEdited)
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(try onDisk(dir, "a.md"), "mine")
    }

    /// Save checks the disk itself, so a change the watcher has not reported yet is still caught.
    func testSaveCatchesAChangeBeforeTheWatcherReportsIt() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "mine"
        try write(dir, "a.md", "theirs")
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(try onDisk(dir, "a.md"), "theirs")
        XCTAssertEqual(model.text, "mine")
        XCTAssertNotNil(model.externalChange)
    }

    /// SHIP-10-F3: when the disk cannot be read, Save does not write; the edits and the Edited mark stay.
    func testSaveRefusedWhenDiskCannotBeRead() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "mine"
        let path = dir.appendingPathComponent("a.md").path
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
        model.save()
        await model.waitForSaves()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        XCTAssertEqual(try onDisk(dir, "a.md"), "old")
        XCTAssertEqual(model.text, "mine")
        XCTAssertTrue(model.isEdited)
        XCTAssertTrue(model.errorMessage?.contains("could not read the file on disk") == true, model.errorMessage ?? "")
    }

    /// Keep My Version on a clean window marks it Edited, so a later Save is the user's choice.
    func testKeepMyVersionOnCleanWindowMarksItEdited() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "same")
        let model = try await openFile(dir, "a.md")
        model.text = "x"
        model.text = "same"
        try write(dir, "a.md", "other")
        await check(model)
        model.keepMyVersion()
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.windowTitle, "a.md \u{2014} Edited")
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(try onDisk(dir, "a.md"), "same")
    }

    /// Reload with unsaved edits (after the view's confirmation): the edits stay reachable.
    func testReloadOverEditsKeepsThemReachable() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "mine"
        try write(dir, "a.md", "theirs")
        await check(model)
        model.reloadFromDisk()
        XCTAssertEqual(model.text, "theirs")
        XCTAssertFalse(model.isEdited)
        model.undoReloadFromDisk()
        XCTAssertEqual(model.text, "mine")
        XCTAssertTrue(model.isEdited)
    }

    /// Typing after a reload drops the restore point, so Undo Reload can never drop that typing.
    func testTypingAfterReloadDropsRestorePoint() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        try write(dir, "a.md", "new")
        await check(model)
        XCTAssertNotNil(model.textBeforeReload)
        model.text = "new and typed"
        XCTAssertNil(model.textBeforeReload)
    }

    /// The new content is not UTF-8: it cannot be shown, so only Keep My Version is possible; text is kept.
    func testBinaryChangeIsNotLoaded() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "text")
        let model = try await openFile(dir, "a.md")
        let bytes = Data([0xFF, 0xFE, 0x00, 0xC3])
        try bytes.write(to: dir.appendingPathComponent("a.md"))
        await check(model)
        XCTAssertEqual(model.text, "text")
        XCTAssertEqual(model.externalChange, .changed(diskText: nil, diskData: bytes))
        model.reloadFromDisk()
        XCTAssertEqual(model.text, "text", "nothing to reload")
    }

    // MARK: Own saves are not changes from outside

    func testOwnSaveIsNotReported() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "saved by me"
        model.save()
        await model.waitForSaves()
        XCTAssertFalse(model.isEdited)
        await check(model)
        _ = await waitUntil(1) { false }  // let the watcher event from the save pass
        XCTAssertNil(model.externalChange)
        XCTAssertNil(model.statusNotice)
        XCTAssertNil(model.announcement)
        XCTAssertEqual(model.text, "saved by me")
    }

    // MARK: Moved or deleted (X05, X13, X15)

    func testDeletedCleanFileKeepsCopyAndCloses() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "last on disk")
        let model = try await openFile(dir, "a.md")
        try FileManager.default.removeItem(at: dir.appendingPathComponent("a.md"))
        await check(model)
        XCTAssertEqual(model.externalChange, .deleted)
        XCTAssertEqual(model.text, "last on disk")
        XCTAssertEqual(model.announcement?.text, "a.md was moved or deleted")

        model.requestCloseDocument()
        XCTAssertNil(model.selection)
        XCTAssertNil(model.externalChange)
        XCTAssertNil(model.pendingAction)
    }

    func testDeletedEditedFileAsksAndSaveWritesItBack() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        model.text = "unsaved"
        try FileManager.default.removeItem(at: dir.appendingPathComponent("a.md"))
        await check(model)
        XCTAssertEqual(model.externalChange, .deleted)

        model.requestCloseDocument()
        XCTAssertEqual(model.pendingAction, .closeDocument)
        XCTAssertEqual(model.text, "unsaved")
        XCTAssertNil(model.resolvePending(.save))
        await model.waitForSaves()
        XCTAssertEqual(try onDisk(dir, "a.md"), "unsaved")
        XCTAssertNil(model.selection)
    }

    func testFileReplacedByFolderIsShownAsDeleted() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "text")
        let model = try await openFile(dir, "a.md")
        let url = dir.appendingPathComponent("a.md")
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        await check(model)
        XCTAssertEqual(model.externalChange, .deleted)
        XCTAssertEqual(model.text, "text")
    }

    /// A Git checkout that removes the file and puts the same bytes back clears the banner.
    func testFileBackAsItWasClearsBanner() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "same")
        let model = try await openFile(dir, "a.md")
        try FileManager.default.removeItem(at: dir.appendingPathComponent("a.md"))
        await check(model)
        XCTAssertEqual(model.externalChange, .deleted)
        try write(dir, "a.md", "same")
        await check(model)
        XCTAssertNil(model.externalChange)
    }

    /// M1-07 (SHIP-10-F10): a save that finds the file's folder gone shows the banner at once, without waiting for
    /// the watcher. Nothing is written, and the edits and the Edited mark stay.
    func testSaveShowsDeletedBannerAtOnceWhenTheFileIsGone() async throws {
        let dir = try makeDir()
        let sub = dir.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: false)
        try write(dir, "sub/a.md", "old")
        let model = try await openFile(dir, "sub/a.md")
        model.text = "mine"
        try FileManager.default.removeItem(at: sub)

        model.save()  // the banner must be there when the save ends
        await model.waitForSaves()
        XCTAssertEqual(model.externalChange, .deleted)
        XCTAssertEqual(model.announcement?.text, "a.md was moved or deleted")
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.text, "mine")
        XCTAssertTrue(model.isEdited)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sub.path), "the save must not make the folder again")

        let announced = model.announcement
        await check(model)
        XCTAssertEqual(model.externalChange, .deleted, "a later check keeps the banner")
        XCTAssertEqual(model.announcement, announced, "announced once")
    }

    /// Removes `rel` while a check runs and puts `text` back before the 500 ms retry (another app that removes the
    /// file and then writes the new one).
    private func removeAndPutBack(_ model: WorkspaceModel, _ dir: URL, _ rel: String, _ text: String) async throws {
        try FileManager.default.removeItem(at: dir.appendingPathComponent(rel))
        model.checkOpenDocument()
        try await Task.sleep(for: .milliseconds(150))  // the first read sees the file missing
        try write(dir, rel, text)
        while let task = model.diskCheckTask {
            await task.value
            if model.diskCheckTask == task { break }
        }
    }

    /// SHIP-10-F2 (X02): a file that is missing for a moment and comes back as it was shows no banner.
    func testShortMissingStateShowsNoBanner() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "same")
        let model = try await openFile(dir, "a.md")
        try await removeAndPutBack(model, dir, "a.md", "same")
        XCTAssertNil(model.externalChange)
        XCTAssertNil(model.announcement, "nothing to announce")
        XCTAssertEqual(model.text, "same")
    }

    /// SHIP-10-F2: remove-then-write by another app is a change, not a deletion: a clean window reloads.
    func testRemoveThenWriteReloadsCleanDocument() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "old")
        let model = try await openFile(dir, "a.md")
        try await removeAndPutBack(model, dir, "a.md", "new")
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.text, "new")
        XCTAssertEqual(model.announcement?.text, "a.md updated from disk")
    }

    // MARK: Unreadable file (M1-06)

    /// Takes away read permission; gives it back at teardown so the folder can be removed.
    private func makeUnreadable(_ dir: URL, _ rel: String) throws {
        let path = dir.appendingPathComponent(rel).path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        addTeardownBlock { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }
    }

    private func makeReadable(_ dir: URL, _ rel: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o644],
                                              ofItemAtPath: dir.appendingPathComponent(rel).path)
    }

    /// The banner says why (no permission), keeps the text, and goes away on Try Again once the file is fixed.
    func testUnreadableFileShowsBannerAndTryAgainClearsIt() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "mine")
        let model = try await openFile(dir, "a.md")
        try makeUnreadable(dir, "a.md")
        await check(model)
        XCTAssertEqual(model.externalChange, .unreadable(noPermission: true))
        XCTAssertEqual(model.text, "mine")
        XCTAssertEqual(model.announcement?.text, "a.md can\u{2019}t be read")

        try makeReadable(dir, "a.md")
        model.tryReadAgain()
        while let task = model.diskCheckTask {
            await task.value
            if model.diskCheckTask == task { break }
        }
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.text, "mine")
        XCTAssertEqual(try onDisk(dir, "a.md"), "mine")
    }

    /// Keep My Text hides the banner; later background checks do not bring it back until the file was readable.
    func testKeepMyTextHidesBannerUntilFileIsReadableAgain() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "mine")
        let model = try await openFile(dir, "a.md")
        model.text = "unsaved"
        try makeUnreadable(dir, "a.md")
        await check(model)
        XCTAssertEqual(model.externalChange, .unreadable(noPermission: true))

        model.keepMyText()
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.text, "unsaved")
        XCTAssertTrue(model.isEdited)
        await check(model)
        XCTAssertNil(model.externalChange, "no banner again for the same problem")

        try makeReadable(dir, "a.md")
        await check(model)
        XCTAssertNil(model.externalChange)
        try makeUnreadable(dir, "a.md")
        await check(model)
        XCTAssertEqual(model.externalChange, .unreadable(noPermission: true), "a new failure shows the banner")
    }

    /// Save on an unreadable file is refused (SHIP-10-F3); the banner comes back with the way out, even after
    /// Keep My Text, and the file is not changed.
    func testSaveOnUnreadableFileShowsBanner() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "on disk")
        let model = try await openFile(dir, "a.md")
        model.text = "unsaved"
        try makeUnreadable(dir, "a.md")
        await check(model)
        model.keepMyText()

        model.save()
        await model.waitForSaves()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.externalChange, .unreadable(noPermission: true))
        XCTAssertTrue(model.isEdited)
        try makeReadable(dir, "a.md")
        XCTAssertEqual(try onDisk(dir, "a.md"), "on disk")
    }

    /// Close with unsaved edits asks first; Don't Save closes and writes nothing.
    func testCloseUnreadableEditedFileAsksAndDontSaveWritesNothing() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "on disk")
        let model = try await openFile(dir, "a.md")
        model.text = "unsaved"
        try makeUnreadable(dir, "a.md")
        await check(model)

        model.requestCloseDocument()
        XCTAssertEqual(model.pendingAction, .closeDocument)
        XCTAssertNil(model.resolvePending(.dontSave))
        XCTAssertNil(model.selection)
        XCTAssertNil(model.externalChange)
        try makeReadable(dir, "a.md")
        XCTAssertEqual(try onDisk(dir, "a.md"), "on disk")
    }

    /// A clean document closes at once.
    func testCloseUnreadableCleanFileClosesAtOnce() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "on disk")
        let model = try await openFile(dir, "a.md")
        try makeUnreadable(dir, "a.md")
        await check(model)
        model.requestCloseDocument()
        XCTAssertNil(model.pendingAction)
        XCTAssertNil(model.selection)
    }

    // MARK: Announcements (X04) and banner text

    func testAtMostOneAnnouncementPerThreeSeconds() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "1")
        let model = try await openFile(dir, "a.md")
        try write(dir, "a.md", "2")
        await check(model)
        let first = model.announcement
        XCTAssertNotNil(first)
        try write(dir, "a.md", "3")
        await check(model)
        XCTAssertEqual(model.text, "3")
        XCTAssertEqual(model.announcement, first, "no second announcement inside 3 s")
    }

    /// Vignesh B1 (EXTCHG-DIRTY-001): with unsaved edits Reload always asks first; with no window to ask on it
    /// does nothing. Only a window without edits reloads at once.
    func testReloadWithEditsNeverSkipsTheQuestion() {
        typealias B = ExternalChangeBanner
        XCTAssertEqual(B.reloadStep(isEdited: true, hasKeyWindow: true, hasMainWindow: true), .confirmOnKeyWindow)
        XCTAssertEqual(B.reloadStep(isEdited: true, hasKeyWindow: false, hasMainWindow: true), .confirmOnMainWindow)
        XCTAssertEqual(B.reloadStep(isEdited: true, hasKeyWindow: false, hasMainWindow: false), .doNothing)
        for key in [true, false] {
            for main in [true, false] {
                XCTAssertEqual(B.reloadStep(isEdited: false, hasKeyWindow: key, hasMainWindow: main), .reloadNow)
            }
        }
    }

    func testBannerMessages() {
        let changed = ExternalChange.changed(diskText: "t", diskData: Data())
        XCTAssertTrue(ExternalChangeBanner.message(for: .deleted, name: "a.md", edited: false)
            .hasSuffix("This is a copy of what was last on disk."))
        XCTAssertTrue(ExternalChangeBanner.message(for: .deleted, name: "a.md", edited: true)
            .contains("unsaved changes are still here"))
        XCTAssertTrue(ExternalChangeBanner.message(for: changed, name: "a.md", edited: true)
            .contains("Your unsaved changes are kept"))
        XCTAssertTrue(ExternalChangeBanner.message(for: changed, name: "a.md", edited: false)
            .contains("Reloading clears the undo history"))
        XCTAssertTrue(ExternalChangeBanner.message(for: .changed(diskText: nil, diskData: Data()), name: "a.md",
                                                    edited: false).contains("not text IYAL can show"))
        let noPermission = ExternalChange.unreadable(noPermission: true)
        XCTAssertTrue(ExternalChangeBanner.message(for: noPermission, name: "a.md", edited: false)
            .contains("Sharing & Permissions"))
        XCTAssertTrue(ExternalChangeBanner.message(for: noPermission, name: "a.md", edited: true)
            .contains("Your unsaved changes are kept"))
        XCTAssertTrue(ExternalChangeBanner.message(for: .unreadable(noPermission: false), name: "a.md",
                                                    edited: false).hasSuffix("then choose Try Again."))
    }
}
