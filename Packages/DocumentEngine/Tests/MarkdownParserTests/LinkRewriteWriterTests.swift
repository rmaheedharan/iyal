// covers: AC-WORK-007
// Writing link rewrites and moves to disk as one step, with rollback and undo (FILEOPS-LINKS-002).
import Foundation
import Testing
@testable import MarkdownParser

/// Fails the N-th changing operation (and, when `failForever`, every later one), so every step can be tested.
final class FailingFileSystem: RewriteFileSystem, @unchecked Sendable {
    let real = PosixRewriteFileSystem()
    var failAt: Int?
    var failForever = false
    var count = 0
    struct Injected: Error {}
    func tick() throws {
        count += 1
        if let f = failAt, count == f || (failForever && count > f) { throw Injected() }
    }
    func info(_ path: String) -> RewriteItemInfo { real.info(path) }
    func read(_ path: String) throws -> [UInt8] { try real.read(path) }
    func writeNew(in directory: String, bytes: [UInt8], mode: UInt16) throws -> String { try tick(); return try real.writeNew(in: directory, bytes: bytes, mode: mode) }
    func replace(_ temp: String, over target: String) throws { try tick(); try real.replace(temp, over: target) }
    func renameNoReplace(_ from: String, _ to: String) throws { try tick(); try real.renameNoReplace(from, to) }
    func remove(_ path: String) throws { try real.remove(path) }
    func makeDirectory(_ path: String) throws { try tick(); try real.makeDirectory(path) }
    func realPath(_ path: String) -> String? { real.realPath(path) }
    var metadataCopies: [String] = []
    func copyMetadata(from source: String, to target: String) throws {
        try tick()
        metadataCopies.append((source as NSString).lastPathComponent)
        try real.copyMetadata(from: source, to: target)
    }
}

