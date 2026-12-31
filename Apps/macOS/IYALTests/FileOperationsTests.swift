// covers: AC-WORK-007
// covers: AC-WORK-008
// File operations in the sidebar (SHIP-12): New Folder, Rename, Move To..., Move to Trash, undo and redo, and the links
// named before a change. FR-WS-003; UXC-FILEOPS-01 N01, N02, N06, R01..R08, V03..V06, D01..D06, U01, L01..L05, Y01,
// NR06 and M1-34 (hidden direction characters). The core runs on real folders; the model flows await its tasks.
import XCTest
@testable import IYAL

@MainActor
final class FileOperationsTests: XCTestCase {
    private var dirs: [URL] = []
    private var trashed: [URL] = []

    override func tearDown() async throws {
        for url in trashed { try? FileManager.default.removeItem(at: url) }
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
        trashed = []
    }

    private func makeDir(_ files: [String: String] = [:], folders: [String] = []) throws -> URL {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-ops-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        for folder in folders {
            try FileManager.default.createDirectory(at: dir.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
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

    private func entries(_ dir: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
    }

    /// Waits for the change in progress and the listing it asks for.
    private func settle(_ model: WorkspaceModel) async {
        await model.fileTask?.value
        await model.loadTask?.value
    }

    // MARK: Core

    /// N01, N02: "untitled folder", then "untitled folder 2". The folder is empty.
    func testNewFolderIsEmptyAndNumbersFollow() throws {
        let dir = try makeDir()
        let ops = WorkspaceFileOperations()
        XCTAssertEqual(try ops.newFolder(in: dir, inside: dir).lastPathComponent, "untitled folder")
        XCTAssertEqual(try ops.newFolder(in: dir, inside: dir).lastPathComponent, "untitled folder 2")
        XCTAssertEqual(try entries(dir), ["untitled folder", "untitled folder 2"])
        XCTAssertTrue(WorkspaceFileOperations.isStillEmpty(dir.appendingPathComponent("untitled folder")))
    }

    /// N02: another app makes the name first; the next number is used and nothing is replaced.
    func testNewFolderRaceTakesTheNextNumber() throws {
        let dir = try makeDir()
        let ops = WorkspaceFileOperations(beforeCreate: { folder, name in
            if name == "untitled folder" {
                try FileManager.default.createDirectory(at: folder.appendingPathComponent(name),
                                                        withIntermediateDirectories: false)
            }
        })
        XCTAssertEqual(try ops.newFolder(in: dir, inside: dir).lastPathComponent, "untitled folder 2")
        XCTAssertEqual(try entries(dir), ["untitled folder", "untitled folder 2"])
    }

    /// V04: "Keep Both" names. The number goes before the extension; a folder has none; a dot file keeps its dot.
    func testKeepBothNames() {
        XCTAssertEqual(FileNames.keepBothName(for: "a.md", isFolder: false, taken: []), "a 2.md")
        XCTAssertEqual(FileNames.keepBothName(for: "a.md", isFolder: false, taken: [FileNames.folded("a 2.md")]), "a 3.md")
        XCTAssertEqual(FileNames.keepBothName(for: "docs.v1", isFolder: true, taken: []), "docs.v1 2")
        XCTAssertEqual(FileNames.keepBothName(for: ".env", isFolder: false, taken: []), ".env 2")
    }

    /// V05, V04: a move into the same folder does nothing; a clash is refused or kept both; nothing is replaced.
    func testMoveRefusesClashAndKeepsBothAndNeverReplaces() throws {
        let dir = try makeDir(["a.md": "mine", "docs/a.md": "theirs"])
        let ops = WorkspaceFileOperations()
        let source = dir.appendingPathComponent("a.md"), docs = dir.appendingPathComponent("docs")
        XCTAssertEqual(try ops.move(source, into: dir, inside: dir), source)  // V05
        XCTAssertEqual(try ops.clashingNames(of: [source], in: docs, inside: dir), ["a.md"])
        XCTAssertThrowsError(try ops.move(source, into: docs, inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .nameTaken(name: "a.md"))
        }
        XCTAssertEqual(try String(contentsOf: docs.appendingPathComponent("a.md"), encoding: .utf8), "theirs")
        let kept = try ops.move(source, into: docs, inside: dir, onClash: .keepBoth)
        XCTAssertEqual(kept.lastPathComponent, "a 2.md")
        XCTAssertEqual(try String(contentsOf: kept, encoding: .utf8), "mine")
        XCTAssertEqual(try entries(dir), ["docs", "docs/a 2.md", "docs/a.md"])
    }

    /// V05: a folder is not moved into itself or into its own child. Y03: a folder outside the workspace is refused.
    func testMoveRefusesSelfChildAndOutsideFolders() throws {
        let dir = try makeDir(["top/inner/x.md": "x"])
        let outside = try makeDir()
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("away"), withDestinationURL: outside)
        let ops = WorkspaceFileOperations()
        let top = dir.appendingPathComponent("top")
        for target in [top, top.appendingPathComponent("inner")] {
            XCTAssertThrowsError(try ops.move(top, into: target, inside: dir)) { error in
                XCTAssertEqual(error as? FileOperationError,
                               .failed(item: "top", reason: "A folder can't be moved into itself."))
            }
        }
        XCTAssertThrowsError(try ops.move(top, into: dir.appendingPathComponent("away"), inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .linkOutsideWorkspace(item: "away"))
        }
        XCTAssertEqual(try entries(outside), [])
    }

    /// D01, D06: Trash moves the item to the system Trash (not deleted); restore puts it back and never replaces.
    func testTrashThenRestoreAndNoReplace() throws {
        let dir = try makeDir(["a.md": "keep"])
        let ops = WorkspaceFileOperations()
        let item = dir.appendingPathComponent("a.md")
        let inTrash = try ops.trash(item, inside: dir)
        trashed.append(inTrash)
        XCTAssertFalse(FileManager.default.fileExists(atPath: item.path))
        XCTAssertEqual(try String(contentsOf: inTrash, encoding: .utf8), "keep")
        try Data("new".utf8).write(to: item)  // the name is taken again
        XCTAssertThrowsError(try ops.restore(inTrash, to: item, inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .nameTaken(name: "a.md"))
        }
        try FileManager.default.removeItem(at: item)
        XCTAssertEqual(try ops.restore(inTrash, to: item, inside: dir), item)
        XCTAssertEqual(try String(contentsOf: item, encoding: .utf8), "keep")
        XCTAssertThrowsError(try ops.trash(dir.appendingPathComponent("gone.md"), inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .itemMissing(item: "gone.md"))
        }
    }

    /// Y01: trashing a link takes the link, not the file it points to.
    func testTrashOfALinkTakesTheLinkOnly() throws {
        let dir = try makeDir(["real.md": "real"])
        let link = dir.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dir.appendingPathComponent("real.md"))
        trashed.append(try WorkspaceFileOperations().trash(link, inside: dir))
        XCTAssertEqual(try entries(dir), ["real.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("real.md"), encoding: .utf8), "real")
    }

    /// L01, L03, L05: relative links and images are found, also with "%20" and "#heading"; a link in a code fence, a
    /// web link and the item's own folder are not counted. A time limit of zero says the scan is not complete.
    func testLinkScanFindsRelativeLinksAndSaysWhenItIsNotComplete() throws {
        let dir = try makeDir([
            "target.md": "# t",
            "a.md": "See [t](target.md#top) and ![i](pics/my%20pic.png).",
            "sub/b.md": "[up](../target.md)\n\n```\n[no](../target.md)\n```\n",
            "c.md": "[web](https://example.com/target.md) and [other](other.md)",
            "d.md": "[ref][1]\n\n[1]: target.md\n",
            "pics/p.md": "[x](../target.md)",
        ])
        let found = WorkspaceLinks.documents(linkingTo: [dir.appendingPathComponent("target.md")], inside: dir)
        XCTAssertEqual(found.documents, ["a.md", "d.md", "pics/p.md", "sub/b.md"])
        XCTAssertTrue(found.complete)
        let pic = WorkspaceLinks.documents(linkingTo: [dir.appendingPathComponent("pics")], inside: dir)
        XCTAssertEqual(pic.documents, ["a.md"])  // pics/p.md is inside the item and moves with it
        XCTAssertFalse(WorkspaceLinks.documents(linkingTo: [dir.appendingPathComponent("target.md")], inside: dir,
                                                timeLimit: -1).complete)
        XCTAssertEqual(WorkspaceLinks.summary(found),
                       "4 documents link to this.\na.md, d.md, pics/p.md, sub/b.md")
        XCTAssertNil(WorkspaceLinks.summary(.init(documents: [], complete: true)))
    }

    /// M1-34, NR06: direction-control characters are refused. Zero-width joiners stay allowed (Tamil and other scripts).
    func testDirectionControlsAreRefusedButJoinersAreAllowed() {
        for value in [0x200E, 0x200F, 0x061C, 0x202A, 0x202D, 0x202E, 0x2066, 0x2069] {
            let name = "a" + String(UnicodeScalar(UInt32(value))!) + "b.md"
            XCTAssertEqual(FileNames.problem(in: name), .notAllowed, String(value, radix: 16))
        }
        XCTAssertNil(FileNames.problem(in: "a\u{200D}b.md"))
        XCTAssertNil(FileNames.problem(in: "a\u{200C}b.md"))
        XCTAssertNil(FileNames.problem(in: "\u{0B95}\u{0BCD}\u{0BB7}.md"))
    }

    // MARK: Rename, New Folder

    /// M02, N01, T02, N08: New Folder makes one empty folder, selects it and starts its name step. Return names it,
    /// and keyboard focus is not sent to the document (A01 is for files).
    func testNewFolderStartsNamingAndRenames() async throws {
        let dir = try makeDir(["notes/a.md": "a"])
        let model = await openModel(dir)
        model.selectRow("notes/a.md")
        await model.availabilityTask?.value
        model.newFolder()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["notes", "notes/a.md", "notes/untitled folder"])
        XCTAssertEqual(model.naming?.kind, .newFolder)
        XCTAssertEqual(model.nameDraft, "untitled folder")
        XCTAssertEqual(model.sidebarSelection, "notes/untitled folder")
        XCTAssertEqual(model.announcement?.text, "New folder untitled folder created in notes. Editing name.")
        let focus = model.documentFocusRequest

        model.nameDraft = "  Ideas.v2 "
        XCTAssertEqual(model.proposedName, "Ideas.v2")  // no ".md" on a folder
        model.commitName(fieldHasFocus: true)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["notes", "notes/Ideas.v2", "notes/a.md"])
        XCTAssertNil(model.naming)
        XCTAssertEqual(model.documentFocusRequest, focus)
        XCTAssertEqual(model.sidebarSelection, "notes/Ideas.v2")
        XCTAssertEqual(model.fileHistory.undoTitle, "Undo New Folder")
    }

    /// R01, R05, R06: Rename opens the field with the name; the open, edited document stays open, edited, and now
    /// belongs to the new name. No banner shows.
    func testRenameKeepsTheEditedDocumentOpen() async throws {
        let dir = try makeDir(["a.md": "one"])
        let model = await openModel(dir)
        model.selectRow("a.md")
        model.text = "one two"
        XCTAssertTrue(model.isEdited)
        model.renameRow("a.md")
        XCTAssertEqual(model.naming?.kind, .renameFile)
        XCTAssertEqual(model.nameDraft, "a.md")
        model.nameDraft = "b.md"
        model.commitName(fieldHasFocus: true)
        await settle(model)

        XCTAssertEqual(try entries(dir), ["b.md"])
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertEqual(model.sidebarSelection, "b.md")
        XCTAssertEqual(model.text, "one two")
        XCTAssertTrue(model.isEdited)
        XCTAssertNil(model.externalChange)
        XCTAssertEqual(model.announcement?.text, "Renamed to b.md.")
        model.save()
        await model.waitForSaves()  // saves run in the background (M1-22-F2)
        await settle(model)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("b.md"), encoding: .utf8), "one two")
        XCTAssertEqual(try entries(dir), ["b.md"])
    }

    /// R04: another extension asks first. Keep .md (the default) keeps the extension; Use .txt changes it.
    func testRenameWithAnotherExtensionAsksFirst() async throws {
        let dir = try makeDir(["a.md": "a"])
        let model = await openModel(dir)
        model.renameRow("a.md")
        model.nameDraft = "b.txt"
        XCTAssertFalse(model.commitName(fieldHasFocus: true))
        let sheet = try XCTUnwrap(model.fileSheet)
        XCTAssertEqual(sheet.title, "Change the extension from .md to .txt?")
        XCTAssertEqual(sheet.buttons.map(\.title), ["Keep .md", "Use .txt"])
        XCTAssertEqual(sheet.cancelIndex, 0)
        XCTAssertEqual(try entries(dir), ["a.md"])  // nothing yet
        XCTAssertFalse(model.commitName(fieldHasFocus: false))  // the field losing focus does not ask again
        model.answerFileSheet(0)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"])

        model.renameRow("b.md")
        model.nameDraft = "c"  // the extension is removed
        model.commitName(fieldHasFocus: true)
        XCTAssertEqual(model.fileSheet?.title, "Remove the extension .md?")
        model.answerFileSheet(1)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["c"])
    }

    /// R02, R03: a change of case only works; a name another item has stays under the field and nothing is replaced.
    func testRenameCaseOnlyAndClash() async throws {
        let dir = try makeDir(["a.md": "a", "B.md": "b"])
        let model = await openModel(dir)
        model.renameRow("a.md")
        model.nameDraft = "b.md"
        model.commitName(fieldHasFocus: true)
        await settle(model)
        XCTAssertNotNil(model.naming)
        XCTAssertNotNil(model.nameError)
        XCTAssertEqual(try entries(dir), ["B.md", "a.md"])
        model.nameDraft = "A.md"
        model.commitName(fieldHasFocus: true)
        await settle(model)
        XCTAssertNil(model.naming)
        XCTAssertEqual(try entries(dir), ["A.md", "B.md"])
    }

    /// R07: a folder is renamed while a file inside it is open and edited: the file stays open under its new path.
    func testRenamingAFolderKeepsAnOpenFileInsideIt() async throws {
        let dir = try makeDir(["notes/a.md": "a"])
        let model = await openModel(dir)
        model.expandedFolders.insert("notes")
        model.selectRow("notes/a.md")
        model.text = "a!"
        model.renameRow("notes")
        XCTAssertEqual(model.naming?.kind, .renameFolder)
        model.nameDraft = "ideas"
        model.commitName(fieldHasFocus: true)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["ideas", "ideas/a.md"])
        XCTAssertEqual(model.selection?.relativePath, "ideas/a.md")
        XCTAssertEqual(model.selection?.url, dir.appendingPathComponent("ideas/a.md"))
        XCTAssertEqual(model.text, "a!")
        XCTAssertTrue(model.isEdited)
        XCTAssertTrue(model.expandedFolders.contains("ideas"))
        XCTAssertFalse(model.expandedFolders.contains("notes"))
        XCTAssertNil(model.externalChange)
    }

    /// U01: undo of a rename puts the old name back; it is refused (greyed) when the file was changed since.
    func testUndoRenameAndItsConditions() async throws {
        let dir = try makeDir(["a.md": "a"])
        let model = await openModel(dir)
        model.renameRow("a.md")
        model.nameDraft = "b.md"
        model.commitName(fieldHasFocus: true)
        await settle(model)
        XCTAssertEqual(model.fileHistory.undoTitle, "Undo Rename")
        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["a.md"])
        XCTAssertEqual(model.fileHistory.redoTitle, "Redo Rename")
        model.redoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"])

        try Data("changed outside".utf8).write(to: dir.appendingPathComponent("b.md"))
        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"])
        XCTAssertEqual(model.fileHistory.undoTitle, "Can\u{2019}t Undo Rename")
        XCTAssertFalse(model.canUndoFileAction)
    }

    /// SHIP-12-F10: a different item with the same name, size and time is not the one that was renamed: undo is refused.
    func testUndoRenameIsRefusedForAnotherItemWithTheSameNameSizeAndTime() async throws {
        let dir = try makeDir(["a.md": "same"])
        let model = await openModel(dir)
        model.renameRow("a.md")
        model.nameDraft = "b.md"
        model.commitName(fieldHasFocus: true)
        await settle(model)
        let b = dir.appendingPathComponent("b.md")
        let modified = try FileManager.default.attributesOfItem(atPath: b.path)[.modificationDate] as? Date
        let kept = dir.appendingPathComponent("kept.md")
        try FileManager.default.moveItem(at: b, to: kept)  // the first item stays alive, so its number cannot be reused
        try Data("same".utf8).write(to: b)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: b.path) }
        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md", "kept.md"])
        XCTAssertEqual(model.fileHistory.undoTitle, "Can\u{2019}t Undo Rename")
    }

    // MARK: Move

    /// SHIP-12-F10 (Yazhini): after a Move, a different item with the same name, size and time is not moved back.
    func testUndoMoveIsRefusedForAnotherItemWithTheSameNameSizeAndTime() async throws {
        let dir = try makeDir(["a.md": "same"], folders: ["docs"])
        let model = await openModel(dir)
        model.moveRow("a.md", to: dir.appendingPathComponent("docs"))
        await model.fileTask?.value
        if model.fileSheet != nil { model.answerFileSheet(0) }
        await settle(model)
        XCTAssertEqual(try entries(dir), ["docs", "docs/a.md"])
        let moved = dir.appendingPathComponent("docs/a.md")
        let modified = try FileManager.default.attributesOfItem(atPath: moved.path)[.modificationDate] as? Date
        try FileManager.default.moveItem(at: moved, to: dir.appendingPathComponent("docs/kept.md"))
        try Data("same".utf8).write(to: moved)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: moved.path) }
        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["docs", "docs/a.md", "docs/kept.md"])
        XCTAssertEqual(model.fileHistory.undoTitle, "Can\u{2019}t Undo Move")
    }

    /// Waits until the "Update links?" sheet shows (the move task waits for the answer, so `fileTask` cannot be awaited).
    private func waitForLinkSheet(_ model: WorkspaceModel) async throws {
        for _ in 0..<400 where model.linkUpdateSheet == nil { try await Task.sleep(nanoseconds: 25_000_000) }
        XCTAssertNotNil(model.linkUpdateSheet)
    }

    /// V03, V06, L01, L05, L06, V05: Move To... names the links first; Don't Update moves and changes no document; the
    /// move keeps the open document's edits; the new parent opens and the row stays selected. A folder outside the
    /// workspace is refused.
    func testMoveAsksAboutLinksThenMovesAndUndoPutsItBack() async throws {
        let dir = try makeDir(["a.md": "a", "other.md": "[a](a.md)"], folders: ["docs"])
        let model = await openModel(dir)
        model.linkBackupBase = try makeDir()
        model.selectRow("a.md")
        model.text = "a!"
        model.moveRow("a.md", to: dir.appendingPathComponent("docs"))
        try await waitForLinkSheet(model)
        let sheet = try XCTUnwrap(model.linkUpdateSheet)
        XCTAssertEqual(sheet.content.title, "Update links to \u{201C}a.md\u{201D}?")
        XCTAssertTrue(sheet.content.message.hasPrefix("1 link in 1 document points to this."))
        XCTAssertEqual(try entries(dir), ["a.md", "docs", "other.md"])  // nothing moved yet
        model.answerLinkUpdate(.dontUpdate)
        await settle(model)

        XCTAssertEqual(try entries(dir), ["docs", "docs/a.md", "other.md"])
        XCTAssertEqual(model.selection?.relativePath, "docs/a.md")
        XCTAssertEqual(model.text, "a!")
        XCTAssertTrue(model.isEdited)
        XCTAssertEqual(model.sidebarSelection, "docs/a.md")
        XCTAssertTrue(model.expandedFolders.contains("docs"))
        XCTAssertEqual(model.announcement?.text, "Moved a.md to docs.")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("other.md"), encoding: .utf8), "[a](a.md)")

        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["a.md", "docs", "other.md"])
        XCTAssertEqual(model.selection?.relativePath, "a.md")

        let outside = try makeDir()
        model.moveRow("a.md", to: outside)
        XCTAssertNil(model.fileSheet)
        XCTAssertEqual(model.errorMessage, "IYAL can only move items inside the workspace. Use Finder to move them out.")
        XCTAssertEqual(try entries(outside), [])
    }

    /// L05, L06, L16, L17: Update Links moves the item and rewrites the link in one step; one Undo puts back both.
    func testMoveWithUpdateLinksRewritesTheDocumentAndOneUndoPutsBothBack() async throws {
        let dir = try makeDir(["a.md": "a", "other.md": "[a](a.md)"], folders: ["docs"])
        let model = await openModel(dir)
        model.linkBackupBase = try makeDir()
        model.moveRow("a.md", to: dir.appendingPathComponent("docs"))
        try await waitForLinkSheet(model)
        model.answerLinkUpdate(.update)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["docs", "docs/a.md", "other.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("other.md"), encoding: .utf8), "[a](docs/a.md)")
        XCTAssertEqual(model.fileHistory.undoTitle, "Undo Move and Update Links")

        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["a.md", "docs", "other.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("other.md"), encoding: .utf8), "[a](a.md)")
        XCTAssertFalse(model.fileHistory.canRedo)  // Redo is not offered for this step
    }

    /// L14: the moved file has unsaved edits, so Update Links is refused; Don't Update still moves it.
    func testUpdateLinksIsRefusedWhileTheMovedFileHasUnsavedEdits() async throws {
        let dir = try makeDir(["a.md": "a", "other.md": "[a](a.md)"], folders: ["docs"])
        let model = await openModel(dir)
        model.linkBackupBase = try makeDir()
        model.selectRow("a.md")
        model.text = "a!"
        model.moveRow("a.md", to: dir.appendingPathComponent("docs"))
        try await waitForLinkSheet(model)
        model.answerLinkUpdate(.update)
        for _ in 0..<400 where model.linkUpdateSheet?.busyDocument == nil { try await Task.sleep(nanoseconds: 25_000_000) }
        XCTAssertEqual(model.linkUpdateSheet?.busyDocument, "a.md")
        XCTAssertEqual(try entries(dir), ["a.md", "docs", "other.md"])  // nothing written
        model.answerLinkUpdate(.dontUpdate)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["docs", "docs/a.md", "other.md"])
        XCTAssertEqual(model.text, "a!")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("other.md"), encoding: .utf8), "[a](a.md)")
    }

    /// V04, FILEOPS-CLASH-001: a clash asks; Cancel is the default and changes nothing; Keep Both moves with a new name.
    func testMoveClashAsksAndKeepBoth() async throws {
        let dir = try makeDir(["a.md": "mine", "docs/a.md": "theirs"])
        let model = await openModel(dir)
        model.moveRow("a.md", to: dir.appendingPathComponent("docs"))
        await model.fileTask?.value
        let sheet = try XCTUnwrap(model.fileSheet)
        XCTAssertEqual(sheet.title, "An item named \u{201C}a.md\u{201D} already exists in \u{201C}docs\u{201D}.")
        XCTAssertEqual(sheet.buttons.map(\.title), ["Cancel", "Keep Both"])
        model.answerFileSheet(0)
        XCTAssertEqual(try entries(dir), ["a.md", "docs", "docs/a.md"])

        model.moveRow("a.md", to: dir.appendingPathComponent("docs"))
        await model.fileTask?.value
        model.answerFileSheet(1)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["docs", "docs/a 2.md", "docs/a.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("docs/a.md"), encoding: .utf8), "theirs")
    }

    // MARK: Trash

    /// D02, D04, D05, D06: the sheet has Cancel first (default); Cancel changes nothing; Move to Trash closes the open
    /// document, selects the next row, and undo brings the file back.
    func testTrashAsksThenMovesAndUndoRestores() async throws {
        let dir = try makeDir(["a.md": "a", "b.md": "b"])
        let model = await openModel(dir)
        model.selectRow("a.md")
        model.text = "typed"
        model.requestTrash(row: "a.md")
        await model.fileTask?.value
        let sheet = try XCTUnwrap(model.fileSheet)
        XCTAssertEqual(sheet.title, "Move \u{201C}a.md\u{201D} to the Trash?")
        XCTAssertEqual(sheet.buttons.map(\.title), ["Cancel", "Move to Trash"])
        XCTAssertTrue(sheet.buttons[1].isDestructive)
        XCTAssertTrue(sheet.text.contains("You can get it back from the Trash."))
        XCTAssertTrue(sheet.text.contains("It has unsaved changes. They will be lost."))
        model.answerFileSheet(0)
        XCTAssertEqual(try entries(dir), ["a.md", "b.md"])
        XCTAssertEqual(model.text, "typed")

        model.requestTrash(row: "a.md")
        await model.fileTask?.value
        model.answerFileSheet(1)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"])
        XCTAssertEqual(model.selection?.relativePath, "b.md")  // D05
        XCTAssertEqual(model.fileHistory.undoTitle, "Undo Move to Trash")
        if let item = model.fileHistory.undoStack.last?.after { trashed.append(item) }

        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["a.md", "b.md"])
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("a.md"), encoding: .utf8), "a")
    }

    /// SHIP-12-F10 (Yazhini): a different item in the Trash under the same name is not restored; and undo then redo of
    /// an untouched item works (the identity is read again after each step).
    func testUndoTrashIsRefusedForAnotherItemAndRedoWorksForTheSameOne() async throws {
        let dir = try makeDir(["a.md": "same", "b.md": "b"])
        let model = await openModel(dir)
        model.requestTrash(row: "a.md")
        await model.fileTask?.value
        model.answerFileSheet(1)
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"])
        let inTrash = try XCTUnwrap(model.fileHistory.undoStack.last?.after)
        trashed.append(inTrash)

        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["a.md", "b.md"])
        model.redoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"], "redo of the same, untouched item works")
        let again = try XCTUnwrap(model.fileHistory.undoStack.last?.after)
        trashed.append(again)

        // Now a different item takes the place of the trashed one.
        let modified = try FileManager.default.attributesOfItem(atPath: again.path)[.modificationDate] as? Date
        let aside = again.deletingLastPathComponent().appendingPathComponent("iyal-aside-\(UUID().uuidString).md")
        try FileManager.default.moveItem(at: again, to: aside)
        trashed.append(aside)
        try Data("same".utf8).write(to: again)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: again.path) }
        model.undoFileAction()
        await settle(model)
        XCTAssertEqual(try entries(dir), ["b.md"], "nothing was restored")
        XCTAssertEqual(model.fileHistory.undoTitle, "Can\u{2019}t Undo Move to Trash")
    }

    /// D02: a folder's sheet says how many items are inside; the links of D03 are named.
    func testTrashSheetForAFolderCountsItemsAndNamesLinks() async throws {
        let dir = try makeDir(["docs/x.md": "x", "docs/y.md": "y", "a.md": "[x](docs/x.md)"])
        let model = await openModel(dir)
        model.requestTrash(row: "docs")
        await model.fileTask?.value
        let text = try XCTUnwrap(model.fileSheet).text
        XCTAssertTrue(text.contains("This folder and the 2 items inside it will be moved."), text)
        XCTAssertTrue(text.contains("1 document links to this."), text)
        XCTAssertTrue(text.contains("a.md"), text)
        model.answerFileSheet(0)
    }

    /// N06: undo of a new item is offered only while it is still empty; typed text blocks it and nothing is lost.
    func testUndoOfANewFileOnlyWhileItIsEmpty() async throws {
        let dir = try makeDir()
        let model = await openModel(dir)
        model.newMarkdownFile()
        await settle(model)
        model.cancelNaming()
        XCTAssertEqual(model.fileHistory.undoTitle, "Undo New Markdown File")
        model.text = "typed"  // the window has unsaved text
        model.undoFileAction()
        XCTAssertTrue(model.fileHistory.undoBlocked)
        XCTAssertEqual(try entries(dir), ["Untitled.md"])
        XCTAssertEqual(FileHistory().undoTitle, "Undo File Action")
    }

    /// T05: nothing can be changed while a name step or a sheet is open, or for a row that is not listed.
    func testChangesWaitForTheNameStepAndSheets() async throws {
        let dir = try makeDir(["a.md": "a"])
        let model = await openModel(dir)
        XCTAssertTrue(model.canChange(row: "a.md"))
        XCTAssertFalse(model.canChange(row: "nope.md"))
        XCTAssertFalse(model.canChange(row: nil))
        model.renameRow("a.md")
        XCTAssertFalse(model.canChange(row: "a.md"))
        model.cancelNaming()
        XCTAssertTrue(model.canChange(row: "a.md"))
        model.requestTrash(row: "a.md")
        await model.fileTask?.value
        XCTAssertFalse(model.canChange(row: "a.md"))
        model.answerFileSheet(0)
        XCTAssertTrue(model.canChange(row: "a.md"))
    }

    /// SHIP-12-F8: undo and redo of a rename use the names as they are: an item whose name breaks the typed-name rules
    /// (a direction character) can still go back to it. A typed rename still refuses it.
    func testUndoRenameDoesNotCheckTheOldNameAgain() throws {
        let odd = "x\u{202E}.md"
        let dir = try makeDir(["y.md": "y"])
        let ops = WorkspaceFileOperations()
        let item = dir.appendingPathComponent("y.md")
        XCTAssertThrowsError(try ops.rename(item, to: odd, inside: dir))
        let renamed = try ops.rename(item, to: odd, inside: dir, enforceNameRules: false)
        XCTAssertEqual(renamed.lastPathComponent, odd)
        XCTAssertThrowsError(try ops.rename(renamed, to: "a/b.md", inside: dir, enforceNameRules: false))
        XCTAssertEqual(try ops.rename(renamed, to: "y.md", inside: dir, enforceNameRules: false), item)
    }
}
