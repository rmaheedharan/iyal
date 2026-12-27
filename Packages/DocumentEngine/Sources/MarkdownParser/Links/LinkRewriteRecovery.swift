// FR-DOC-008, AC-WORK-007 (FILEOPS-LINKS-002): the manifest that `LinkRewriteWriter` keeps in its backup folder, and
// the recovery that uses it after a crash.
//
// The manifest (`manifest.json`, replaced atomically) is written three times: before staging ("staging"), after the
// backups and temporary files exist and before the first rename ("staged"), and after the last step ("committed").
// Recovery reads it as untrusted data (it lives in application storage, but a damaged file must not make the app
// delete or write the wrong things):
//   - "staging": the workspace was not touched; the temporary files in the listed folders are removed.
//   - "staged": some steps may have happened. The moves are looked at one by one (newest first) and undone, then
//     each document that holds the new bytes gets the old bytes back from the backup; a document that holds the old
//     bytes needs nothing; a document that holds anything else is a conflict and is left alone. Nothing is deleted
//     while a conflict remains, so the person keeps the backup.
//   - "committed": nothing to repair; the receipt for an undo is returned, so the undo works after a restart too.
// Only files named `.iyal-tmp-*` and `manifest.json` are ever removed, only in the listed folders and the backup folder.
// A document that waits under `.iyal-case-*` in the middle of a case-only rename is renamed back, never removed.

import Foundation

extension LinkRewriteWriter {
    struct Manifest: Codable, Equatable {
        enum State: String, Codable { case staging, staged, committed }
        struct Edit: Codable, Equatable {
            var oldPath: String, currentPath: String, backup: String
            var before: Fingerprint, after: Fingerprint
            var mode: UInt16
            init(_ e: LinkRewriteReceipt.Edit) {
                oldPath = e.oldPath; currentPath = e.currentPath; backup = e.backup; before = e.before; after = e.after; mode = e.mode
            }
            var receiptEdit: LinkRewriteReceipt.Edit {
                LinkRewriteReceipt.Edit(oldPath: oldPath, currentPath: currentPath, backup: backup, before: before, after: after, mode: mode)
            }
        }
        struct Move: Codable, Equatable { var from: String, to: String }
        var version = 1
        var state: State
        var root: String
        var edits: [Edit]
        var moveList: [Move]
        var temps: [String]
        var folders: [String]
        /// The names that case-only renames pass through, written before the first rename (nil in a manifest without any).
        var caseTemps: [String]?

        init(state: State, root: String, edits: [Edit], moves: [LinkMove], temps: [String], folders: [String]) {
            self.state = state; self.root = root; self.edits = edits
            self.moveList = moves.map { Move(from: $0.from, to: $0.to) }
            self.temps = temps; self.folders = folders
            let waiting = moves.filter(LinkRewriteWriter.isCaseOnly).map { LinkRewriteWriter.caseTempPath(root + "/" + $0.from, root + "/" + $0.to) }
            caseTemps = waiting.isEmpty ? nil : waiting
        }
        var moves: [LinkMove] { moveList.map { LinkMove(from: $0.from, to: $0.to) } }
    }

    static let manifestName = "manifest.json"

