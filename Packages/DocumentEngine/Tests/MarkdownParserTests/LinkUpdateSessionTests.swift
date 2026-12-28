// covers: AC-WORK-007
// The three steps of a link update: prepare, preview, commit and undo (FILEOPS-LINKS-002).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct LinkUpdateSessionTests {
    typealias Tree = LinkRewriteWriterTests.Tree

    func setup() throws -> Tree {
        let t = try Tree()
        try t.write("index.md", "See [a](notes/a.md) and [b](notes/b.md#top).\n")
        try t.write("notes/a.md", "Back to [index](../index.md).\n")
        try t.write("notes/b.md", "Nothing here.\n")
        return t
    }

    @Test func theWholeStepRenamesTheFileAndFixesTheLinksAndOneUndoPutsBackEverything() throws {
        let t = try setup(); defer { t.clean() }
        let before = t.snapshot()
        let moves = [LinkMove(from: "notes/a.md", to: "notes/alpha.md")]
        let session = try LinkUpdateSession.prepare(root: t.root, moves: moves)
        let preview = session.preview
        #expect(!preview.isEmpty)
        #expect(preview.changedDocuments.contains("index.md"))
        #expect(preview.changes.contains { $0.document == "index.md" && $0.line == 1 })
        #expect(t.snapshot() == before)                       // the preview writes nothing
        let receipt = try session.commit(backupDirectory: t.backup, isBeingEdited: { _ in false })
        #expect(t.exists("notes/alpha.md") && !t.exists("notes/a.md"))
        #expect(t.read("index.md")?.contains("notes/alpha.md") == true)
        #expect(t.read("notes/alpha.md")?.contains("../index.md") == true)
        try LinkUpdateSession.undo(receipt, isBeingEdited: { _ in false })
        #expect(t.snapshot() == before)
    }

    @Test func hiddenFoldersSymbolicLinksAndOtherFilesAreNotRead() throws {
        let t = try setup(); defer { t.clean() }
        try t.write(".hidden/x.md", "[a](../notes/a.md)\n")
        try t.write("notes/data.txt", "[a](notes/a.md)\n")
        try FileManager.default.createSymbolicLink(atPath: t.root + "/linked.md", withDestinationPath: t.root + "/index.md")
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")])
        #expect(Set(session.preview.changedDocuments) == ["index.md"])
    }

    @Test func aMoveWithNoLinksGivesAnEmptyPreviewAndStillMoves() throws {
        let t = try setup(); defer { t.clean() }
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/b.md", to: "notes/c.md")])
        #expect(session.preview.changes.count == 1)   // index.md links to b.md
        let t2 = try Tree(); defer { t2.clean() }
        try t2.write("one.md", "no links\n")
        let s2 = try LinkUpdateSession.prepare(root: t2.root, moves: [LinkMove(from: "one.md", to: "two.md")])
        #expect(s2.preview.isEmpty)
        _ = try s2.commit(backupDirectory: t2.backup, isBeingEdited: { _ in false })
        #expect(t2.exists("two.md") && !t2.exists("one.md"))
    }

    @Test func aDocumentEditedAfterThePreviewStopsTheCommitAndNothingChanges() throws {
        let t = try setup(); defer { t.clean() }
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")])
        try t.write("index.md", "See [a](notes/a.md) and a new link [a again](notes/a.md).\n")
        let before = t.snapshot()
        #expect(throws: LinkRewriteWriteError.self) { try session.commit(backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        #expect(t.snapshot() == before)
    }

    @Test func aDocumentOpenForEditingStopsTheCommit() throws {
        let t = try setup(); defer { t.clean() }
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")])
        let before = t.snapshot()
        #expect(throws: LinkRewriteWriteError.editInProgress("index.md")) { try session.commit(backupDirectory: t.backup, isBeingEdited: { $0 == "index.md" }) }
        #expect(t.snapshot() == before)
    }

    @Test func aBigDocumentIsNamedAndNotChanged() throws {
        let t = try setup(); defer { t.clean() }
        let big = String(repeating: "x", count: LinkUpdateSession.maxDocumentBytes + 1)
        try t.write("huge.md", big + "\n[a](notes/a.md)\n")
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")])
        #expect(session.preview.notRead == ["huge.md"])
        #expect(!session.preview.changedDocuments.contains("huge.md"))
    }

    @Test func aMissingWorkspaceAndACancelAreReported() throws {
        #expect(throws: LinkUpdateError.self) { try LinkUpdateSession.prepare(root: "/no/such/folder/here", moves: []) }
        let t = try setup(); defer { t.clean() }
        #expect(throws: LinkRewriteError.cancelled) { try LinkUpdateSession.prepare(root: t.root, moves: [], isCancelled: { true }) }
    }
}
