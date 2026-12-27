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
    public init(kind: RewriteItemKind, mode: UInt16 = 0, linkCount: Int = 1) { self.kind = kind; self.mode = mode; self.linkCount = linkCount }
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
    public static func commit(_ result: LinkRewriteResult, moves: [LinkMove], root: String, backupDirectory: String,
                              isBeingEdited: (String) -> Bool, fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws -> LinkRewriteReceipt {
        let index = try LinkRewrite.MoveIndex(moves)
        for p in result.after.keys + moves.flatMap({ [$0.from, $0.to] }) { guard validPath(p) else { throw LinkRewriteWriteError.invalidPath(p) } }
        let paths = result.after.keys.sorted()

        func checks() throws {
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
                guard fs.info(root + "/" + m.from).kind != .missing else { throw LinkRewriteWriteError.sourceMissing(m.from) }
                guard fs.info(root + "/" + m.to).kind == .missing else { throw LinkRewriteWriteError.destinationExists(m.to) }
                let parent = parentOf(m.to)
                guard parent.isEmpty || fs.info(root + "/" + parent).kind == .directory else { throw LinkRewriteWriteError.destinationFolderMissing(parent) }
            }
        }
        try checks()

        // Staging. Nothing in the workspace changes yet; only temporary files appear next to the documents.
        var temps: [String: String] = [:]
        var edits: [LinkRewriteReceipt.Edit] = []
        func cleanTemps() { for t in temps.values { try? fs.remove(t) } }
        do {
            try fs.makeDirectory(backupDirectory)
            for p in paths {
                let abs = root + "/" + p
                let mode = fs.info(abs).mode
                let backup = try fs.writeNew(in: backupDirectory, bytes: result.before[p]!, mode: 0o600)
                temps[p] = try fs.writeNew(in: root + "/" + parentOf(p), bytes: result.after[p]!, mode: mode)
                edits.append(LinkRewriteReceipt.Edit(oldPath: p, currentPath: index.mapped(p) ?? p, backup: backup,
                                                     after: Fingerprint(result.after[p]!), mode: mode))
            }
            try checks()
        } catch let e as LinkRewriteWriteError {
            cleanTemps(); for e in edits { try? fs.remove(e.backup) }; throw e
        } catch {
            cleanTemps(); for e in edits { try? fs.remove(e.backup) }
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
            for e in edits { try? fs.remove(e.backup) }
            return .failedAndRolledBack(step: step, message: "\(cause)")
        }
        for e in edits {
            do { try fs.replace(temps[e.oldPath]!, over: root + "/" + e.oldPath); temps[e.oldPath] = nil; done.append(.edited(e)) }
            catch { throw rollback("edit " + e.oldPath, error) }
        }
        for m in moves {
            do { try fs.renameNoReplace(root + "/" + m.from, root + "/" + m.to); done.append(.moved(m)) }
            catch { throw rollback("move " + m.from, error) }
        }
        return LinkRewriteReceipt(root: root, edits: edits, moves: moves, backupDirectory: backupDirectory)
    }

    /// Puts everything back: moves first (in reverse), then the old bytes of the documents. Stops before the first
    /// change when a document no longer holds the bytes that `commit` wrote or a move target is gone or taken.
    public static func undo(_ receipt: LinkRewriteReceipt, isBeingEdited: (String) -> Bool,
                            fileSystem fs: RewriteFileSystem = PosixRewriteFileSystem()) throws {
        let root = receipt.root
        for e in receipt.edits {
            if isBeingEdited(e.currentPath) { throw LinkRewriteWriteError.editInProgress(e.currentPath) }
            let abs = root + "/" + e.currentPath
            guard fs.info(abs).kind == .file else { throw LinkRewriteWriteError.notAnOrdinaryFile(e.currentPath) }
            guard let bytes = try? fs.read(abs), Fingerprint(bytes) == e.after else { throw LinkRewriteWriteError.documentChanged(e.currentPath) }
        }
        for m in receipt.moves {
            guard fs.info(root + "/" + m.to).kind != .missing else { throw LinkRewriteWriteError.sourceMissing(m.to) }
            guard fs.info(root + "/" + m.from).kind == .missing else { throw LinkRewriteWriteError.destinationExists(m.from) }
        }
        var movedBack: [LinkMove] = []
        func rollForward(_ error: Error) -> LinkRewriteWriteError {
            for m in movedBack.reversed() { try? fs.renameNoReplace(root + "/" + m.from, root + "/" + m.to) }
            return .failedAndRolledBack(step: "undo", message: "\(error)")
        }
        for m in receipt.moves.reversed() {
            do { try fs.renameNoReplace(root + "/" + m.to, root + "/" + m.from); movedBack.append(m) } catch { throw rollForward(error) }
        }
        for e in receipt.edits {
            do { try restore(e, root: root, path: e.oldPath, fs: fs) }
            catch {
                // The moves are back; some documents may still hold the new bytes. The backup folder holds all old bytes.
                throw LinkRewriteWriteError.rollbackFailed(step: "undo " + e.oldPath, message: "\(error)", backup: receipt.backupDirectory)
            }
        }
        for e in receipt.edits { try? fs.remove(e.backup) }
    }

    // MARK: helpers

    private enum Done { case edited(LinkRewriteReceipt.Edit), moved(LinkMove) }

    private static func revert(_ step: Done, root: String, fs: RewriteFileSystem) throws {
        switch step {
        case .moved(let m): try fs.renameNoReplace(root + "/" + m.to, root + "/" + m.from)
        case .edited(let e): try restore(e, root: root, path: e.oldPath, fs: fs)
        }
    }

    /// The old bytes of `edit` written back over the document, through a temporary file in the same folder.
    private static func restore(_ edit: LinkRewriteReceipt.Edit, root: String, path: String, fs: RewriteFileSystem) throws {
        let bytes = try fs.read(edit.backup)
        let temp = try fs.writeNew(in: root + "/" + parentOf(path), bytes: bytes, mode: edit.mode)
        do { try fs.replace(temp, over: root + "/" + path) } catch { try? fs.remove(temp); throw error }
    }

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
        return RewriteItemInfo(kind: kind, mode: UInt16(st.st_mode & 0o7777), linkCount: Int(st.st_nlink))
    }

    public func read(_ path: String) throws -> [UInt8] {
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { throw Failure(what: "open " + path, code: errno) }
        defer { close(fd) }
        var out: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = buffer.withUnsafeMutableBytes { systemRead(fd, $0.baseAddress, $0.count) }
            if n < 0 { if errno == EINTR { continue }; throw Failure(what: "read " + path, code: errno) }
            if n == 0 { break }
            out.append(contentsOf: buffer[0..<n])
        }
        return out
    }

    public func writeNew(in directory: String, bytes: [UInt8], mode: UInt16) throws -> String {
        for _ in 0..<8 {
            let path = directory + "/.iyal-tmp-" + UUID().uuidString
            let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(mode))
            if fd < 0 { if errno == EEXIST { continue }; throw Failure(what: "create " + path, code: errno) }
            var ok = true
            var offset = 0
            while offset < bytes.count {
                let n = bytes.withUnsafeBytes { write(fd, $0.baseAddress! + offset, bytes.count - offset) }
                if n < 0 { if errno == EINTR { continue }; ok = false; break }
                offset += n
            }
            let code = errno
            // The mode is set again: the process mask may have removed bits at creation.
            if ok, fchmod(fd, mode_t(mode)) != 0 { ok = false }
            if ok, fsync(fd) != 0 { ok = false }
            close(fd)
            if !ok { unlink(path); throw Failure(what: "write " + path, code: code) }
            return path
        }
        throw Failure(what: "create temporary file in " + directory, code: EEXIST)
    }

    public func replace(_ temp: String, over target: String) throws {
        if rename(temp, target) != 0 { throw Failure(what: "rename " + temp, code: errno) }
    }

    public func renameNoReplace(_ from: String, _ to: String) throws {
        #if canImport(Darwin)
        if renamex_np(from, to, UInt32(RENAME_EXCL)) != 0 { throw Failure(what: "move " + from, code: errno) }
        #else
        if info(to).kind != .missing { throw Failure(what: "move " + from, code: EEXIST) }
        if rename(from, to) != 0 { throw Failure(what: "move " + from, code: errno) }
        #endif
    }

    public func remove(_ path: String) throws {
        if unlink(path) != 0, errno != ENOENT { throw Failure(what: "remove " + path, code: errno) }
    }

    public func makeDirectory(_ path: String) throws {
        if mkdir(path, 0o700) != 0, errno != EEXIST { throw Failure(what: "create folder " + path, code: errno) }
    }
}
