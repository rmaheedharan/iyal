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
        #expect(session.preview.notChecked == [LinkUpdateNotChecked(path: "huge.md", reason: .fileTooBig)])
        #expect(!session.preview.changedDocuments.contains("huge.md"))
    }

    @Test func aMissingWorkspaceAndACancelAreReported() throws {
        #expect(throws: LinkUpdateError.self) { try LinkUpdateSession.prepare(root: "/no/such/folder/here", moves: []) }
        let t = try setup(); defer { t.clean() }
        #expect(throws: LinkRewriteError.cancelled) { try LinkUpdateSession.prepare(root: t.root, moves: [], isCancelled: { true }) }
    }

    /// The real disk, except for what a test turns on: a folder that cannot be listed, a file that cannot be read,
    /// and a count of the files that were read.
    final class OddDisk: RewriteFileSystem, @unchecked Sendable {
        let real = PosixRewriteFileSystem()
        var unlistable: Set<String> = []
        var unreadable: Set<String> = []
        var reads: [String] = []
        func info(_ path: String) -> RewriteItemInfo { real.info(path) }
        func read(_ path: String) throws -> [UInt8] {
            reads.append((path as NSString).lastPathComponent)
            if unreadable.contains((path as NSString).lastPathComponent) { throw CocoaError(.fileReadNoPermission) }
            return try real.read(path)
        }
        func writeNew(in directory: String, bytes: [UInt8], mode: UInt16) throws -> String { try real.writeNew(in: directory, bytes: bytes, mode: mode) }
        func replace(_ temp: String, over target: String) throws { try real.replace(temp, over: target) }
        func renameNoReplace(_ from: String, _ to: String) throws { try real.renameNoReplace(from, to) }
        func remove(_ path: String) throws { try real.remove(path) }
        func makeDirectory(_ path: String) throws { try real.makeDirectory(path) }
        func listDirectory(_ path: String) -> [String] { real.listDirectory(path) }
        func listDirectoryChecked(_ path: String) throws -> [String] {
            if unlistable.contains((path as NSString).lastPathComponent) { throw CocoaError(.fileReadNoPermission) }
            return try real.listDirectoryChecked(path)
        }
        func sameItem(_ a: String, _ b: String) -> Bool { real.sameItem(a, b) }
        func realPath(_ path: String) -> String? { real.realPath(path) }
        func copyMetadata(from source: String, to target: String) throws { try real.copyMetadata(from: source, to: target) }
    }

    @Test func aFolderThatCannotBeListedIsNamedInThePreview() throws {
        let t = try setup(); defer { t.clean() }
        try t.write("locked/x.md", "[a](../notes/a.md)\n")
        let disk = OddDisk(); disk.unlistable = ["locked"]
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")], fileSystem: disk)
        #expect(session.preview.notChecked == [LinkUpdateNotChecked(path: "locked", reason: .folderUnreadable)])
        #expect(Set(session.preview.changedDocuments) == ["index.md"])
    }

    @Test func aFileThatCannotBeReadHasItsOwnReasonAndAFolderThatIsTooDeepIsNamed() throws {
        let t = try setup(); defer { t.clean() }
        try t.write("secret.md", "[a](notes/a.md)\n")
        var deep = ""
        for _ in 0...(LinkUpdateSession.maxDepth + 1) { deep += "d/" }
        try t.write(deep + "bottom.md", "[a](notes/a.md)\n")
        let disk = OddDisk(); disk.unreadable = ["secret.md"]
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")], fileSystem: disk)
        let reasons = Dictionary(uniqueKeysWithValues: session.preview.notChecked.map { ($0.path, $0.reason) })
        #expect(reasons["secret.md"] == .fileUnreadable)
        #expect(reasons.values.contains(.folderTooDeep))
        #expect(!session.preview.changedDocuments.contains("secret.md"))
    }

    @Test func aFileOverTheLimitIsNotReadAtAll() throws {
        let t = try setup(); defer { t.clean() }
        try t.write("huge.md", String(repeating: "x", count: LinkUpdateSession.maxDocumentBytes + 1))
        let disk = OddDisk()
        _ = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")], fileSystem: disk)
        #expect(!disk.reads.contains("huge.md"))
        #expect(disk.reads.contains("index.md"))
    }

    @Test func aFolderMoveIsBusyWhenADocumentInsideItIsOpen() throws {
        let t = try setup(); defer { t.clean() }
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes", to: "papers")])
        let before = t.snapshot()
        #expect(throws: LinkRewriteWriteError.editInProgress("notes")) { try session.commit(backupDirectory: t.backup, isBeingEdited: { $0 == "notes/b.md" }) }
        #expect(t.snapshot() == before)
    }

    // LINKS-UI-F2: an open file inside a moved folder is busy, also when the file was not read for the preview.
    @Test func anOpenFileThatWasNotReadStillMakesAFolderBusyAndStopsTheUndo() throws {
        let t = try setup(); defer { t.clean() }
        try t.write("notes/data.txt", "plain text, not Markdown\n")
        let before = t.snapshot()
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes", to: "ideas")])
        #expect(!session.documentPaths.contains("notes/data.txt"))
        #expect(throws: LinkRewriteWriteError.editInProgress("notes")) {
            try session.commit(backupDirectory: t.backup, isBeingEdited: { _ in false }, openFiles: ["notes/data.txt"])
        }
        #expect(t.snapshot() == before)
        // The same files elsewhere do not matter.
        let receipt = try session.commit(backupDirectory: t.backup, isBeingEdited: { _ in false }, openFiles: ["index.md", "notesx/a.md"])
        let after = t.snapshot()
        // Undo asks about the place the files have now.
        #expect(throws: LinkRewriteWriteError.editInProgress("ideas")) {
            try LinkUpdateSession.undo(receipt, isBeingEdited: { _ in false }, openFiles: ["ideas/data.txt"])
        }
        #expect(t.snapshot() == after)
        try LinkUpdateSession.undo(receipt, isBeingEdited: { _ in false }, openFiles: ["index.md"])
        #expect(t.snapshot() == before)
    }

    @Test func theSessionCanBePassedBetweenThreads() async throws {
        let t = try setup(); defer { t.clean() }
        let session = try LinkUpdateSession.prepare(root: t.root, moves: [LinkMove(from: "notes/a.md", to: "notes/alpha.md")])
        let count = await Task.detached { session.preview.changes.count }.value
        #expect(count == session.preview.changes.count)
    }
}
