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
    var manifestReplaces = 0
    var failManifestReplacesFrom: Int?     // fail every replace of the manifest from this one on (1 = the first)
    func replace(_ temp: String, over target: String) throws {
        if target.hasSuffix("/manifest.json") { manifestReplaces += 1; if let f = failManifestReplacesFrom, manifestReplaces >= f { try? real.remove(temp); throw Injected() } }
        try tick(); try real.replace(temp, over: target)
    }
    func renameNoReplace(_ from: String, _ to: String) throws { try tick(); try real.renameNoReplace(from, to) }
    /// After a "crash" (failForever) nothing is cleaned up either.
    func remove(_ path: String) throws { if failForever, let f = failAt, count >= f { throw Injected() }; try real.remove(path) }
    func makeDirectory(_ path: String) throws { try tick(); try real.makeDirectory(path) }
    func realPath(_ path: String) -> String? { real.realPath(path) }
    func listDirectory(_ path: String) -> [String] { real.listDirectory(path) }
    func sameItem(_ a: String, _ b: String) -> Bool { real.sameItem(a, b) }
    var metadataCopies: [String] = []
    func copyMetadata(from source: String, to target: String) throws {
        try tick()
        metadataCopies.append((source as NSString).lastPathComponent)
        try real.copyMetadata(from: source, to: target)
    }
}

/// A disk that ignores case, like the default one of a Mac: a name finds the item whatever its case, and a rename to a
/// name that exists (also in another case, also the same item) is refused.
final class CaseInsensitiveFileSystem: RewriteFileSystem, @unchecked Sendable {
    let real = PosixRewriteFileSystem()
    struct Exists: Error {}
    var ops = 0
    var crashAt: Int?       // from this changing step on, every changing step fails (a crash)
    struct Crash: Error {}
    func tick() throws { ops += 1; if let c = crashAt, ops >= c { throw Crash() } }
    func resolve(_ path: String) -> String {
        let folder = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        let match = real.listDirectory(folder).first { $0.lowercased() == name.lowercased() }
        return match.map { folder + "/" + $0 } ?? path
    }
    func info(_ path: String) -> RewriteItemInfo { real.info(resolve(path)) }
    func read(_ path: String) throws -> [UInt8] { try real.read(resolve(path)) }
    func writeNew(in directory: String, bytes: [UInt8], mode: UInt16) throws -> String { try tick(); return try real.writeNew(in: directory, bytes: bytes, mode: mode) }
    func replace(_ temp: String, over target: String) throws { try tick(); try real.replace(temp, over: resolve(target)) }
    func renameNoReplace(_ from: String, _ to: String) throws {
        try tick()
        if real.info(resolve(to)).kind != .missing { throw Exists() }
        try real.renameNoReplace(resolve(from), to)
    }
    func remove(_ path: String) throws { if let c = crashAt, ops >= c { throw Crash() }; try real.remove(path) }
    func makeDirectory(_ path: String) throws { try tick(); try real.makeDirectory(path) }
    func realPath(_ path: String) -> String? { real.realPath(path) }
    func listDirectory(_ path: String) -> [String] { real.listDirectory(path) }
    func sameItem(_ a: String, _ b: String) -> Bool { real.sameItem(resolve(a), resolve(b)) }
    func copyMetadata(from source: String, to target: String) throws { try real.copyMetadata(from: source, to: target) }
}