@Suite struct LinkRewriteWriterTests {
    struct Tree {
        let root: String
        let backup: String
        let base: URL
        init() throws {
            base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-writer-\(UUID().uuidString)")
            root = base.appendingPathComponent("ws").path
            backup = base.appendingPathComponent("app-storage/backup-1").path
            try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: base.appendingPathComponent("app-storage").path, withIntermediateDirectories: true)
        }
        func write(_ path: String, _ text: String, mode: Int = 0o644) throws {
            let url = URL(fileURLWithPath: root + "/" + path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
            chmod(url.path, mode_t(mode))
        }
        func read(_ path: String) -> String? { (try? Data(contentsOf: URL(fileURLWithPath: root + "/" + path))).map { String(decoding: $0, as: UTF8.self) } }
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: root + "/" + path) }
        /// Every file below the workspace with its bytes, to compare whole trees.
        func snapshot() -> [String: String] {
            var out: [String: String] = [:]
            let e = FileManager.default.enumerator(atPath: root)
            while let p = e?.nextObject() as? String {
                var isDir: ObjCBool = false
                _ = FileManager.default.fileExists(atPath: root + "/" + p, isDirectory: &isDir)
                out[p] = isDir.boolValue ? "<dir>" : read(p) ?? "<unreadable>"
            }
            return out
        }
        func clean() { try? FileManager.default.removeItem(at: base) }
    }

    func bytes(_ d: [String: String]) -> [String: [UInt8]] { d.mapValues { Array($0.utf8) } }

    /// A workspace with an index linking to a file that moves into a folder, and a document that moves with a link out.
    func scenario(_ t: Tree) throws -> (LinkRewriteResult, [LinkMove]) {
        try t.write("index.md", "[a](a.md) [d](docs/x.md)\n")
        try t.write("a.md", "# A\n")
        try t.write("docs/x.md", "[i](../index.md)\n")
        try t.write("archive/.keep", "")
        let moves = [LinkMove(from: "a.md", to: "archive/a.md"), LinkMove(from: "docs", to: "manual/docs")]
        let documents = bytes(["index.md": "[a](a.md) [d](docs/x.md)\n", "a.md": "# A\n", "docs/x.md": "[i](../index.md)\n"])
        let plan = try LinkRewrite.plan(moves: moves, documents: documents)
        return (try LinkRewrite.apply(plan, to: documents), moves)
    }

    @Test func editsAndMovesAreWrittenTogetherAndNoTemporaryFileStays() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        #expect(t.read("index.md") == "[a](archive/a.md) [d](manual/docs/x.md)\n")
        #expect(t.read("manual/docs/x.md") == "[i](../../index.md)\n")
        #expect(t.read("archive/a.md") == "# A\n")
        #expect(!t.exists("a.md") && !t.exists("docs"))
        #expect(t.snapshot().keys.allSatisfy { !$0.contains(".iyal-tmp-") })
    }

    @Test func permissionsAreKept() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("i.md", "[a](a.md)\n", mode: 0o600); try t.write("a.md", "x")
        let docs = bytes(["i.md": "[a](a.md)\n"])
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: docs), to: docs)
        _ = try LinkRewriteWriter.commit(result, moves: [LinkMove(from: "a.md", to: "b.md")], root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        #expect(PosixRewriteFileSystem().info(t.root + "/i.md").mode == 0o600)
        #expect(PosixRewriteFileSystem().info(t.backup).kind == .directory)
        #expect(PosixRewriteFileSystem().info(t.backup).mode == 0o700)
    }

    @Test func aFailureAtAnyStepLeavesTheWorkspaceExactlyAsItWas() throws {
        // Run the whole scenario once to count the steps, then fail each step in turn.
        var steps = 0
        do {
            let t = try Tree(); defer { t.clean() }
            let (result, moves) = try scenario(t)
            try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
            let fs = FailingFileSystem()
            _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
            steps = fs.count
        }
        #expect(steps >= 8)
        for failing in 1...steps {
            let t = try Tree(); defer { t.clean() }
            let (result, moves) = try scenario(t)
            try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
            let before = t.snapshot()
            let fs = FailingFileSystem(); fs.failAt = failing
            do {
                _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
                Issue.record("step \(failing) did not fail"); return
            } catch let e as LinkRewriteWriteError {
                guard case .failedAndRolledBack = e else { Issue.record("step \(failing): \(e)"); return }
            }
            #expect(t.snapshot() == before, "workspace changed after a failure at step \(failing)")
        }
    }

    @Test func whenTheRollbackFailsToo_theErrorNamesTheBackupWhichHoldsTheOldBytes() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        // Steps: 1 folder, 2 documents with backup, temp and attributes (6), 2 edits, then the first move (10) fails and every later step too.
        let fs = FailingFileSystem(); fs.failAt = 10; fs.failForever = true
        do { _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs); Issue.record("expected an error") }
        catch let e as LinkRewriteWriteError {
            guard case .rollbackFailed(_, _, let backup) = e else { Issue.record("got \(e)"); return }
            #expect(backup == t.backup)
            let held = try FileManager.default.contentsOfDirectory(atPath: backup).compactMap { try? String(contentsOfFile: backup + "/" + $0, encoding: .utf8) }
            #expect(held.contains("[a](a.md) [d](docs/x.md)\n") && held.contains("[i](../index.md)\n"))
        }
    }

    @Test func nothingChangesWhenTheChecksFail() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let before = t.snapshot()
        func attempt(_ expected: LinkRewriteWriteError, edited: @escaping (String) -> Bool = { _ in false }) {
            #expect(throws: expected) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: edited) }
            #expect(t.snapshot() == before)
        }
        attempt(.editInProgress("index.md"), edited: { $0 == "index.md" })
        attempt(.editInProgress("docs"), edited: { $0 == "docs" })
        // The person starts typing between the first and the second check.
        var calls = 0
        #expect(throws: LinkRewriteWriteError.editInProgress("a.md")) {
            try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { p in calls += 1; return calls > 6 && p == "a.md" })
        }
        #expect(t.snapshot() == before)
        try t.write("index.md", "[a](a.md) [d](docs/x.md) typed later\n")
        #expect(throws: LinkRewriteWriteError.documentChanged("index.md")) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
    }

    @Test func existingDestinationMissingSourceAndMissingFolderAreRefused() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("a.md", "x"); try t.write("b.md", "y")
        let empty = LinkRewriteResult(before: [:], after: [:])
        #expect(throws: LinkRewriteWriteError.destinationExists("b.md")) { try LinkRewriteWriter.commit(empty, moves: [LinkMove(from: "a.md", to: "b.md")], root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        #expect(throws: LinkRewriteWriteError.sourceMissing("zz.md")) { try LinkRewriteWriter.commit(empty, moves: [LinkMove(from: "zz.md", to: "c.md")], root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        #expect(throws: LinkRewriteWriteError.destinationFolderMissing("nope")) { try LinkRewriteWriter.commit(empty, moves: [LinkMove(from: "a.md", to: "nope/a.md")], root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        #expect(t.read("a.md") == "x" && t.read("b.md") == "y")
    }

    @Test func symbolicLinksAndHardLinkedFilesAreNotWritten() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("real.md", "[a](a.md)\n"); try t.write("a.md", "x")
        try FileManager.default.createSymbolicLink(atPath: t.root + "/link.md", withDestinationPath: "real.md")
        let docs = ["link.md": "[a](a.md)\n"]
        let moves = [LinkMove(from: "a.md", to: "b.md")]
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: bytes(docs)), to: bytes(docs))
        #expect(throws: LinkRewriteWriteError.notAnOrdinaryFile("link.md")) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        try FileManager.default.linkItem(atPath: t.root + "/real.md", toPath: t.root + "/hard.md")
        let docs2 = ["real.md": "[a](a.md)\n"]
        let result2 = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: bytes(docs2)), to: bytes(docs2))
        #expect(throws: LinkRewriteWriteError.hardLinked("real.md")) { try LinkRewriteWriter.commit(result2, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        #expect(t.read("real.md") == "[a](a.md)\n" && t.read("a.md") == "x")
    }

    @Test func unsafePathsAreRefused() throws {
        let t = try Tree(); defer { t.clean() }
        let bad = LinkRewriteResult(before: ["../outside.md": []], after: ["../outside.md": []])
        #expect(throws: LinkRewriteWriteError.invalidPath("../outside.md")) { try LinkRewriteWriter.commit(bad, moves: [], root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
    }

    @Test func undoPutsEveryByteAndNameBackAndRefusesAfterALaterEdit() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let before = t.snapshot()
        let receipt = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        let after = t.snapshot()
        // A later edit stops the undo, and nothing changes.
        try t.write("manual/docs/x.md", "[i](../../index.md)\nnew line\n")
        let edited = t.snapshot()
        #expect(throws: LinkRewriteWriteError.documentChanged("manual/docs/x.md")) { try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false }) }
        #expect(t.snapshot() == edited)
        try t.write("manual/docs/x.md", "[i](../../index.md)\n")
        #expect(t.snapshot() == after)
        try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false })
        #expect(t.snapshot() == before)
        #expect(t.snapshot().keys.allSatisfy { !$0.contains(".iyal-tmp-") })
    }

    @Test func attributesAreCopiedToEveryNewFileAndEveryRestoredFile() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let fs = FailingFileSystem()
        let receipt = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
        #expect(fs.metadataCopies.sorted() == ["index.md", "x.md"])
        fs.metadataCopies = []
        try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false }, fileSystem: fs)
        #expect(fs.metadataCopies.sorted() == ["index.md", "x.md"])
    }

    @Test func aSymbolicLinkInAParentFolderIsRefusedAndNothingOutsideIsTouched() throws {
        let t = try Tree(); defer { t.clean() }
        let outside = t.base.appendingPathComponent("outside").path
        try FileManager.default.createDirectory(atPath: outside, withIntermediateDirectories: true)
        try Data("[a](a.md)\n".utf8).write(to: URL(fileURLWithPath: outside + "/i.md"))
        try t.write("a.md", "x")
        try FileManager.default.createSymbolicLink(atPath: t.root + "/shared", withDestinationPath: outside)
        let moves = [LinkMove(from: "a.md", to: "b.md")]
        let docs = ["shared/i.md": "[a](../a.md)\n"]
        let result = LinkRewriteResult(before: bytes(["shared/i.md": "[a](a.md)\n"]), after: bytes(["shared/i.md": "[a](b.md)\n"]))
        _ = docs
        #expect(throws: LinkRewriteWriteError.unsafeFolder("shared")) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
        #expect((try? String(contentsOfFile: outside + "/i.md", encoding: .utf8)) == "[a](a.md)\n")
        // A move through a symbolic link folder is refused as well.
        try t.write("real/f.md", "y")
        try FileManager.default.createSymbolicLink(atPath: t.root + "/via", withDestinationPath: t.root + "/real")
        #expect(throws: LinkRewriteWriteError.unsafeFolder("via")) {
            try LinkRewriteWriter.commit(LinkRewriteResult(before: [:], after: [:]), moves: [LinkMove(from: "via/f.md", to: "g.md")], root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        }
        #expect(t.exists("real/f.md"))
    }

    @Test func aWorkspaceThatIsItselfAThroughALinkIsUsedByItsRealPath() throws {
        let t = try Tree(); defer { t.clean() }
        let link = t.base.appendingPathComponent("link-to-ws").path
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: t.root)
        try t.write("i.md", "[a](a.md)\n"); try t.write("a.md", "x")
        let moves = [LinkMove(from: "a.md", to: "b.md")]
        let docs = bytes(["i.md": "[a](a.md)\n"])
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: docs), to: docs)
        _ = try LinkRewriteWriter.commit(result, moves: moves, root: link, backupDirectory: t.backup, isBeingEdited: { _ in false })
        #expect(t.read("i.md") == "[a](b.md)\n" && t.exists("b.md"))
    }

    @Test func aBackupFolderInsideTheWorkspaceOrAsASymbolicLinkIsRefused() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let before = t.snapshot()
        for bad in [t.root + "/backup", t.root, t.base.path, t.root + "/docs/inner"] {
            #expect(throws: LinkRewriteWriteError.unsafeBackupFolder(bad)) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: bad, isBeingEdited: { _ in false }) }
        }
        let elsewhere = t.base.appendingPathComponent("elsewhere").path
        try FileManager.default.createDirectory(atPath: elsewhere, withIntermediateDirectories: true)
        let linkedBackup = t.base.appendingPathComponent("app-storage/linked").path
        try FileManager.default.createSymbolicLink(atPath: linkedBackup, withDestinationPath: elsewhere)
        #expect(throws: LinkRewriteWriteError.unsafeBackupFolder(linkedBackup)) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: linkedBackup, isBeingEdited: { _ in false }) }
        #expect(t.snapshot() == before)
    }

    @Test func aDocumentThePersonChangedIsNeverOverwrittenByARollbackOrAnUndo() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let receipt = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        try t.write("index.md", "[a](archive/a.md) [d](manual/docs/x.md)\nmy new text\n")
        #expect(throws: LinkRewriteWriteError.documentChanged("index.md")) { try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false }) }
        #expect(t.read("index.md") == "[a](archive/a.md) [d](manual/docs/x.md)\nmy new text\n")
    }

    @Test func aDamagedBackupIsNotWrittenBack() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let receipt = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        let backups = try FileManager.default.contentsOfDirectory(atPath: t.backup)
        for b in backups { try Data("tampered".utf8).write(to: URL(fileURLWithPath: t.backup + "/" + b)) }
        do { try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false }); Issue.record("expected an error") }
        catch let e as LinkRewriteWriteError { guard case .rollbackFailed = e else { Issue.record("got \(e)"); return } }
        #expect(t.read("index.md") == "[a](archive/a.md) [d](manual/docs/x.md)\n")
    }

    @Test func newFilesNeverCarrySpecialModeBits() throws {
        let t = try Tree(); defer { t.clean() }
        let fs = PosixRewriteFileSystem()
        let path = try fs.writeNew(in: t.root, bytes: [1], mode: 0o4755)
        #expect(fs.info(path).mode == 0o755)
    }

    @Test func aFolderTurnedIntoASymbolicLinkWhileStagingStopsTheCommit() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("docs/i.md", "[a](../a.md)\n"); try t.write("a.md", "x"); try t.write("other/keep.md", "k")
        let moves = [LinkMove(from: "a.md", to: "b.md")]
        let docs = bytes(["docs/i.md": "[a](../a.md)\n"])
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: docs), to: docs)
        // On the second round of checks the folder docs becomes a symbolic link to another folder.
        var rounds = 0
        let before = t.snapshot()
        #expect(throws: LinkRewriteWriteError.unsafeFolder("docs")) {
            try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { p in
                rounds += 1
                if rounds == 2 {   // the last question of the first round (document, then move source)
                    try? FileManager.default.moveItem(atPath: t.root + "/docs", toPath: t.root + "/docs-real")
                    try? FileManager.default.createSymbolicLink(atPath: t.root + "/docs", withDestinationPath: t.root + "/docs-real")
                }
                return false
            })
        }
        #expect(t.read("docs-real/i.md") == "[a](../a.md)\n" && t.exists("a.md") && !t.exists("b.md"))
        #expect(t.snapshot().keys.allSatisfy { !$0.contains(".iyal-tmp-") })
        _ = before
    }
}
