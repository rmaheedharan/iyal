// FR-DOC-008, AC-WORK-007 (FILEOPS-LINKS-002): writes a `LinkRewriteResult` to disk together with the file moves, as
// one step that either happens completely or not at all, and can be undone once.
//
// Order of work:
//   1. Checks, before anything is written: every changed document is an ordinary file (not a symbolic link, not hard
//      linked), holds exactly the bytes the plan was made from, and nothing is open for editing; every move has an
//      existing source, a free destination and an existing destination folder.
//   2. Staging: the new bytes of each document go to a temporary file in the same folder (same permissions), and the
//      old bytes go to the backup folder that the caller gives (application storage, never the workspace).
//   3. The checks run again (the person may have started typing), then each temporary file is renamed over its
//      document (one atomic step each), then the moves are done. A move never replaces anything.
//   4. If any step fails, the finished steps are undone in reverse order: moves are renamed back, documents are
//      restored from the backup through a temporary file. Temporary files are removed in every case. If even the
//      rollback fails, the error names the backup folder, which then still holds the old bytes.
// The result is a receipt; `undo` runs the same steps backwards, after checking that the documents still hold the
// bytes that were written (a change made since is never overwritten).
//
// A crash in the middle can leave `.iyal-tmp-*` files next to the documents and in the backup folder. They are
// never read, and the old bytes are in the backup folder.
//
// Limit: between a check and the rename another program can still change a file (check-then-act). The rename
// never replaces a different item with a move, and a document replaced by a program after the second check is
// not seen. The old bytes stay in the backup folder.

import Foundation

public enum RewriteItemKind: Sendable, Equatable { case missing, file, directory, symlink, other }

public struct RewriteItemInfo: Sendable, Equatable {
    public var kind: RewriteItemKind
    public var mode: UInt16
    public var linkCount: Int
    /// Size in bytes (files). Zero when not known.
    public var size: Int64
    public init(kind: RewriteItemKind, mode: UInt16 = 0, linkCount: Int = 1, size: Int64 = 0) { self.kind = kind; self.mode = mode; self.linkCount = linkCount; self.size = size }
}

/// The few file operations the writer needs. Paths are absolute. The real one is `PosixRewriteFileSystem`; tests
/// give one that fails on purpose.
public protocol RewriteFileSystem {
    func info(_ path: String) -> RewriteItemInfo
    func read(_ path: String) throws -> [UInt8]
    /// Creates a new file with a fresh name in `directory` (exclusive create, no symlink follow), writes and syncs it.
    func writeNew(in directory: String, bytes: [UInt8], mode: UInt16) throws -> String
    /// Atomic: `temp` becomes `target`.
    func replace(_ temp: String, over target: String) throws
    /// Atomic and never replaces: fails when `to` exists.
    func renameNoReplace(_ from: String, _ to: String) throws
    func remove(_ path: String) throws
    func makeDirectory(_ path: String) throws
    /// The names (not paths) inside a folder; empty when it is missing.
    func listDirectory(_ path: String) -> [String]
    /// Like `listDirectory`, but a folder that cannot be read throws, so that the caller can say so.
    func listDirectoryChecked(_ path: String) throws -> [String]
    /// True when both paths are the same item on disk (same device and inode), also through different spellings.
    func sameItem(_ a: String, _ b: String) -> Bool
    /// The real path (symbolic links resolved), or nil when nothing is there.
    func realPath(_ path: String) -> String?
    /// Copies extended attributes and access control lists from `source` to `target` (a new temporary file), so that
    /// a rename over the document does not lose them. macOS: `copyfile(COPYFILE_XATTR | COPYFILE_ACL)`.
    func copyMetadata(from source: String, to target: String) throws
}

extension RewriteFileSystem {
    public func listDirectoryChecked(_ path: String) throws -> [String] { listDirectory(path) }
}