    static func writeManifest(_ manifest: Manifest, to directory: String, fs: RewriteFileSystem) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(manifest)
        let temp = try fs.writeNew(in: directory, bytes: Array(data), mode: 0o600)
        do { try fs.replace(temp, over: directory + "/" + manifestName) } catch { try? fs.remove(temp); throw error }
    }

    /// Removes the manifest and every backup or temporary file of one rewrite from its backup folder.
    static func discard(backupDirectory: String, fs: RewriteFileSystem) {
        for name in fs.listDirectory(backupDirectory) where name == manifestName || name.hasPrefix(".iyal-tmp-") {
            try? fs.remove(backupDirectory + "/" + name)
        }
    }

    public struct RecoveryReport: Sendable, Equatable {
        public var movedBack: [String] = []
        public var restoredDocuments: [String] = []
        /// Documents (or moves) that hold something else than the old or the new state. They are left as they are.
        public var conflicts: [String] = []
        public var removedTemporaryFiles = 0
        /// For a rewrite that finished: the receipt, so that the person can still undo it.
        public var committed: LinkRewriteReceipt?
    }

    /// Looks into a backup folder. nil when there is no manifest (nothing to recover).
    public static func recover(backupDirectory: String, root givenRoot: String,
                               fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> RecoveryReport? {
        let root = try realRoot(givenRoot, fs: fs)
        try checkBackupFolder(backupDirectory, root: root, fs: fs)
        guard fs.info(backupDirectory + "/" + manifestName).kind == .file else {
            // No manifest: a crash while it was first written. Only leftovers of that write can be here.
            for name in fs.listDirectory(backupDirectory) where name.hasPrefix(".iyal-tmp-") { try? fs.remove(backupDirectory + "/" + name) }
            return nil
        }
        guard let data = try? fs.read(backupDirectory + "/" + manifestName),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(data)), manifest.version == 1 else {
            throw LinkRewriteWriteError.manifestInvalid("unreadable")
        }
        guard manifest.root == root else { throw LinkRewriteWriteError.manifestInvalid("another workspace") }
        let workspacePaths = manifest.edits.flatMap { [$0.oldPath, $0.currentPath] } + manifest.moves.flatMap { [$0.from, $0.to] }
        for p in workspacePaths where !validPath(p) { throw LinkRewriteWriteError.manifestInvalid(p) }
        // Every backup is a direct child of the backup folder.
        for e in manifest.edits where !isInside(e.backup, folder: backupDirectory) || parentOf(e.backup) != backupDirectory { throw LinkRewriteWriteError.manifestInvalid(e.backup) }
        for f in manifest.folders where !(f == root || isInside(f, folder: root)) { throw LinkRewriteWriteError.manifestInvalid(f) }
        for t in manifest.temps where !(isInside(t, folder: root) || isInside(t, folder: backupDirectory)) || !(t.split(separator: "/").last.map { $0.hasPrefix(".iyal-tmp-") } ?? false) {
            throw LinkRewriteWriteError.manifestInvalid(t)
        }
        for c in manifest.caseTemps ?? [] where !isInside(c, folder: root) || !(c.split(separator: "/").last.map { $0.hasPrefix(".iyal-case-") } ?? false) {
            throw LinkRewriteWriteError.manifestInvalid(c)
        }
        // Nothing is listed or removed through a symbolic link: every folder and every parent of a temporary file must
        // be its own real path.
        for folder in manifest.folders + manifest.temps.map(parentOf) + (manifest.caseTemps ?? []).map(parentOf) {
            if let real = fs.realPath(folder), real != folder { throw LinkRewriteWriteError.manifestInvalid(folder) }
        }
        try checkParents(workspacePaths, root: root, fs: fs)

        var report = RecoveryReport()
        func sweep() {
            for t in manifest.temps where fs.info(t).kind == .file { try? fs.remove(t); report.removedTemporaryFiles += 1 }
            for folder in manifest.folders {
                for name in fs.listDirectory(folder) where name.hasPrefix(".iyal-tmp-") && fs.info(folder + "/" + name).kind == .file {
                    try? fs.remove(folder + "/" + name); report.removedTemporaryFiles += 1
                }
            }
        }
        switch manifest.state {
        case .committed:
            report.committed = LinkRewriteReceipt(root: root, edits: manifest.edits.map(\.receiptEdit), moves: manifest.moves, backupDirectory: backupDirectory)
            return report
        case .staging:
            sweep(); discard(backupDirectory: backupDirectory, fs: fs)
            return report
        case .staged:
            for m in manifest.moves.reversed() {
                let from = root + "/" + m.from, to = root + "/" + m.to
                let caseOnly = isCaseOnly(LinkMove(from: m.from, to: m.to))
                let toExists = fs.info(to).kind != .missing, fromExists = fs.info(from).kind != .missing
                let waiting = caseOnly ? caseTempPath(from, to) : nil
                let waitingExists = waiting.map { fs.info($0).kind != .missing } ?? false
                if let waiting, waitingExists, !((manifest.caseTemps ?? []).contains(waiting) && (!fromExists || !toExists)) {
                    // A document waits under its temporary name and cannot be put back safely (a name is taken again, or
                    // the name is not in the manifest). It is reported with its place, never skipped and never removed.
                    report.conflicts.append(waiting)
                } else if let waiting, waitingExists {
                    // The crash came between the two renames of a case-only rename: the item waits under its temporary
                    // name. It gets its first name back. (The name is not `.iyal-tmp-*`, so no cleanup touches it.)
                    do { try fs.renameNoReplace(waiting, from); report.movedBack.append(m.to) } catch { report.conflicts.append(waiting) }
                } else if caseOnly && toExists && fs.sameItem(from, to) {
                    // One item: it has either name. If the name on disk is the new one, it is moved; look at the folder.
                    let newName = String(m.to.split(separator: "/").last ?? "")
                    if fs.listDirectory(parentOf(to)).contains(newName) {
                        do { try renameOne(to, from, caseOnly: true, fs: fs); report.movedBack.append(m.to) } catch { report.conflicts.append(m.to) }
                    }
                } else if toExists && !fromExists {
                    do { try renameOne(to, from, caseOnly: false, fs: fs); report.movedBack.append(m.to) } catch { report.conflicts.append(m.to) }
                } else if toExists && fromExists {
                    report.conflicts.append(m.to)
                }
            }
            for e in manifest.edits {
                let path = root + "/" + e.oldPath
                guard let current = try? fs.read(path) else { report.conflicts.append(e.oldPath); continue }
                let fingerprint = Fingerprint(current)
                if fingerprint == e.before { continue }
                if fingerprint == e.after {
                    do { try restore(e.receiptEdit, root: root, path: e.oldPath, fs: fs); report.restoredDocuments.append(e.oldPath) }
                    catch { report.conflicts.append(e.oldPath) }
                } else { report.conflicts.append(e.oldPath) }
            }
            sweep()
            if report.conflicts.isEmpty { discard(backupDirectory: backupDirectory, fs: fs) }
            return report
        }
    }

    private static func isInside(_ path: String, folder: String) -> Bool {
        path.hasPrefix(folder + "/") && validAbsoluteForRecovery(path)
    }

    private static func validAbsoluteForRecovery(_ p: String) -> Bool {
        !p.contains("\0") && !p.split(separator: "/", omittingEmptySubsequences: false).dropFirst().contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }
}
