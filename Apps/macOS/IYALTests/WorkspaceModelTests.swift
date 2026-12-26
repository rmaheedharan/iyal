// covers: AC-DOC-006
// covers: AC-WORK-002
// Unsaved edits (SHIP-05): UXC-EDIT-01 E01, E02, S01..S06, L01..L05, F01, F02.
import AppKit
import Synchronization
import XCTest
@testable import IYAL

@MainActor
final class WorkspaceModelTests: XCTestCase {
    private func makeDir() throws -> URL {
        let u = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-m-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func write(_ dir: URL, _ rel: String, _ s: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }

    /// UXC-EDIT-01-L03: Open Folder with edits asks; Cancel keeps the folder and text, Save writes and then opens.
    func testOpenFolderAsksWhileEdited() async throws {
        let a = try makeDir()
        let b = try makeDir()
        defer { try? FileManager.default.removeItem(at: a); try? FileManager.default.removeItem(at: b) }
        try write(a, "n.md", "one")

        let model = WorkspaceModel()
        model.open(folder: a)
        await model.loadTask?.value
        model.select(try XCTUnwrap(model.files.first))
        model.text = "one edited"
        XCTAssertTrue(model.isEdited)

        model.requestOpen(folder: b)
        XCTAssertEqual(model.pendingAction, .openFolder(b))
        XCTAssertEqual(model.root, a)
        XCTAssertNil(model.errorMessage)

        XCTAssertNil(model.resolvePending(.cancel))
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(model.root, a)
        XCTAssertEqual(model.text, "one edited")
        XCTAssertTrue(model.isEdited)

        model.requestOpen(folder: b)
        XCTAssertNil(model.resolvePending(.save))
        await model.waitForSaves()
        XCTAssertEqual(model.root, b)
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(try String(contentsOf: a.appendingPathComponent("n.md"), encoding: .utf8), "one edited")
    }

    /// AC-WORK-002 (PR #6 item 7): opening an existing folder shows its documents and assets, in a tree,
    /// and changes no byte or modification date. Listing is asynchronous (PR #6 item 5).
    func testOpenShowsTreeWithoutRewritingContents() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "README.md", "# Hello\r\n")
        try write(dir, "notes/2.md", "two")
        try write(dir, "notes/10.md", "ten")
        try write(dir, "assets/logo.svg", "<svg/>")
        let urls = ["README.md", "notes/2.md", "notes/10.md", "assets/logo.svg"].map { dir.appendingPathComponent($0) }
        let before = try urls.map { (try Data(contentsOf: $0),
                                     try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }

        let model = WorkspaceModel()
        model.open(folder: dir)
        XCTAssertTrue(model.isLoading)
        await model.loadTask?.value
        XCTAssertFalse(model.isLoading)

        XCTAssertEqual(model.tree.nodes.map(\.name), ["assets", "notes", "README.md"])
        XCTAssertEqual(model.tree.nodes[0].children?.map(\.name), ["logo.svg"])
        XCTAssertEqual(model.tree.nodes[1].children?.map(\.name), ["2.md", "10.md"])
        XCTAssertEqual(model.files.map(\.relativePath), ["notes/2.md", "notes/10.md", "README.md"])

        model.selectRow("notes/10.md")
        XCTAssertEqual(model.selection?.relativePath, "notes/10.md")
        XCTAssertEqual(model.text, "ten")

        let after = try urls.map { (try Data(contentsOf: $0),
                                    try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }
        XCTAssertEqual(after.map(\.0), before.map(\.0))
        XCTAssertEqual(after.map(\.1), before.map(\.1))
    }

    /// UXC-SHELL-01-S22: selecting a folder selects the row only; the open document stays.
    func testSelectingFolderKeepsDocument() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "a.md", "A")
        try write(dir, "sub/b.md", "B")
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("a.md")
        model.selectRow("sub")
        XCTAssertEqual(model.sidebarSelection, "sub")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertEqual(model.text, "A")
    }

    /// UXC-SHELL-01-S06: other file types select to a placeholder and are never read or saved.
    func testNonMarkdownFileSelectsToPlaceholder() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "pic.png", "not really a png")
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("pic.png")
        XCTAssertEqual(model.selection?.relativePath, "pic.png")
        XCTAssertFalse(model.selectionIsMarkdown)
        XCTAssertFalse(model.isEdited)
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("pic.png")), Data("not really a png".utf8))
    }

    // MARK: SHIP-05 unsaved edits (UXC-EDIT-01)

    private func openEdited(_ files: [String: String], select rel: String, edit: String) async throws -> (URL, WorkspaceModel) {
        let dir = try makeDir()
        for (k, v) in files { try write(dir, k, v) }
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow(rel)
        XCTAssertEqual(model.selection?.relativePath, rel, "setup: the file must be listed and open before the edit")
        model.text = edit
        return (dir, model)
    }

    private func stamp(_ url: URL) throws -> (Data, Date?) {
        (try Data(contentsOf: url), try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
    }

    /// E01, E02: the title shows "— Edited"; undoing back to the saved text clears it, and so does a save.
    func testEditedMarkFollowsText() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.windowTitle, "a.md \u{2014} Edited")
        model.text = "A"
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(model.windowTitle, "a.md")
        model.text = "AC"
        model.save()
        await model.waitForSaves()
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(model.windowTitle, "a.md")
    }

    /// S01: exact sheet text; the name is the one the window title shows.
    func testSheetText() async throws {
        let (dir, model) = try await openEdited(["sub/b.md": "B"], select: "sub/b.md", edit: "B!")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(model.unsavedSheetTitle, "Do you want to save the changes you made to \u{201C}sub/b.md\u{201D}?")
        XCTAssertEqual(WorkspaceModel.unsavedSheetMessage, "Your changes will be lost if you don\u{2019}t save them.")
    }

    /// L01, S04: picking another file asks; the sidebar keeps the edited file; Cancel changes nothing.
    func testSwitchAsksAndCancelKeepsEverything() async throws {
        let (dir, model) = try await openEdited(["a.md": "A", "b.md": "B"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        let before = try stamp(dir.appendingPathComponent("a.md"))
        model.selectRow("b.md")
        XCTAssertEqual(model.pendingAction, .selectFile(WorkspaceFile(relativePath: "b.md", url: dir.appendingPathComponent("b.md"))))
        XCTAssertEqual(model.sidebarSelection, "a.md")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertNil(model.errorMessage)

        XCTAssertNil(model.resolvePending(.cancel))
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(model.sidebarSelection, "a.md")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertEqual(model.text, "A edited")
        XCTAssertTrue(model.isEdited)
        let after = try stamp(dir.appendingPathComponent("a.md"))
        XCTAssertEqual(after.0, before.0)
        XCTAssertEqual(after.1, before.1)
    }

    /// L01: picking the file that is already open does nothing.
    func testPickingOpenFileDoesNotAsk() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.selectRow("a.md")
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(model.text, "A edited")
    }

    /// S02: Save writes the file, then the new file opens and is selected.
    func testSwitchSaveWritesThenOpens() async throws {
        let (dir, model) = try await openEdited(["a.md": "A", "b.md": "B"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.selectRow("b.md")
        XCTAssertNil(model.resolvePending(.save))
        await model.waitForSaves()
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.md"), encoding: .utf8), "A edited")
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertEqual(model.sidebarSelection, "b.md")
        XCTAssertEqual(model.text, "B")
        XCTAssertFalse(model.isEdited)
    }

    /// S03: Don't Save drops the edits, leaves the file's bytes and date alone, and opens the new file.
    func testSwitchDontSaveLeavesDiskUntouched() async throws {
        let (dir, model) = try await openEdited(["a.md": "A", "b.md": "B"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        let before = try stamp(dir.appendingPathComponent("a.md"))
        model.selectRow("b.md")
        XCTAssertNil(model.resolvePending(.dontSave))
        let after = try stamp(dir.appendingPathComponent("a.md"))
        XCTAssertEqual(after.0, before.0)
        XCTAssertEqual(after.1, before.1)
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertEqual(model.text, "B")
        XCTAssertFalse(model.isEdited)
    }

    /// S06: while one action waits for an answer, another losing action is ignored.
    func testSecondLosingActionIgnoredWhileAsking() async throws {
        let (dir, model) = try await openEdited(["a.md": "A", "b.md": "B", "c.md": "C"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.selectRow("b.md")
        let waiting = model.pendingAction
        model.selectRow("c.md")
        XCTAssertFalse(model.requestClose())
        model.requestOpen(folder: dir.deletingLastPathComponent())
        XCTAssertEqual(model.pendingAction, waiting)
        XCTAssertEqual(model.sidebarSelection, "a.md")
    }

    /// L02: closing asks only when edited; Save or Don't Save tells the window to close.
    func testCloseAsksOnlyWhenEdited() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(model.requestClose())
        XCTAssertEqual(model.pendingAction, .closeWindow)
        XCTAssertNil(model.resolvePending(.cancel))
        XCTAssertTrue(model.isEdited)

        XCTAssertFalse(model.requestClose())
        XCTAssertEqual(model.resolvePending(.dontSave), .closeWindow)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.md"), encoding: .utf8), "A")
        XCTAssertFalse(model.isEdited)
        XCTAssertTrue(model.requestClose())
        XCTAssertNil(model.pendingAction)
    }

    /// S02, F01, F02: a failed save keeps the edits and the mark, cancels the action and shows the save error.
    func testFailedSaveKeepsEditsAndCancelsAction() async throws {
        let (dir, model) = try await openEdited(["a.md": "A", "b.md": "B"], select: "a.md", edit: "A edited")
        let fm = FileManager.default
        let file = dir.appendingPathComponent("a.md")
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            try? fm.removeItem(at: dir)
        }
        model.selectRow("b.md")
        XCTAssertNil(model.resolvePending(.save))
        await model.waitForSaves()
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertEqual(model.sidebarSelection, "a.md")
        XCTAssertEqual(model.text, "A edited")
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.errorTitle, "The document \u{201C}a.md\u{201D} could not be saved.")
        XCTAssertTrue(model.errorMessage?.hasSuffix("Your changes are still in the window.") ?? false)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "A")

        model.errorMessage = nil
        XCTAssertFalse(model.requestClose())
        XCTAssertNil(model.resolvePending(.save), "a failed save must not close the window")
        await model.waitForSaves()
    }

    /// SHIP-06-F: the folder watcher (SHIP-08) can start a new listing while the first one runs, for example after
    /// the test's own file writes. Awaiting the first listing must still give a listed sidebar, so the file can be
    /// selected, edited and a failed save reported. Before SHIP-07-F the first task ended early with an empty
    /// sidebar: selection stayed nil and no save error was shown (flaky failure of
    /// testFailedSaveKeepsEditsAndCancelsAction in run 49871940798). `refresh()` here is exactly what the watcher calls.
    func testFailedSaveAfterWatcherRefreshDuringFirstListing() async throws {
        let dir = try makeDir()
        try write(dir, "a.md", "A")
        try write(dir, "b.md", "B")
        let model = WorkspaceModel()
        model.open(folder: dir)
        let firstListing = try XCTUnwrap(model.loadTask)
        model.refresh()
        await firstListing.value

        XCTAssertEqual(model.files.map(\.relativePath), ["a.md", "b.md"])
        model.selectRow("a.md")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        model.text = "A edited"
        XCTAssertTrue(model.isEdited)

        let fm = FileManager.default
        let file = dir.appendingPathComponent("a.md")
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            try? fm.removeItem(at: dir)
        }
        model.selectRow("b.md")
        XCTAssertEqual(model.pendingAction, .selectFile(try XCTUnwrap(model.files.last)))
        XCTAssertNil(model.resolvePending(.save))
        await model.waitForSaves()
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.errorTitle, "The document \u{201C}a.md\u{201D} could not be saved.")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "A")
    }

    /// L04: quit answers.
    func testQuitDecision() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        let quit = Quit([model])
        let cancelled = await quit.run(.cancel)
        XCTAssertFalse(cancelled)
        XCTAssertTrue(model.isEdited)
        let dropped = await quit.run(.dontSave)
        XCTAssertTrue(dropped)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.md"), encoding: .utf8), "A")
        let saved = await quit.run(.save)
        XCTAssertTrue(saved)
        XCTAssertEqual(quit.asked, 3)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.md"), encoding: .utf8), "A edited")
    }

    /// L05: each window has its own model; edits in one do not mark or block the other.
    func testWindowsAreIndependent() async throws {
        let (dir, edited) = try await openEdited(["a.md": "A"], select: "a.md", edit: "A edited")
        defer { try? FileManager.default.removeItem(at: dir) }
        let other = WorkspaceModel()
        other.open(folder: dir)
        await other.loadTask?.value
        other.selectRow("a.md")
        XCTAssertTrue(edited.isEdited)
        XCTAssertFalse(other.isEdited)
        XCTAssertTrue(other.requestClose())
    }

    // MARK: Save through the engine (M1-22; AC-DOC-006, FR-EXP-001)

    /// Save goes through the engine: the bytes on disk are the window text's bytes, the BOM, CRLF and unknown
    /// constructs outside the edit are kept, reopening gives the same bytes, and the engine counts it as saved.
    func testSaveGoesThroughTheEngineAndReopenGivesTheSameBytes() async throws {
        let original = "\u{FEFF}---\r\nt: x\r\n---\r\n:::note\r\nதமிழ்\r\n:::\r\n"
        let (dir, model) = try await openEdited(["e.md": original], select: "e.md", edit: original)
        defer { try? FileManager.default.removeItem(at: dir) }
        let edited = original.replacingOccurrences(of: "தமிழ்", with: "தமிழ் இயல்")
        model.text = edited
        XCTAssertTrue(model.isEdited)
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)
        XCTAssertFalse(model.engineIsDirty)
        let url = dir.appendingPathComponent("e.md")
        XCTAssertEqual(try Data(contentsOf: url), Data(edited.utf8))

        let reopened = WorkspaceModel()
        reopened.open(folder: dir)
        await reopened.loadTask?.value
        reopened.selectRow("e.md")
        XCTAssertEqual(Data(reopened.text.utf8), Data(edited.utf8))
        XCTAssertEqual(try Data(contentsOf: url), Data(edited.utf8), "opening writes nothing")
    }

    /// Vignesh PR 112 B1: in a file with a byte order mark, typing before the invisible U+FEFF, or Select All and
    /// typing, saves, and the 3 mark bytes stay first on disk.
    func testTypingAtTheStartOfABOMFileSavesAndKeepsTheMark() async throws {
        let bom = "\u{FEFF}"
        let (dir, model) = try await openEdited(["b.md": bom + "# T\n"], select: "b.md", edit: "x" + bom + "# T\n")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("b.md")
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(try Data(contentsOf: url), Data((bom + "x# T\n").utf8), "exactly one mark, first")

        model.text = "bye\n"   // Select All and type: the window text no longer holds the mark
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(try Data(contentsOf: url), Data((bom + "bye\n").utf8))
    }

    /// The engine refuses text with a NUL character: nothing is written, the text and the Edited mark stay, and
    /// the alert says why in plain words. Removing it and saving works.
    func testEngineRefusalKeepsTheTextAndTheFile() async throws {
        let (dir, model) = try await openEdited(["n.md": "ab\n"], select: "n.md", edit: "a\u{0}b\n")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("n.md")
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(model.errorTitle, "The document \u{201C}n.md\u{201D} could not be saved.")
        XCTAssertTrue(model.errorMessage?.contains("NUL") ?? false)
        XCTAssertTrue(model.errorMessage?.hasSuffix("Your changes are still in the window.") ?? false)
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.text, "a\u{0}b\n")
        XCTAssertEqual(try Data(contentsOf: url), Data("ab\n".utf8))

        model.errorMessage = nil
        model.text = "abc\n"
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try Data(contentsOf: url), Data("abc\n".utf8))
        XCTAssertFalse(model.isEdited)
    }

    /// Don't Save and a reload put the engine back on the disk bytes; the next save starts from there.
    func testDontSaveResetsTheEngineToTheSavedBytes() async throws {
        let (dir, model) = try await openEdited(["a.md": "A\r\n", "b.md": "B"], select: "a.md", edit: "A edited\r\n")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.selectRow("b.md")
        XCTAssertNil(model.resolvePending(.dontSave))
        XCTAssertFalse(model.engineIsDirty)
        model.selectRow("a.md")
        model.text = "A again\r\n"
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("a.md")), Data("A again\r\n".utf8))
    }

    /// M1-22 / M1-22-F2: each change of the window text is one typed edit in the engine at once, not at Save. The
    /// engine's bytes follow every keystroke, one undo step each, and a refused edit leaves them as they were.
    func testEveryChangeIsATypedEditInTheEngineBeforeSave() async throws {
        let (dir, model) = try await openEdited(["t.md": "ab\n"], select: "t.md", edit: "ab\n")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertFalse(model.engineIsDirty)
        let start = try XCTUnwrap(model.document).undoDepth
        model.text = "abc\n"
        model.text = "abcd\n"
        let doc = try XCTUnwrap(model.document)
        XCTAssertEqual(doc.bytes, Array("abcd\n".utf8))
        XCTAssertEqual(doc.undoDepth, start + 2, "one typed edit per change")
        XCTAssertTrue(model.engineIsDirty)
        XCTAssertNil(model.engineRefusal)

        model.text = "abcd\u{0}\n"   // refused: the engine keeps the last good bytes, the window keeps the text
        XCTAssertNotNil(model.engineRefusal)
        XCTAssertEqual(try XCTUnwrap(model.document).bytes, Array("abcd\n".utf8))
        XCTAssertEqual(model.text, "abcd\u{0}\n")
        model.text = "abcde\n"
        XCTAssertNil(model.engineRefusal)
        XCTAssertEqual(try XCTUnwrap(model.document).bytes, Array("abcde\n".utf8))

        // Opening and saving with no edit changes no byte (AC-DOC-007).
        model.save()
        await model.waitForSaves()
        XCTAssertFalse(model.engineIsDirty)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("t.md")), Data("abcde\n".utf8))
    }

    // MARK: Save off the main actor (M1-22-F2; AC-DOC-006, AC-WORK-006, UXC-EDIT-01-S02, L04)

    /// Holds every save of a model just before its swap until `open()`, so a test can act while the save runs.
    private final class Gate: Sendable {
        private let started = DispatchSemaphore(value: 0)
        private let mayGo = DispatchSemaphore(value: 0)
        private let log = Mutex<[Bool]>([])
        /// For each save, whether it ran on the main thread.
        var savesOnMainThread: [Bool] { log.withLock { $0 } }

        func hold() -> SafeSave {
            SafeSave(beforeSwap: { [self] _ in
                log.withLock { $0.append(Thread.isMainThread) }
                started.signal()
                if mayGo.wait(timeout: .now() + 20) == .timedOut { throw CocoaError(.fileWriteUnknown) }
            })
        }

        /// Lets one save go on (now or when it gets here).
        func open() { mayGo.signal() }

        /// Returns when a save has staged its bytes and waits. Off the main thread, so the main actor stays free.
        func waitUntilStaged() async -> Bool {
            await withCheckedContinuation { done in
                DispatchQueue.global().async { done.resume(returning: self.started.wait(timeout: .now() + 20) == .success) }
            }
        }
    }

    /// Runs the app's quit guard on these models with a fixed answer. Returns whether the app would quit.
    @MainActor private final class Quit {
        let delegate = AppDelegate()
        let coordinators: [WindowCoordinator]
        private(set) var asked = 0
        private(set) var waited = false

        init(_ models: [WorkspaceModel]) {
            let registry = delegate.registry
            coordinators = models.map { WindowCoordinator(model: $0, registry: registry) }
            coordinators.forEach(registry.add)
        }

        func run(_ choice: UnsavedChoice, whileWaiting: () -> Void = {}) async -> Bool {
            delegate.askUnsaved = { [unowned self] _ in asked += 1; return choice }
            let (answers, answer) = AsyncStream.makeStream(of: Bool.self)
            delegate.replyToQuit = { answer.yield($0) }
            switch delegate.applicationShouldTerminate(NSApplication.shared) {
            case .terminateNow: return true
            case .terminateLater:
                waited = true
                whileWaiting()
                for await quits in answers { return quits }
                return false
            default: return false
            }
        }
    }

    private func disk(_ dir: URL, _ rel: String) throws -> String {
        try String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)
    }

    private func gated(_ files: [String: String], select rel: String, edit: String) async throws -> (URL, WorkspaceModel, Gate) {
        let (dir, model) = try await openEdited(files, select: rel, edit: edit)
        let gate = Gate()
        model.makeSafeSave = { gate.hold() }
        return (dir, model, gate)
    }

    /// Typing goes on while the save runs off the main thread. The disk gets the text as it was at Save; what was
    /// typed after it stays in the window and stays marked Edited, and the next save writes it.
    func testTypingDuringASaveIsKeptAndStaysEdited() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        XCTAssertTrue(model.isSaving)
        let staged = await gate.waitUntilStaged()
        XCTAssertTrue(staged)
        XCTAssertTrue(model.isEdited, "not proven yet")
        XCTAssertEqual(try disk(dir, "a.md"), "A")
        model.text = "ABC"
        gate.open()
        await model.waitForSaves()
        XCTAssertEqual(gate.savesOnMainThread, [false])
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
        XCTAssertEqual(model.text, "ABC")
        XCTAssertTrue(model.isEdited)
        XCTAssertTrue(model.engineIsDirty)
        XCTAssertNil(model.errorMessage)

        gate.open()
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(try disk(dir, "a.md"), "ABC")
        XCTAssertFalse(model.isEdited)
        XCTAssertFalse(model.engineIsDirty)
    }

    /// Going back to the old saved text while a newer one is being written is an edit against the new file.
    func testUndoToTheOldTextDuringASaveStaysEdited() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        model.text = "A"
        XCTAssertTrue(model.isEdited)
        gate.open()
        await model.waitForSaves()
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
        XCTAssertTrue(model.isEdited)
        XCTAssertNil(model.errorMessage)
    }

    /// Save again during a save: one save at a time, and the newest text is written after the first.
    func testSaveAgainDuringASaveWritesTheNewestText() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        model.save()  // the same text: nothing more to do
        model.text = "ABC"
        model.save()
        model.text = "ABCD"
        model.save()
        gate.open()
        gate.open()
        await model.waitForSaves()
        XCTAssertEqual(gate.savesOnMainThread.count, 2)
        XCTAssertEqual(try disk(dir, "a.md"), "ABCD")
        XCTAssertFalse(model.isEdited)
        XCTAssertNil(model.externalChange)
    }

    /// The app's own new bytes on disk, seen by a folder event before the save is recorded, are not a change from
    /// outside. The check runs after the save instead.
    func testDiskCheckDuringASaveWaitsForIt() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        let swapped = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0)
        model.makeSafeSave = { SafeSave(afterSwap: { _ in swapped.signal(); _ = go.wait(timeout: .now() + 20) }) }
        model.save()
        let didSwap = await withCheckedContinuation { done in
            DispatchQueue.global().async { done.resume(returning: swapped.wait(timeout: .now() + 20) == .success) }
        }
        XCTAssertTrue(didSwap)
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
        model.checkOpenDocument()
        await model.diskCheckTask?.value
        XCTAssertNil(model.externalChange)
        go.signal()
        await model.waitForSaves()
        await model.diskCheckTask?.value
        XCTAssertNil(model.externalChange)
        XCTAssertNil(model.announcement)
        XCTAssertFalse(model.isEdited)
    }

    /// Another file picked while a save runs: no question, the file opens when the save has ended.
    func testSwitchDuringASaveWaitsForIt() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A", "b.md": "B"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        model.selectRow("b.md")
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertEqual(model.sidebarSelection, "a.md")
        gate.open()
        await model.waitForSaves()
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertEqual(model.sidebarSelection, "b.md")
        XCTAssertEqual(model.text, "B")
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
        XCTAssertEqual(try disk(dir, "b.md"), "B")
    }

    /// The same, with newer typing that no save covers: the sheet asks, and nothing is lost.
    func testSwitchDuringASaveWithNewerTypingAsks() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A", "b.md": "B"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        model.selectRow("b.md")
        model.text = "ABC"
        gate.open()
        await model.waitForSaves()
        XCTAssertNotNil(model.pendingAction)
        XCTAssertEqual(model.text, "ABC")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
    }

    /// S02 on close: the window closes only after the save has ended, and text typed meanwhile is saved too.
    func testCloseWaitsForTheSheetsSave() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        var closed = 0
        model.closeWindow = { closed += 1 }
        XCTAssertFalse(model.requestClose())
        XCTAssertNil(model.resolvePending(.save))
        XCTAssertEqual(closed, 0)
        XCTAssertFalse(model.requestClose(), "still saving")
        XCTAssertNil(model.pendingAction, "no second question")
        model.text = "ABC"
        gate.open()
        gate.open()
        await model.waitForSaves()
        XCTAssertEqual(closed, 1)
        XCTAssertEqual(try disk(dir, "a.md"), "ABC")
        XCTAssertTrue(model.requestClose())
    }

    /// F02: when the save fails, the window stays, with the edits and the reason.
    func testCloseIsDroppedWhenTheSaveFails() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        var closed = 0
        model.closeWindow = { closed += 1 }
        XCTAssertFalse(model.requestClose())
        XCTAssertNil(model.resolvePending(.save))
        await model.waitForSaves()
        XCTAssertEqual(closed, 0)
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.text, "AB")
        XCTAssertEqual(model.errorMessage,
                       "The disk is full. The file on disk was not changed. Your changes are still in the window.")
        XCTAssertEqual(try disk(dir, "a.md"), "A")
    }

    /// Don't Save on the sheet while a save chosen in the menu runs: that save ends, the newer typing is dropped.
    func testDontSaveDuringASaveDropsOnlyTheNewerTyping() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A", "b.md": "B"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.selectRow("b.md")
        model.save()
        model.text = "ABC"
        XCTAssertNil(model.resolvePending(.dontSave))
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        gate.open()
        await model.waitForSaves()
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertFalse(model.isEdited)
    }

    /// L04: quit during a save asks nothing, waits, and goes on when the save is proven.
    func testQuitWaitsForARunningSave() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        let quit = Quit([model])
        let quits = await quit.run(.cancel, whileWaiting: {
            XCTAssertTrue(model.isSaving)
            XCTAssertEqual(quit.delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
            gate.open()
        })
        XCTAssertTrue(quits)
        XCTAssertTrue(quit.waited)
        XCTAssertEqual(quit.asked, 0, "a running save covers the text")
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
    }

    /// L04: Save on quit in two windows; one save fails, so the app does not quit and the edits stay.
    func testQuitIsCancelledWhenOneSaveFails() async throws {
        let (dir, good) = try await openEdited(["a.md": "A"], select: "a.md", edit: "AB")
        let (dir2, bad) = try await openEdited(["b.md": "B"], select: "b.md", edit: "BC")
        defer { for d in [dir, dir2] { try? FileManager.default.removeItem(at: d) } }
        bad.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        let quit = Quit([good, bad])
        let quits = await quit.run(.save)
        XCTAssertFalse(quits)
        XCTAssertEqual(quit.asked, 2)
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
        XCTAssertEqual(try disk(dir2, "b.md"), "B")
        XCTAssertTrue(bad.isEdited)
        XCTAssertNotNil(bad.errorMessage)
        let second = await quit.run(.dontSave)
        XCTAssertTrue(second, "quit can be tried again")
    }

    /// Vignesh PR 118 B1: the save of one window fails while the quit alert of another window is up. No save runs any
    /// more when the alert is answered, but the first window's text is not on disk, so the app must not quit.
    /// Not `async`: like the real alert, the answer runs the main run loop, and a main-actor task would block that.
    func testQuitIsCancelledWhenASaveFailsDuringAnotherWindowsAlert() throws {
        func spin(_ what: String, until done: () -> Bool) {
            let end = Date(timeIntervalSinceNow: 20)
            while !done(), Date() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
            XCTAssertTrue(done(), what)
        }
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "a.md", "A")
        try write(dir, "b.md", "B")
        let saving = WorkspaceModel(), asking = WorkspaceModel()
        for (model, rel) in [(saving, "a.md"), (asking, "b.md")] {
            model.open(folder: dir)
            spin("listed") { !model.isLoading }
            model.selectRow(rel)
            XCTAssertEqual(model.selection?.relativePath, rel)
            model.text += " edited"
        }
        let mayFail = DispatchSemaphore(value: 0)
        saving.makeSafeSave = {
            SafeSave(beforeSwap: { _ in
                _ = mayFail.wait(timeout: .now() + 20)
                throw CocoaError(.fileWriteOutOfSpace)
            })
        }
        saving.save()
        XCTAssertTrue(saving.isSaving)

        let quit = Quit([saving, asking])
        var asked: [String] = []
        quit.delegate.askUnsaved = { coordinator in
            asked.append(coordinator.model.documentName)
            mayFail.signal()
            spin("the save ends while the alert is up") { !saving.isSaving }
            return .dontSave
        }
        XCTAssertEqual(quit.delegate.applicationShouldTerminate(NSApplication.shared), .terminateCancel)
        XCTAssertEqual(asked, ["b.md"])
        XCTAssertTrue(saving.isEdited)
        XCTAssertEqual(saving.text, "A edited")
        XCTAssertNotNil(saving.errorMessage)
        XCTAssertEqual(try disk(dir, "a.md"), "A")
    }

    /// Quit with typing newer than the running save asks; Don't Save still waits for that save to end.
    func testQuitAsksForTypingNewerThanTheRunningSave() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.save()
        model.text = "ABC"
        let quit = Quit([model])
        let quits = await quit.run(.dontSave, whileWaiting: { gate.open() })
        XCTAssertTrue(quits)
        XCTAssertTrue(quit.waited)
        XCTAssertEqual(quit.asked, 1)
        XCTAssertEqual(try disk(dir, "a.md"), "AB")
    }

    /// M1-22-F3: the file cannot be read back after the swap. The document stays Edited, even when the text goes back to
    /// the old saved text, because the disk now holds the new bytes. The next save succeeds.
    func testSaveThatCannotBeReadBackStaysEdited() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.makeSafeSave = { SafeSave(afterSwap: { try? FileManager.default.removeItem(at: $0) }) }
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(model.errorTitle, "The document \u{201C}a.md\u{201D} may not be saved.")
        XCTAssertTrue(model.isEdited)
        model.text = "A"
        XCTAssertTrue(model.isEdited)
        model.errorMessage = nil
        model.makeSafeSave = { SafeSave() }
        model.save()
        await model.waitForSaves()
        XCTAssertNil(model.errorMessage)
        XCTAssertFalse(model.isEdited)
        XCTAssertEqual(try disk(dir, "a.md"), "A")
    }

    /// M1-22-F3: another app writes right after the swap. Its version stays on disk and the banner shows it.
    func testAnotherWriterRightAfterTheSwapShowsTheBanner() async throws {
        let (dir, model) = try await openEdited(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        model.makeSafeSave = { SafeSave(afterSwap: { try? Data("theirs".utf8).write(to: $0) }) }
        model.save()
        await model.waitForSaves()
        XCTAssertEqual(model.externalChange, .changed(diskText: "theirs", diskData: Data("theirs".utf8)))
        XCTAssertEqual(model.text, "AB")
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(try disk(dir, "a.md"), "theirs")
    }

    /// A rename that starts while a save runs waits for it: the old name does not come back.
    func testRenameWaitsForARunningSave() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.newMarkdownFile(forRow: nil)
        await model.fileTask?.value
        let gate = Gate()
        model.makeSafeSave = { gate.hold() }
        model.text = "hello"
        model.save()
        model.nameDraft = "Plan"
        model.commitName(fieldHasFocus: true)
        let staged = await gate.waitUntilStaged()
        XCTAssertTrue(staged)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Untitled.md").path))
        gate.open()
        await model.fileTask?.value
        await model.waitForSaves()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["Plan.md"])
        XCTAssertEqual(try disk(dir, "Plan.md"), "hello")
        XCTAssertFalse(model.isEdited)
    }

    /// Reload on the banner while a save runs: the save's result belongs to the old text and is not recorded.
    func testReloadDuringASaveDropsTheResult() async throws {
        let (dir, model, gate) = try await gated(["a.md": "A"], select: "a.md", edit: "AB")
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "a.md", "theirs")
        model.checkOpenDocument()
        // The folder watcher may start a newer check meanwhile. The newest one wins and the older one shows nothing, so
        // wait until no newer check replaced the one just awaited (as in ExternalChangeTests).
        while let task = model.diskCheckTask {
            await task.value
            if model.diskCheckTask == task { break }
        }
        XCTAssertNotNil(model.externalChange)
        gate.open()
        model.save()
        model.reloadFromDisk()
        XCTAssertEqual(model.text, "theirs")
        await model.waitForSaves()
        await model.diskCheckTask?.value
        XCTAssertEqual(model.text, "theirs")
        XCTAssertFalse(model.isEdited)
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(try disk(dir, "a.md"), "theirs")
        XCTAssertEqual(model.textBeforeReload, "AB")
    }
}