public enum LinkRewriteWriteError: Error, Sendable, Equatable {
    case editInProgress(String)
    case documentChanged(String)
    case notAnOrdinaryFile(String)
    case hardLinked(String)
    case sourceMissing(String)
    case destinationExists(String)
    case destinationFolderMissing(String)
    case invalidPath(String)
    /// The workspace folder, or the parent folder of a path, is not a real folder inside it (a symbolic link on the way).
    case unsafeFolder(String)
    /// The backup folder is inside the workspace, or is a symbolic link.
    case unsafeBackupFolder(String)
    /// The backup copy of a document is not the file that was saved (changed or damaged).
    case backupDamaged(String)
    /// The backup folder is not empty: an earlier rewrite stopped there. `LinkRewriteWriter.recover` must run first.
    case recoverFirst(String)
    /// The manifest in the backup folder is missing parts, belongs to another workspace, or names paths it must not.
    case manifestInvalid(String)
    /// A step failed and everything done before it was undone.
    case failedAndRolledBack(step: String, message: String)
    /// A step failed and the rollback failed too. `backup` still holds the old bytes of every changed document.
    case rollbackFailed(step: String, message: String, backup: String)
}

/// What `commit` did, for one `undo`.
public struct LinkRewriteReceipt: Sendable, Equatable {
    struct Edit: Sendable, Equatable {
        let oldPath: String       // workspace path before the moves
        let currentPath: String   // workspace path after the moves
        let backup: String        // absolute path of the old bytes
        let before: Fingerprint
        let after: Fingerprint
        let mode: UInt16
    }
    let root: String
    let edits: [Edit]
    let moves: [LinkMove]
    public let backupDirectory: String
}