@Suite struct LinkRewriteWriterTests {
    struct Tree {
        let root: String
        let backup: String
        let base: URL
        init() throws {
            // On a Mac the temporary folder is a symbolic link (/var -> /private/var); the writer works on real paths, so the tests do too.
            // `resolvingSymlinksInPath` turns /private/var back into /var, so the C call is used.
            let tempPath = FileManager.default.temporaryDirectory.path
            let temp = URL(fileURLWithPath: PosixRewriteFileSystem().realPath(tempPath) ?? tempPath)
            base = temp.appendingPathComponent("iyal-writer-\(UUID().uuidString)")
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
        // The last two steps write the "committed" note; a failure there does not undo a finished rewrite.
        for failing in 1...(steps - 2) {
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
        // Steps: folder (1), manifest (2, 3), 2 documents with backup, temp and attributes (4 to 9), manifest (10, 11), 2 edits (12, 13),
        // then the first move (14) fails and every later step too.
        let fs = FailingFileSystem(); fs.failAt = 14; fs.failForever = true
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

    // MARK: manifest, recovery, temporary files, case-only rename

    @Test func theManifestSaysCommittedAndLetsAnUndoWorkAfterARestart() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let before = t.snapshot()
        _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false })
        // "Restart": nothing is kept in memory. The receipt comes from the backup folder.
        let report = try #require(try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root))
        #expect(report.conflicts.isEmpty && report.restoredDocuments.isEmpty)
        let receipt = try #require(report.committed)
        try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false })
        #expect(t.snapshot() == before)
        #expect(try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root) == nil)
        #expect(PosixRewriteFileSystem().listDirectory(t.backup).isEmpty)
    }

    @Test func aCrashAtAnyStepIsRepairedByRecover() throws {
        // Fail step N and every step after it, so the rollback cannot run either: the state is what a crash leaves.
        var steps = 0
        do {
            let t = try Tree(); defer { t.clean() }
            let (result, moves) = try scenario(t)
            try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
            let fs = FailingFileSystem()
            _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
            steps = fs.count
        }
        #expect(steps >= 12)
        for crashAt in 1...steps {
            let t = try Tree(); defer { t.clean() }
            let (result, moves) = try scenario(t)
            try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
            let before = t.snapshot()
            let fs = FailingFileSystem(); fs.failAt = crashAt; fs.failForever = true
            _ = try? LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
            let report = try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root)
            if let report, report.committed == nil {
                #expect(report.conflicts.isEmpty, "crash at step \(crashAt): \(report.conflicts)")
            }
            #expect(t.snapshot() == before, "workspace differs after a crash at step \(crashAt) and recover")
            if report?.committed == nil { #expect(PosixRewriteFileSystem().listDirectory(t.backup).isEmpty, "backup folder not empty after step \(crashAt)") }
        }
    }

    @Test func oldTemporaryFilesAreRemovedOnlyInTheListedFoldersAndOnlyWithTheirPrefix() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        // Crash in the middle of staging: the first temporary file exists, the manifest says "staging".
        let fs = FailingFileSystem(); fs.failAt = 5; fs.failForever = true
        _ = try? LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
        try t.write(".iyal-tmp-left-over", "x"); try t.write("docs/.iyal-tmp-left-over", "x"); try t.write("keep/.iyal-tmp-elsewhere", "y"); try t.write("keep/.iyal-other", "z")
        let report = try #require(try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root))
        #expect(report.removedTemporaryFiles >= 2)
        #expect(!t.exists(".iyal-tmp-left-over") && !t.exists("docs/.iyal-tmp-left-over"))
        #expect(t.exists("keep/.iyal-tmp-elsewhere") && t.exists("keep/.iyal-other"))
    }

    @Test func aDocumentChangedAfterACrashIsALeftAloneConflictAndTheBackupStays() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let fs = FailingFileSystem(); fs.failAt = 14; fs.failForever = true      // first move fails, rollback fails
        _ = try? LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
        try t.write("index.md", "[a](archive/a.md) [d](manual/docs/x.md)\nwritten by the person\n")
        let report = try #require(try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root))
        #expect(report.conflicts == ["index.md"])
        #expect(t.read("index.md") == "[a](archive/a.md) [d](manual/docs/x.md)\nwritten by the person\n")
        #expect(!PosixRewriteFileSystem().listDirectory(t.backup).isEmpty)
    }

    @Test func aDamagedOrForeignManifestIsRefusedAndNothingIsDeleted() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("keep.md", "k")
        try FileManager.default.createDirectory(atPath: t.backup, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: URL(fileURLWithPath: t.backup + "/manifest.json"))
        #expect(throws: LinkRewriteWriteError.manifestInvalid("unreadable")) { try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root) }
        let evil = """
        {"version":1,"state":"staged","root":"\(t.root)","edits":[],"moveList":[],"temps":["/etc/passwd"],"folders":["\(t.root)"]}
        """
        try Data(evil.utf8).write(to: URL(fileURLWithPath: t.backup + "/manifest.json"))
        #expect(throws: LinkRewriteWriteError.manifestInvalid("/etc/passwd")) { try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root) }
        let foreign = evil.replacingOccurrences(of: "\"temps\":[\"/etc/passwd\"]", with: "\"temps\":[]").replacingOccurrences(of: "\"root\":\"\(t.root)\"", with: "\"root\":\"/somewhere/else\"")
        try Data(foreign.utf8).write(to: URL(fileURLWithPath: t.backup + "/manifest.json"))
        #expect(throws: LinkRewriteWriteError.manifestInvalid("another workspace")) { try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root) }
        #expect(t.read("keep.md") == "k")
    }

    @Test func aBackupFolderThatIsNotEmptyIsRefused() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: t.backup, withIntermediateDirectories: true)
        try Data("older".utf8).write(to: URL(fileURLWithPath: t.backup + "/older-backup"))
        #expect(throws: LinkRewriteWriteError.recoverFirst(t.backup)) { try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }) }
    }

    @Test func aRenameThatOnlyChangesTheCaseWorksOnADiskThatIgnoresCaseAndIsUndone() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("readme.md", "# R\n"); try t.write("index.md", "[r](readme.md)\n")
        let moves = [LinkMove(from: "readme.md", to: "README.md")]
        let docs = bytes(["index.md": "[r](readme.md)\n"])
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: docs), to: docs)
        let fs = CaseInsensitiveFileSystem()
        let before = t.snapshot()
        let receipt = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs)
        #expect(t.read("index.md") == "[r](README.md)\n")
        #expect(PosixRewriteFileSystem().listDirectory(t.root).contains("README.md") && !PosixRewriteFileSystem().listDirectory(t.root).contains("readme.md"))
        try LinkRewriteWriter.undo(receipt, isBeingEdited: { _ in false }, fileSystem: fs)
        #expect(t.snapshot() == before)
        // A different file with the same name in another case is still refused.
        try t.write("other.md", "o"); try t.write("OTHER.txt", "x")
        #expect(throws: LinkRewriteWriteError.destinationExists("OTHER.txt")) {
            try LinkRewriteWriter.commit(LinkRewriteResult(before: [:], after: [:]), moves: [LinkMove(from: "other.md", to: "OTHER.txt")], root: t.root, backupDirectory: t.base.appendingPathComponent("app-storage/b2").path, isBeingEdited: { _ in false }, fileSystem: fs)
        }
    }

    @Test func aCrashBetweenTheTwoRenamesOfACaseOnlyRenameLosesNothing() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("readme.md", "# R\n"); try t.write("index.md", "[r](readme.md)\n")
        let moves = [LinkMove(from: "readme.md", to: "README.md")]
        let docs = bytes(["index.md": "[r](readme.md)\n"])
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: docs), to: docs)
        let before = t.snapshot()
        // Find the second rename: run once to count, then crash exactly there and at every later step.
        let counting = CaseInsensitiveFileSystem()
        _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.base.appendingPathComponent("app-storage/count").path, isBeingEdited: { _ in false }, fileSystem: counting)
        let total = counting.ops
        try? FileManager.default.removeItem(atPath: t.root + "/README.md")
        try t.write("readme.md", "# R\n"); try t.write("index.md", "[r](readme.md)\n")
        #expect(t.snapshot() == before)
        var sawWaitingDocument = false
        for crash in 1...total {
            let crashing = CaseInsensitiveFileSystem(); crashing.crashAt = crash
            let backup = t.base.appendingPathComponent("app-storage/crash-\(crash)").path
            _ = try? LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: backup, isBeingEdited: { _ in false }, fileSystem: crashing)
            if t.snapshot().keys.contains(where: { $0.contains(".iyal-case-") }) { sawWaitingDocument = true }
            _ = try LinkRewriteWriter.recover(backupDirectory: backup, root: t.root, fileSystem: CaseInsensitiveFileSystem())
            #expect(t.snapshot() == before, "state differs after a crash at step \(crash)")
        }
        #expect(sawWaitingDocument, "the test never crashed between the two renames")
    }

    @Test func aCommittedNoteThatCannotBeWrittenUndoesTheWholeRewriteAfterRetries() throws {
        let t = try Tree(); defer { t.clean() }
        let (result, moves) = try scenario(t)
        try FileManager.default.createDirectory(atPath: t.root + "/manual", withIntermediateDirectories: true)
        let before = t.snapshot()
        // The third write of the manifest is the "committed" note; it fails, also on both retries.
        let fs = FailingFileSystem(); fs.failManifestReplacesFrom = 3
        do { _ = try LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: fs); Issue.record("expected an error") }
        catch let e as LinkRewriteWriteError { guard case .failedAndRolledBack(let step, _) = e else { Issue.record("got \(e)"); return }; #expect(step == "record") }
        #expect(fs.manifestReplaces == 5)    // staging, staged, and the note three times
        #expect(t.snapshot() == before)
        // Without a failure the rewrite stands.
        let t2 = try Tree(); defer { t2.clean() }
        let (result2, moves2) = try scenario(t2)
        try FileManager.default.createDirectory(atPath: t2.root + "/manual", withIntermediateDirectories: true)
        let ok = FailingFileSystem()
        _ = try LinkRewriteWriter.commit(result2, moves: moves2, root: t2.root, backupDirectory: t2.backup, isBeingEdited: { _ in false }, fileSystem: ok)
        #expect(t2.read("index.md") == "[a](archive/a.md) [d](manual/docs/x.md)\n")
    }

    @Test func aManifestWithASymbolicLinkFolderOrAnIndirectBackupIsRefused() throws {
        let t = try Tree(); defer { t.clean() }
        let outside = t.base.appendingPathComponent("outside").path
        try FileManager.default.createDirectory(atPath: outside, withIntermediateDirectories: true)
        try Data("precious".utf8).write(to: URL(fileURLWithPath: outside + "/.iyal-tmp-precious"))
        try FileManager.default.createSymbolicLink(atPath: t.root + "/shared", withDestinationPath: outside)
        try FileManager.default.createDirectory(atPath: t.backup, withIntermediateDirectories: true)
        func manifest(folders: String, backup: String = "") -> String {
            """
            {"version":1,"state":"staging","root":"\(t.root)","edits":[\(backup)],"moveList":[],"temps":[],"folders":[\(folders)]}
            """
        }
        try Data(manifest(folders: "\"\(t.root)/shared\"").utf8).write(to: URL(fileURLWithPath: t.backup + "/manifest.json"))
        #expect(throws: LinkRewriteWriteError.manifestInvalid(t.root + "/shared")) { try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root) }
        #expect((try? String(contentsOfFile: outside + "/.iyal-tmp-precious", encoding: .utf8)) == "precious")
        let deep = """
        {"oldPath":"a.md","currentPath":"a.md","backup":"\(t.backup)/sub/b","before":{"count":1,"hash":1},"after":{"count":1,"hash":2},"mode":420}
        """
        try Data(manifest(folders: "", backup: deep).utf8).write(to: URL(fileURLWithPath: t.backup + "/manifest.json"))
        #expect(throws: LinkRewriteWriteError.manifestInvalid(t.backup + "/sub/b")) { try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root) }
    }

    @Test func aDocumentThatCannotBePutBackFromItsWaitingNameIsReportedWithItsPlace() throws {
        let t = try Tree(); defer { t.clean() }
        try t.write("readme.md", "# R\n"); try t.write("index.md", "[r](readme.md)\n")
        let moves = [LinkMove(from: "readme.md", to: "README.md")]
        let docs = bytes(["index.md": "[r](readme.md)\n"])
        let result = try LinkRewrite.apply(try LinkRewrite.plan(moves: moves, documents: docs), to: docs)
        // Crash right after the first rename (step 10 is the second rename).
        let crashing = CaseInsensitiveFileSystem(); crashing.crashAt = 10
        _ = try? LinkRewriteWriter.commit(result, moves: moves, root: t.root, backupDirectory: t.backup, isBeingEdited: { _ in false }, fileSystem: crashing)
        let waiting = try #require(PosixRewriteFileSystem().listDirectory(t.root).first { $0.hasPrefix(".iyal-case-") })
        // Meanwhile the person (or a program) made a new file with the old name.
        // (On a disk that ignores case both names are one file; the order keeps the test true on both kinds of disk.)
        try t.write("README.md", "other\n"); try t.write("readme.md", "new file\n")
        let report = try #require(try LinkRewriteWriter.recover(backupDirectory: t.backup, root: t.root, fileSystem: PosixRewriteFileSystem()))
        #expect(report.conflicts.contains(t.root + "/" + waiting))
        #expect(t.exists(waiting) && t.read("readme.md") == "new file\n")
        #expect(!PosixRewriteFileSystem().listDirectory(t.backup).isEmpty)
    }
}
