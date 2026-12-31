// covers: AC-WORK-007
import MarkdownParser
import XCTest
@testable import IYAL

/// LINKS-UI (UXC-FILEOPS-01 L14, L17, L18): the small decisions around the link update step.
final class LinkUpdateFlowTests: XCTestCase {
    func testAFileOrAFolderThatHoldsTheEditedFileIsBusy() {
        XCTAssertTrue(WorkspaceModel.isBusy("docs/a.md", edited: "docs/a.md"))
        XCTAssertTrue(WorkspaceModel.isBusy("docs", edited: "docs/a.md"))
        XCTAssertTrue(WorkspaceModel.isBusy("docs", edited: "docs/deep/a.md"))
        XCTAssertFalse(WorkspaceModel.isBusy("doc", edited: "docs/a.md"))  // another name that starts the same
        XCTAssertFalse(WorkspaceModel.isBusy("docs/b.md", edited: "docs/a.md"))
        XCTAssertFalse(WorkspaceModel.isBusy("docs", edited: nil))
    }

    func testUndoRefusalWords() {
        XCTAssertEqual(WorkspaceModel.undoRefusal(LinkRewriteWriteError.documentChanged("notes/a.md")),
                       "\u{201C}a.md\u{201D} was changed after the links were updated.")
        XCTAssertEqual(WorkspaceModel.undoRefusal(LinkRewriteWriteError.editInProgress("a.md")),
                       "\u{201C}a.md\u{201D} has unsaved changes. Save it first.")
    }

    func testCommitErrorsMapToTheFileErrors() {
        XCTAssertEqual(WorkspaceModel.fileError(for: LinkRewriteWriteError.sourceMissing("x/a.md"), item: "a.md"), .itemMissing(item: "a.md"))
        XCTAssertEqual(WorkspaceModel.fileError(for: LinkRewriteWriteError.destinationExists("x/b.md"), item: "a.md"), .nameTaken(name: "b.md"))
        XCTAssertEqual(WorkspaceModel.fileError(for: LinkRewriteWriteError.destinationFolderMissing("x/y/b.md"), item: "a.md"), .folderMissing(folder: "y"))
        XCTAssertEqual(WorkspaceModel.fileError(for: LinkRewriteWriteError.unsafeFolder("x/a.md"), item: "a.md"), .linkOutsideWorkspace(item: "a.md"))
        guard case .failed(let item, let reason) = WorkspaceModel.fileError(for: LinkRewriteWriteError.hardLinked("x/c.md"), item: "a.md") else {
            return XCTFail("expected failed")
        }
        XCTAssertEqual(item, "c.md")
        XCTAssertTrue(reason.contains("more than one name on disk"))
    }

    func testBackupFoldersAreInsideTheGivenBaseAndNeverTheWorkspace() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-backup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let first = try XCTUnwrap(WorkspaceModel.newLinkBackupDirectory(base: base))
        let second = try XCTUnwrap(WorkspaceModel.newLinkBackupDirectory(base: base))
        XCTAssertNotEqual(first, second)
        XCTAssertTrue(first.hasPrefix(base.path + "/LinkBackups/"))
    }

    func testDiscardOnlyRemovesAFolderDirectlyInsideLinkBackups() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-backup-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let inside = try XCTUnwrap(WorkspaceModel.newLinkBackupDirectory(base: base))
        try FileManager.default.createDirectory(atPath: inside, withIntermediateDirectories: true)
        let elsewhere = base.appendingPathComponent("keep")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        WorkspaceModel.discardBackupFolder(elsewhere.path, base: base)
        XCTAssertTrue(FileManager.default.fileExists(atPath: elsewhere.path))  // not inside LinkBackups
        WorkspaceModel.discardBackupFolder(inside, base: base)
        XCTAssertFalse(FileManager.default.fileExists(atPath: inside))
    }

    func testThePreviewBecomesTheSheetInput() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-flow-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("[b](a.md)".utf8).write(to: root.appendingPathComponent("other.md"))
        try Data("a".utf8).write(to: root.appendingPathComponent("a.md"))
        let session = try LinkUpdateSession.prepare(root: root.path, moves: [LinkMove(from: "a.md", to: "sub/a.md")])
        let input = LinkUpdateInput(preview: session.preview)
        XCTAssertEqual(input.changes.map(\.document), ["other.md"])
        XCTAssertEqual(input.changes.first?.newLink, "sub/a.md")
        XCTAssertEqual(input.unseenLinkCount, 0)
    }

    /// Two questions in a row: the first one is answered with Cancel and the second one is on screen with a new id.
    @MainActor
    func testASecondLinkQuestionCancelsTheFirstInsteadOfLeavingItHanging() async throws {
        let model = WorkspaceModel()
        let content = LinkUpdateSheetContent.make(LinkUpdateInput(changes: [], unchanged: [], unchangedCount: 0,
                                                                  notChecked: [], notRead: [], unseenLinkCount: 0),
                                                  itemName: "a.md")
        let first = Task { await model.askLinkUpdate(content) }
        for _ in 0..<200 where model.linkUpdateSheet == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        let firstID = try XCTUnwrap(model.linkUpdateSheet).id
        let second = Task { await model.askLinkUpdate(content) }
        let firstAnswer = await first.value
        XCTAssertEqual(firstAnswer, .cancel)
        for _ in 0..<200 where model.linkUpdateSheet?.id == firstID { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertNotEqual(model.linkUpdateSheet?.id, firstID)
        model.answerLinkUpdate(.update)
        let secondAnswer = await second.value
        XCTAssertEqual(secondAnswer, .update)
    }
}