public enum LinkRewriteWriter {
    /// `isBeingEdited` is asked for every changed document and every move source (workspace paths, before the move),
    /// twice: before staging and again just before the first rename. A true answer stops the work.
    public static func commit(_ result: LinkRewriteResult, moves: [LinkMove], root givenRoot: String, backupDirectory: String,
                              isBeingEdited: (String) -> Bool, fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> LinkRewriteReceipt {
        let index = try LinkRewrite.MoveIndex(moves)
        let allPaths = Array(result.after.keys) + moves.flatMap { [$0.from, $0.to] }
        for p in allPaths { guard validPath(p) else { throw LinkRewriteWriteError.invalidPath(p) } }
        let paths = result.after.keys.sorted()
        // The real workspace folder; everything below is checked against it, and used from it.
        let root = try realRoot(givenRoot, fs: fs)
        try checkBackupFolder(backupDirectory, root: root, fs: fs)
        // One folder per rewrite: it holds this rewrite's backups and its manifest, and nothing else.
        guard fs.listDirectory(backupDirectory).isEmpty else { throw LinkRewriteWriteError.recoverFirst(backupDirectory) }

        func checks() throws {
            // Also in the second round: a folder may have been replaced by a symbolic link while staging.
            try checkParents(allPaths, root: root, fs: fs)
            for p in paths {
                let abs = root + "/" + p
                if isBeingEdited(p) { throw LinkRewriteWriteError.editInProgress(p) }
                let i = fs.info(abs)
                guard i.kind == .file else { throw LinkRewriteWriteError.notAnOrdinaryFile(p) }
                guard i.linkCount <= 1 else { throw LinkRewriteWriteError.hardLinked(p) }
                guard let onDisk = try? fs.read(abs), onDisk == result.before[p] else { throw LinkRewriteWriteError.documentChanged(p) }
            }
            for m in moves {
                if isBeingEdited(m.from) { throw LinkRewriteWriteError.editInProgress(m.from) }
                let sourceKind = fs.info(root + "/" + m.from).kind
                guard sourceKind != .missing else { throw LinkRewriteWriteError.sourceMissing(m.from) }
                guard sourceKind == .file || sourceKind == .directory else { throw LinkRewriteWriteError.notAnOrdinaryFile(m.from) }
                // A rename that only changes the case of a name finds "itself" at the destination on a disk that ignores case.
                if isCaseOnly(m), fs.info(caseTempPath(root + "/" + m.from, root + "/" + m.to)).kind != .missing {
                    throw LinkRewriteWriteError.recoverFirst(backupDirectory)
                }
                if fs.info(root + "/" + m.to).kind != .missing {
                    guard isCaseOnly(m), fs.sameItem(root + "/" + m.from, root + "/" + m.to) else { throw LinkRewriteWriteError.destinationExists(m.to) }
                }
                let parent = parentOf(m.to)
                guard parent.isEmpty || fs.info(root + "/" + parent).kind == .directory else { throw LinkRewriteWriteError.destinationFolderMissing(parent) }
            }
        }
        try checks()

        // Staging. Nothing in the workspace changes yet; only temporary files appear next to the documents.
        var temps: [String: String] = [:]
        var edits: [LinkRewriteReceipt.Edit] = []
        func cleanTemps() { for t in temps.values { try? fs.remove(t) } }
        func discardAll() { discard(backupDirectory: backupDirectory, fs: fs) }
        do {
            try fs.makeDirectory(backupDirectory)
            let folders = Array(Set(paths.map { parentOf($0).isEmpty ? root : root + "/" + parentOf($0) })).sorted()
            // Before anything is staged: if the process dies from here on, `recover` can clean up.
            try writeManifest(Manifest(state: .staging, root: root, edits: [], moves: moves, temps: [], folders: folders), to: backupDirectory, fs: fs)
            for p in paths {
                let abs = root + "/" + p
                let mode = fs.info(abs).mode
                let backup = try fs.writeNew(in: backupDirectory, bytes: result.before[p]!, mode: 0o600)
                let temp = try fs.writeNew(in: folderPath(root, parentOf(p)), bytes: result.after[p]!, mode: mode)
                temps[p] = temp
                try fs.copyMetadata(from: abs, to: temp)
                edits.append(LinkRewriteReceipt.Edit(oldPath: p, currentPath: index.mapped(p) ?? p, backup: backup,
                                                     before: Fingerprint(result.before[p]!), after: Fingerprint(result.after[p]!), mode: mode))
            }
            try checks()
            try writeManifest(Manifest(state: .staged, root: root, edits: edits.map(Manifest.Edit.init), moves: moves,
                                       temps: Array(temps.values), folders: folders), to: backupDirectory, fs: fs)
        } catch let e as LinkRewriteWriteError {
            cleanTemps(); discardAll(); throw e
        } catch {
            cleanTemps(); discardAll()
            throw LinkRewriteWriteError.failedAndRolledBack(step: "staging", message: "\(error)")
        }

        // The steps. `done` is what has happened, newest last.
        var done: [Done] = []
        func rollback(_ step: String, _ cause: Error) -> LinkRewriteWriteError {
            cleanTemps()
            var failed = false
            for d in done.reversed() {
                do { try revert(d, root: root, fs: fs) } catch { failed = true }
            }
            if failed { return .rollbackFailed(step: step, message: "\(cause)", backup: backupDirectory) }
            discardAll()
            return .failedAndRolledBack(step: step, message: "\(cause)")
        }
        for e in edits {
            do { try fs.replace(temps[e.oldPath]!, over: root + "/" + e.oldPath); temps[e.oldPath] = nil; done.append(.edited(e)) }
            catch { throw rollback("edit " + e.oldPath, error) }
        }
        for m in moves {
            do { try renameOne(root + "/" + m.from, root + "/" + m.to, caseOnly: isCaseOnly(m), fs: fs); done.append(.moved(m)) }
            catch { throw rollback("move " + m.from, error) }
        }
        // The manifest now says "committed": a restart can still offer the undo. If this note cannot be written, a
        // restart would roll the finished rewrite back by surprise, so the whole rewrite is undone now instead.
        do {
            let note = Manifest(state: .committed, root: root, edits: edits.map(Manifest.Edit.init), moves: moves, temps: [], folders: [])
            var lastError: Error?
            for _ in 0..<3 {
                do { try writeManifest(note, to: backupDirectory, fs: fs); lastError = nil; break } catch { lastError = error }
            }
            if let lastError { throw lastError }
        } catch { throw rollback("record", error) }
        return LinkRewriteReceipt(root: root, edits: edits, moves: moves, backupDirectory: backupDirectory)
    }

    /// Puts everything back: moves first (in reverse), then the old bytes of the documents. Stops before the first
    /// change when a document no longer holds the bytes that `commit` wrote or a move target is gone or taken.
    public static func undo(_ receipt: LinkRewriteReceipt, isBeingEdited: (String) -> Bool, openFiles: [String] = [],
                            fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws {
        // An open file inside a moved item (at its place now) stops the undo before the first change.
        for m in receipt.moves {
            if isBeingEdited(m.to) || openFiles.contains(where: { $0 == m.to || $0.hasPrefix(m.to + "/") }) { throw LinkRewriteWriteError.editInProgress(m.to) }
        }
        let root = try realRoot(receipt.root, fs: fs)
        try checkBackupFolder(receipt.backupDirectory, root: root, fs: fs)
        try checkParents(receipt.edits.map(\.currentPath) + receipt.edits.map(\.oldPath) + receipt.moves.flatMap { [$0.from, $0.to] }, root: root, fs: fs)
        for e in receipt.edits {
            if isBeingEdited(e.currentPath) { throw LinkRewriteWriteError.editInProgress(e.currentPath) }
            let abs = root + "/" + e.currentPath
            guard fs.info(abs).kind == .file else { throw LinkRewriteWriteError.notAnOrdinaryFile(e.currentPath) }
            guard let bytes = try? fs.read(abs), Fingerprint(bytes) == e.after else { throw LinkRewriteWriteError.documentChanged(e.currentPath) }
        }
        for m in receipt.moves {
            guard fs.info(root + "/" + m.to).kind != .missing else { throw LinkRewriteWriteError.sourceMissing(m.to) }
            if fs.info(root + "/" + m.from).kind != .missing {
                guard isCaseOnly(m), fs.sameItem(root + "/" + m.from, root + "/" + m.to) else { throw LinkRewriteWriteError.destinationExists(m.from) }
            }
        }
        var movedBack: [LinkMove] = []
        func rollForward(_ error: Any) -> LinkRewriteWriteError {
            for m in movedBack.reversed() { try? renameOne(root + "/" + m.from, root + "/" + m.to, caseOnly: isCaseOnly(m), fs: fs) }
            return .failedAndRolledBack(step: "undo of the moves", message: "\(error)")
        }
        for m in receipt.moves.reversed() {
            do { try renameOne(root + "/" + m.to, root + "/" + m.from, caseOnly: isCaseOnly(m), fs: fs); movedBack.append(m) } catch { throw rollForward("moving \(m.to) back to \(m.from): \(error)") }
        }
        for e in receipt.edits {
            do { try restore(e, root: root, path: e.oldPath, fs: fs) }
            catch {
                // The moves are back; some documents may still hold the new bytes. The backup folder holds all old bytes.
                throw LinkRewriteWriteError.rollbackFailed(step: "undo " + e.oldPath, message: "\(error)", backup: receipt.backupDirectory)
            }
        }
        discard(backupDirectory: receipt.backupDirectory, fs: fs)
    }

    // MARK: helpers

    private enum Done { case edited(LinkRewriteReceipt.Edit), moved(LinkMove) }

    private static func revert(_ step: Done, root: String, fs: RewriteFileSystem) throws {
        switch step {
        case .moved(let m): try renameOne(root + "/" + m.to, root + "/" + m.from, caseOnly: isCaseOnly(m), fs: fs)
        case .edited(let e): try restore(e, root: root, path: e.oldPath, fs: fs)
        }
    }

    /// The old bytes of `edit` written back over the document, through a temporary file in the same folder. The
    /// backup must still be the file that was saved, and the document must still hold what `commit` wrote: an old copy
    /// is never written over text that the person changed since.
    static func restore(_ edit: LinkRewriteReceipt.Edit, root: String, path: String, fs: RewriteFileSystem) throws {
        let bytes = try fs.read(edit.backup)
        guard Fingerprint(bytes) == edit.before else { throw LinkRewriteWriteError.backupDamaged(path) }
        let target = root + "/" + path
        guard let current = try? fs.read(target), Fingerprint(current) == edit.after else { throw LinkRewriteWriteError.documentChanged(path) }
        let temp = try fs.writeNew(in: folderPath(root, parentOf(path)), bytes: bytes, mode: edit.mode)
        do { try fs.copyMetadata(from: target, to: temp); try fs.replace(temp, over: target) } catch { try? fs.remove(temp); throw error }
    }

    /// The workspace folder as the system sees it. It must exist and be a folder.
    static func realRoot(_ root: String, fs: RewriteFileSystem) throws -> String {
        guard root.hasPrefix("/"), let real = fs.realPath(root), fs.info(real).kind == .directory else { throw LinkRewriteWriteError.unsafeFolder(root) }
        return real
    }

    /// The parent folder of every path must be a real folder inside the workspace with no symbolic link on the way:
    /// its real path is the workspace path spelled out. A folder that does not exist yet is left to the later checks.
    static func checkParents(_ paths: [String], root: String, fs: RewriteFileSystem) throws {
        var seen = Set<String>()
        for p in paths {
            let parent = parentOf(p)
            guard seen.insert(parent).inserted else { continue }
            let folder = parent.isEmpty ? root : root + "/" + parent
            guard let real = fs.realPath(folder) else { continue }
            guard real == folder else { throw LinkRewriteWriteError.unsafeFolder(parent) }
        }
    }

    /// The backup folder is outside the workspace and is not a symbolic link.
    static func checkBackupFolder(_ backup: String, root: String, fs: RewriteFileSystem) throws {
        guard backup.hasPrefix("/"), validAbsolute(backup) else { throw LinkRewriteWriteError.unsafeBackupFolder(backup) }
        let existing = fs.info(backup).kind
        guard existing == .missing || existing == .directory else { throw LinkRewriteWriteError.unsafeBackupFolder(backup) }
        let parent = parentOf(String(backup.dropFirst()))
        let parentPath = "/" + parent
        guard let realParent = fs.realPath(parentPath) else { throw LinkRewriteWriteError.unsafeBackupFolder(backup) }
        let name = String(backup.split(separator: "/").last ?? "")
        let resolved = (realParent == "/" ? "" : realParent) + "/" + name
        if resolved == root || resolved.hasPrefix(root + "/") || root.hasPrefix(resolved + "/") { throw LinkRewriteWriteError.unsafeBackupFolder(backup) }
    }

    private static func validAbsolute(_ p: String) -> Bool {
        !p.contains("\0") && !p.split(separator: "/", omittingEmptySubsequences: false).dropFirst().contains { $0.isEmpty || $0 == "." || $0 == ".." }
            && p.count > 1
    }

    /// The move only changes the case of the name (`readme.md` to `README.md`, same folder).
    static func isCaseOnly(_ m: LinkMove) -> Bool {
        m.from != m.to && LinkChecker.fold(m.from) == LinkChecker.fold(m.to)
    }

    /// A rename that never replaces. A rename that only changes the case goes through a temporary name, because a
    /// disk that ignores case sees the new name as the old item and refuses the direct rename.
    static func renameOne(_ from: String, _ to: String, caseOnly: Bool, fs: RewriteFileSystem) throws {
        guard caseOnly else { try fs.renameNoReplace(from, to); return }
        let temp = caseTempPath(from, to)
        try fs.renameNoReplace(from, temp)
        do { try fs.renameNoReplace(temp, to) } catch {
            try? fs.renameNoReplace(temp, from)
            throw error
        }
    }

    /// The name a case-only rename passes through. It is the same in both directions and it does NOT start with
    /// `.iyal-tmp-`, so that no cleanup ever deletes a document that is waiting under it: `recover` renames it back.
    static func caseTempPath(_ from: String, _ to: String) -> String {
        let hash = Fingerprint(Array(LinkChecker.fold(from).utf8)).hash
        return parentOf(from) + "/.iyal-case-" + String(hash, radix: 16)
    }

    /// `root` or `root/parent`, never with a doubled slash.
    static func folderPath(_ root: String, _ parent: String) -> String { parent.isEmpty ? root : root + "/" + parent }

    static func parentOf(_ path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }

    static func validPath(_ p: String) -> Bool {
        guard !p.isEmpty, !p.hasPrefix("/"), !p.contains("\0") else { return false }
        return !p.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }
}

private func systemRead(_ fd: Int32, _ buffer: UnsafeMutableRawPointer?, _ count: Int) -> Int { read(fd, buffer, count) }

/// The real file system. A new file is created exclusively (never through a symbolic link) and synced; a rename
/// that must not replace uses the exclusive rename of macOS, and a check plus a rename elsewhere.
public struct PosixRewriteFileSystem: RewriteFileSystem {
    public init() {}

    struct Failure: Error, CustomStringConvertible {
        let what: String, code: Int32
        var description: String { "\(what): \(String(cString: strerror(code)))" }
    }

    public func info(_ path: String) -> RewriteItemInfo {
        var st = stat()
        guard lstat(path, &st) == 0 else { return RewriteItemInfo(kind: .missing) }
        let kind: RewriteItemKind
        switch st.st_mode & S_IFMT {
        case S_IFREG: kind = .file
        case S_IFDIR: kind = .directory
        case S_IFLNK: kind = .symlink
        default: kind = .other
        }
        return RewriteItemInfo(kind: kind, mode: UInt16(st.st_mode & 0o7777), linkCount: Int(st.st_nlink), size: Int64(st.st_size))
    }

    public func read(_ path: String) throws -> [UInt8] {
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { let code = errno; throw Failure(what: "open " + path, code: code) }
        defer { close(fd) }
        var out: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { systemRead(fd, $0.baseAddress, $0.count) }
            if n < 0 { let code = errno; if code == EINTR { continue }; throw Failure(what: "read " + path, code: code) }
            if n == 0 { break }
            out.append(contentsOf: buffer[0..<n])
        }
        return out
    }

    public func writeNew(in directory: String, bytes: [UInt8], mode: UInt16) throws -> String {
        for _ in 0..<8 {
            let path = directory + "/.iyal-tmp-" + UUID().uuidString
            // Only the permission bits: no setuid, setgid or sticky bit is ever copied to a new file.
            let permissions = mode_t(mode & 0o777)
            let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, permissions)
            if fd < 0 { let code = errno; if code == EEXIST { continue }; throw Failure(what: "create " + path, code: code) }
            var failure: Int32 = 0
            var offset = 0
            while offset < bytes.count {
                let n = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + offset, bytes.count - offset) }
                if n < 0 { let code = errno; if code == EINTR { continue }; failure = code; break }
                offset += n
            }
            // The mode is set again: the process mask may have removed bits at creation.
            if failure == 0, fchmod(fd, permissions) != 0 { failure = errno }
            if failure == 0, fsync(fd) != 0 { failure = errno }
            close(fd)
            if failure != 0 { unlink(path); throw Failure(what: "write " + path, code: failure) }
            return path
        }
        throw Failure(what: "create temporary file in " + directory, code: EEXIST)
    }

    public func replace(_ temp: String, over target: String) throws {
        if rename(temp, target) != 0 { let code = errno; throw Failure(what: "rename " + temp, code: code) }
    }

    public func renameNoReplace(_ from: String, _ to: String) throws {
        #if canImport(Darwin)
        if renamex_np(from, to, UInt32(RENAME_EXCL)) != 0 { let code = errno; throw Failure(what: "move " + from, code: code) }
        #else
        if info(to).kind != .missing { throw Failure(what: "move " + from, code: EEXIST) }
        if rename(from, to) != 0 { let code = errno; throw Failure(what: "move " + from, code: code) }
        #endif
    }

    public func remove(_ path: String) throws {
        if unlink(path) != 0 { let code = errno; if code != ENOENT { throw Failure(what: "remove " + path, code: code) } }
    }

    public func makeDirectory(_ path: String) throws {
        if mkdir(path, 0o700) != 0 { let code = errno; if code != EEXIST { throw Failure(what: "create folder " + path, code: code) } }
    }

    public func listDirectory(_ path: String) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    }

    public func listDirectoryChecked(_ path: String) throws -> [String] {
        do { return try FileManager.default.contentsOfDirectory(atPath: path) }
        catch { throw Failure(what: "list folder " + path, code: EACCES) }
    }

    public func sameItem(_ a: String, _ b: String) -> Bool {
        var x = stat(), y = stat()
        guard lstat(a, &x) == 0, lstat(b, &y) == 0 else { return false }
        return x.st_dev == y.st_dev && x.st_ino == y.st_ino
    }

    public func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    public func copyMetadata(from source: String, to target: String) throws {
        #if canImport(Darwin)
        // A file system without extended attributes answers ENOTSUP: there is nothing to keep, so it is not an error.
        if copyfile(source, target, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL | COPYFILE_NOFOLLOW)) != 0 {
            let code = errno
            if code != ENOTSUP { throw Failure(what: "copy attributes of " + source, code: code) }
        }
        #endif
    }
}
