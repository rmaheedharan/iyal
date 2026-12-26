// covers: AC-WORK-007
// covers: AC-WORK-008
// New Markdown file, menu and name step (SHIP-11 part b): FR-WS-003; UXC-FILEOPS-01 T01, T02, M01, N01, N03, N04,
// N05, N07, N08, NR01, NR02, NR05, NR07, R03, E04, A01, the unsaved-edits sheet before a new file opens, and a
// save during the rename (PR 55 B1).
import XCTest
@testable import IYAL

@MainActor
final class NewMarkdownFileTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() async throws {
        for dir in dirs {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }
        dirs = []
    }

    private func makeDir(_ files: [String: String] = [:]) throws -> URL {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-new-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        for (rel, text) in files {
            let url = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return dir
    }

    private func openModel(_ dir: URL) async -> WorkspaceModel {
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        return model
    }

    /// Every entry below `dir`, relative, sorted.
    private func entries(_ dir: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
    }

    private func newFile(_ model: WorkspaceModel, row: String?) async {
        model.newMarkdownFile(forRow: row)
        await model.fileTask?.value
    }

    /// T01: folder row = that folder, file row = its parent, no row = the root.
    func testTargetFolderFollowsTheRow() async throws {
        let dir = try makeDir(["notes/a.md": "a", "top.md": "t"])
        let model = await openModel(dir)
        XCTAssertEqual(model.newFileTarget(forRow: "notes")?.relativePath, "notes")
        XCTAssertEqual(model.newFileTarget(forRow: "notes/a.md")?.relativePath, "notes")
        XCTAssertEqual(model.newFileTarget(forRow: "notes/a.md")?.url.path, dir.appendingPathComponent("notes").path)
        XCTAssertEqual(model.newFileTarget(forRow: "top.md")?.relativePath, "")
        XCTAssertEqual(model.newFileTarget(forRow: nil)?.url, dir)
        XCTAssertEqual(model.newFileTarget(forRow: "gone.md")?.url, dir)
        XCTAssertNil(WorkspaceModel().newFileTarget(forRow: nil))
    }

    /// M01, N01, T02, N08, AC-WORK-008: File > New in the selected file's folder makes one empty "Untitled.md",
    /// opens its folder, selects and opens it, and starts the name step. Nothing else changes in the folder.
    func testFileMenuCreatesOneEmptyFileAndStartsNaming() async throws {
        let dir = try makeDir(["notes/a.md": "a"])
        let model = await openModel(dir)
        model.selectRow("notes/a.md")
        await model.availabilityTask?.value
        XCTAssertTrue(model.canCreateNewFile)
        let before = try entries(dir)

        model.newMarkdownFile()
        await model.fileTask?.value

        XCTAssertEqual(try entries(dir), (before + ["notes/Untitled.md"]).sorted())
        let created = dir.appendingPathComponent("notes/Untitled.md")
        XCTAssertEqual(try Data(contentsOf: created), Data())
        XCTAssertEqual(model.naming?.id, "notes/Untitled.md")
        XCTAssertEqual(model.nameDraft, "Untitled.md")
        XCTAssertEqual(model.selection?.relativePath, "notes/Untitled.md")
        XCTAssertEqual(model.sidebarSelection, "notes/Untitled.md")
        XCTAssertEqual(model.text, "")
        XCTAssertTrue(model.expandedFolders.contains("notes"))
        XCTAssertNotNil(SidebarMenuItem.node(withID: "notes/Untitled.md", in: model.tree.nodes))
        XCTAssertEqual(model.announcement?.text, "New file Untitled.md created in notes. Editing name.")
        XCTAssertFalse(model.canCreateNewFile)  // one name step at a time
    }

    /// Step 5, N08, NR07: Return renames the new file; the document stays open under the new name. Tamil is kept
    /// as typed, and ".md" is added.
    func testReturnRenamesAndKeepsTheDocumentOpen() async throws {
        let dir = try makeDir()
        let model = await openModel(dir)
        await newFile(model, row: nil)
        let focusBefore = model.documentFocusRequest

        let tamil = "\u{0B95}\u{0BC1}\u{0BB1}\u{0BBF}\u{0BAA}\u{0BCD}\u{0BAA}\u{0BC1}"
        model.nameDraft = "  \(tamil) "
        XCTAssertEqual(model.proposedName, "\(tamil).md")
        XCTAssertFalse(model.commitName(fieldHasFocus: true))  // the rename runs off the main thread
        await model.fileTask?.value
        await model.loadTask?.value

        XCTAssertEqual(try entries(dir), ["\(tamil).md"])
        XCTAssertNil(model.naming)
        XCTAssertEqual(model.selection?.relativePath, "\(tamil).md")
        XCTAssertEqual(model.sidebarSelection, "\(tamil).md")
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.announcement?.text, "Renamed to \(tamil).md.")
        XCTAssertEqual(model.documentFocusRequest, focusBefore + 1)  // A01
    }

    /// NR01 and step 5: an empty name keeps the default name, and Esc keeps it too; neither deletes the file.
    func testEmptyNameAndEscapeKeepTheDefaultName() async throws {
        let dir = try makeDir()
        let model = await openModel(dir)
        await newFile(model, row: nil)
        model.nameDraft = "   "
        XCTAssertNil(model.nameError)
        XCTAssertTrue(model.commitName(fieldHasFocus: true))
        XCTAssertNil(model.naming)

        await newFile(model, row: nil)
        XCTAssertEqual(model.nameDraft, "Untitled 2.md")
        model.nameDraft = "Something"
        model.cancelNaming()
        XCTAssertNil(model.naming)
        XCTAssertEqual(try entries(dir), ["Untitled 2.md", "Untitled.md"])
    }

    /// N04, NR02: a bad name shows under the field and Return does nothing; a click elsewhere keeps the old name.
    func testBadNameBlocksReturn() async throws {
        let dir = try makeDir()
        let model = await openModel(dir)
        await newFile(model, row: nil)
        model.nameDraft = "a/b"
        XCTAssertEqual(model.nameError, FileNameProblem.slashOrColon.message)
        XCTAssertFalse(model.commitName(fieldHasFocus: true))
        XCTAssertNotNil(model.naming)
        XCTAssertFalse(model.isChangingFiles)  // nothing was tried on disk

        XCTAssertTrue(model.commitName(fieldHasFocus: false))
        XCTAssertNil(model.naming)
        XCTAssertEqual(try entries(dir), ["Untitled.md"])
    }

    /// R03: a name another item has (ignoring case) stays under the field; nothing is renamed or replaced.
    /// Typing again clears the message.
    func testClashStaysUnderTheField() async throws {
        let dir = try makeDir(["Plan.md": "keep me"])
        let model = await openModel(dir)
        await newFile(model, row: nil)
        model.nameDraft = "plan"
        model.commitName(fieldHasFocus: true)
        await model.fileTask?.value

        XCTAssertEqual(model.nameError, "An item named \"plan.md\" already exists in this folder. Choose a different name.")
        XCTAssertNotNil(model.naming)
        XCTAssertEqual(try entries(dir), ["Plan.md", "Untitled.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("Plan.md"), encoding: .utf8), "keep me")
        model.nameDraft = "plan2"
        XCTAssertNil(model.nameError)
    }

    /// Yazhini PR 55 B1: a save while the rename runs waits for it and writes to the new name. The old name is not
    /// put back, and a quit started then waits for the rename and the save (M1-22-F2).
    func testSaveDuringRenameWritesToTheNewName() async throws {
        let dir = try makeDir()
        let model = await openModel(dir)
        await newFile(model, row: nil)
        model.nameDraft = "Plan"
        model.text = "hello"
        model.commitName(fieldHasFocus: false)
        XCTAssertTrue(model.isChangingFiles)
        model.save()
        XCTAssertFalse(model.isSaving, "the save must not start before the rename ends")
        XCTAssertTrue(model.hasSaveInProgress, "quit must see that a save waits")
        await model.fileTask?.value
        await model.waitForSaves()

        XCTAssertEqual(try entries(dir), ["Plan.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("Plan.md"), encoding: .utf8), "hello")
        XCTAssertEqual(model.selection?.relativePath, "Plan.md")
        XCTAssertFalse(model.isEdited)
    }

    /// N03 and NR05: the notes under the field that do not block Return.
    func testExtensionNoteAndHiddenWarning() async throws {
        let dir = try makeDir()
        let model = await openModel(dir)
        await newFile(model, row: nil)
        model.nameDraft = "notes.txt"
        XCTAssertEqual(model.extensionNote, "Markdown files end in .md.")
        XCTAssertEqual(model.proposedName, "notes.txt.md")
        XCTAssertNil(model.nameError)
        model.nameDraft = "notes.MD"
        XCTAssertNil(model.extensionNote)
        model.nameDraft = ".secret"
        XCTAssertEqual(model.nameWarning, "Names that start with a dot are hidden in Finder.")
        XCTAssertNil(model.nameError)
        model.cancelNaming()
        XCTAssertNil(model.extensionNote)
        XCTAssertNil(model.nameWarning)
    }

    /// UXC-EDIT-01: the new file would replace the edited document, so the sheet comes first. Cancel creates
    /// nothing; Don't Save creates the file and opens it.
    func testEditedDocumentAsksBeforeCreating() async throws {
        let dir = try makeDir(["a.md": "one"])
        let model = await openModel(dir)
        model.selectRow("a.md")
        model.text = "one edited"

        model.newMarkdownFile(forRow: nil)
        XCTAssertEqual(model.pendingAction, .newMarkdownFile(folder: dir, relativePath: ""))
        model.resolvePending(.cancel)
        XCTAssertEqual(try entries(dir), ["a.md"])
        XCTAssertEqual(model.text, "one edited")

        model.newMarkdownFile(forRow: nil)
        model.resolvePending(.dontSave)
        await model.fileTask?.value
        XCTAssertEqual(try entries(dir), ["Untitled.md", "a.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.md"), encoding: .utf8), "one")
        XCTAssertEqual(model.selection?.relativePath, "Untitled.md")
    }

    /// N05: a folder that can't be changed disables File > New.
    func testReadOnlyFolderDisablesNew() async throws {
        let dir = try makeDir(["locked/a.md": "a"])
        let locked = dir.appendingPathComponent("locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let model = await openModel(dir)
        XCTAssertTrue(model.canCreateNewFile)  // the root
        model.selectRow("locked")
        await model.availabilityTask?.value
        XCTAssertFalse(model.canCreateNewFile)
    }

    /// N05: a newer availability check (here a listing started by the watcher) replaces the one a caller awaits.
    /// The older task ends only after the newest check, so the caller still sees the read-only folder.
    func testAwaitingAReplacedAvailabilityCheckSeesTheNewestAnswer() async throws {
        let dir = try makeDir(["locked/a.md": "a"])
        let locked = dir.appendingPathComponent("locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
        let model = await openModel(dir)
        model.selectRow("locked")
        let first = model.availabilityTask
        model.updateNewFileAvailability()  // what a finished watcher listing does
        XCTAssertNotNil(first)
        await first?.value
        XCTAssertFalse(model.canCreateNewFile)
    }

    /// E04, N07: the target folder is gone. A sheet names it, and no row is left behind.
    func testMissingFolderShowsTheErrorAndLeavesNoRow() async throws {
        let dir = try makeDir(["a.md": "a"])
        let model = await openModel(dir)
        model.createMarkdownFile(in: dir.appendingPathComponent("gone"), relativePath: "gone")
        await model.fileTask?.value
        await model.loadTask?.value
        XCTAssertEqual(model.errorTitle, "The folder \"gone\" is no longer there.")
        XCTAssertEqual(model.errorMessage, "Nothing was changed.")
        XCTAssertNil(model.naming)
        XCTAssertEqual(try entries(dir), ["a.md"])
        XCTAssertEqual(model.tree.nodes.map(\.name), ["a.md"])
    }
}
