// NEXT-06 (FR-DOC-007, AC-DOC-004): copies the files of an `AssetImportPlan` into the workspace's assets folder.
//
// This is a file write path, so it is strict:
// - the assets folder is made one level at a time with `lstat` checks: every level must be a real folder (a
//   link in the way is refused), and the result is checked to be inside the workspace before anything is written;
// - each file is created exclusively (`O_CREAT | O_EXCL | O_NOFOLLOW`): an existing file or link is never overwritten or
//   followed, and the name is planned again when another file took it at the last moment;
// - the source is opened without following a link, must be a regular file and must not be bigger than `maxFileBytes`;
// - the bytes go to a temporary name first and are linked to the final name without replacing anything, so a crash never
//   leaves a half written file at the final name; a failed copy removes the temporary file this call created;
// - a pipe or device chosen by mistake is never read (the source is opened without waiting and must be a regular file);
// - the total size of one import and the free space of the disk are checked before each copy.
// - the assets folder is opened once, checked again by the real path of the open handle, and every later file call uses
//   that handle (`openat`, `linkat`, `unlinkat`): a folder swapped for a link after the checks cannot redirect a write.
// Nothing outside the assets folder is written. The user's source files are only read. Foundation and the C library only,
// so the tests run on Linux.
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct AssetImportResult: Equatable, Sendable {
    struct Copied: Equatable, Sendable {
        let sourceIndex: Int
        let destination: URL
        let markdown: String
    }
    struct Failure: Equatable, Sendable {
        let sourceIndex: Int
        let reason: String
    }
    var copied: [Copied] = []
    var failed: [Failure] = []
    var refused: [Int] = []
    /// The name of the assets folder as it really is on disk (for example `Assets` when the setting says `assets`).
    var folderName: String = ""
}

enum AssetImporter {
    static let maxFileBytes: Int64 = 500 * 1024 * 1024
    static let maxBatchBytes: Int64 = 1024 * 1024 * 1024
    /// Free space that must stay on the disk after a copy.
    static let spareBytes: Int64 = 100 * 1024 * 1024
    static let maxRounds = 3

    /// Plans and copies. `sources` are the files the user chose; `documentFolder` and `assetsFolder` are relative to
    /// `workspaceRoot` (see `AssetImportPlanner`). `linker` makes the hard link `(folder handle, temporary name, final
    /// name)`; tests replace it. `afterFolderOpened` runs once the folder is open (tests swap the folder there).
    static func importFiles(_ sources: [URL], workspaceRoot: URL, assetsFolder: String = "assets",
                            documentFolder: String = "",
                            linker: @Sendable (Int32, String, String) -> Int32 = { linkat($0, $1, $0, $2, 0) },
                            afterFolderOpened: (@Sendable () -> Void)? = nil) -> AssetImportResult {
        var result = AssetImportResult()
        let entries = sources.map { AssetImportSource(name: $0.lastPathComponent, isDirectory: isDirectory($0)) }
        guard AssetImportPlanner.isAcceptableFolder(assetsFolder), AssetImportPlanner.isAcceptableFolder(documentFolder) else {
            result.refused = Array(sources.indices)
            return result
        }
        let unsafe = "The assets folder is not safe to write in."
        guard let prepared = prepareAssetsFolder(root: workspaceRoot, assetsFolder: assetsFolder) else {
            result.failed = sources.indices.map { .init(sourceIndex: $0, reason: unsafe) }
            return result
        }
        let folder = prepared.url
        // From here on every file call goes through this one open folder handle, never through the path again: a folder
        // swapped for a link after the checks cannot send a write outside the workspace.
        let dirfd = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirfd >= 0, let opened = realPath(of: dirfd), let root = realPath(workspaceRoot.path), isInside(opened, root: root) else {
            if dirfd >= 0 { close(dirfd) }
            result.failed = sources.indices.map { .init(sourceIndex: $0, reason: unsafe) }
            return result
        }
        defer { close(dirfd) }
        afterFolderOpened?()
        // The link in the Markdown uses the folder name as it is on disk (a case-insensitive disk may call it `Assets`).
        let assetsFolder = prepared.relative
        result.folderName = assetsFolder
        removeOldTemporaryFiles(dirfd: dirfd)
        var batchBytes: Int64 = 0
        // Names that were given up because another file took them in the meantime are planned again (a few rounds).
        var pending = Array(sources.indices)
        for _ in 0..<maxRounds where !pending.isEmpty {
            let existing = Set(names(in: dirfd))
            let plan = AssetImportPlanner.plan(sources: pending.map { entries[$0] }, assetsFolder: assetsFolder,
                                              documentFolder: documentFolder, existingNames: existing)
            for refusal in plan.refused { result.refused.append(pending[refusal.sourceIndex]) }
            var again: [Int] = []
            for item in plan.items {
                let index = pending[item.sourceIndex]
                let destination = folder.appendingPathComponent(item.fileName)
                switch copyOne(from: sources[index], name: item.fileName, dirfd: dirfd, batchBytes: &batchBytes, linker: linker) {
                case .done:
                    result.copied.append(.init(sourceIndex: index, destination: destination, markdown: item.markdown))
                case .nameTaken:
                    again.append(index)
                case .failed(let why):
                    result.failed.append(.init(sourceIndex: index, reason: why))
                }
            }
            pending = again
        }
        for index in pending { result.failed.append(.init(sourceIndex: index, reason: "The file name was taken too many times.")) }
        result.copied.sort { $0.sourceIndex < $1.sourceIndex }
        return result
    }

    private static func isInside(_ path: String, root: String) -> Bool {
        path == root || path.hasPrefix(root == "/" ? "/" : root + "/")
    }

    /// The real path of an open folder handle (so a swap after the first check is seen).
    private static func realPath(of fd: Int32) -> String? {
        #if canImport(Darwin)
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) != -1 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        #else
        var buffer = [CChar](repeating: 0, count: 4096)
        let n = readlink("/proc/self/fd/\(fd)", &buffer, buffer.count - 1)
        guard n > 0 else { return nil }
        return String(decoding: buffer.prefix(n).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        #endif
    }

    /// The names in an open folder (not `.` and `..`).
    private static func names(in dirfd: Int32) -> [String] {
        let copy = dup(dirfd)
        guard copy >= 0, let dir = fdopendir(copy) else { if copy >= 0 { close(copy) }; return [] }
        defer { closedir(dir) }                     // also closes `copy`
        rewinddir(dir)
        var result: [String] = []
        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
            }
            if name != "." && name != ".." { result.append(name) }
        }
        return result
    }

    // MARK: Folder

    private static func isDirectory(_ url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }

    /// The assets folder, made level by level. Returns nil when a level is a link or a file, or the result is not
    /// inside the workspace.
    static func prepareAssetsFolder(root: URL, assetsFolder: String) -> (url: URL, relative: String)? {
        guard let realRoot = realPath(root.path) else { return nil }
        var current = realRoot
        for part in assetsFolder.split(separator: "/", omittingEmptySubsequences: true) where part != "." {
            let next = current + "/" + part
            var st = stat()
            if lstat(next, &st) == 0 {
                guard (st.st_mode & S_IFMT) == S_IFDIR else { return nil }  // a link or a file in the way
            } else if errno == ENOENT {
                guard mkdir(next, 0o755) == 0 || errno == EEXIST else { return nil }
                guard lstat(next, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return nil }
            } else { return nil }
            current = next
        }
        guard let real = realPath(current), real == realRoot || real.hasPrefix(realRoot == "/" ? "/" : realRoot + "/") else { return nil }
        // The folder path as it is on disk, relative to the workspace.
        let relative = real == realRoot ? "" : String(real.dropFirst(realRoot == "/" ? 1 : realRoot.count + 1))
        return (URL(fileURLWithPath: real, isDirectory: true), relative)
    }

    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }


    // MARK: Copy

    private enum CopyOutcome {
        case done
        case nameTaken
        case failed(String)
    }

    private static func copyOne(from source: URL, name: String, dirfd: Int32, batchBytes: inout Int64,
                                linker: @Sendable (Int32, String, String) -> Int32) -> CopyOutcome {
        // O_NONBLOCK: a named pipe or a device does not make the open wait; the check below then refuses it.
        let input = open(source.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard input >= 0 else { return .failed(errno == ELOOP ? "The file is a link." : "The file could not be opened.") }
        defer { close(input) }
        var st = stat()
        guard fstat(input, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return .failed("This is not a normal file.") }
        let size = Int64(st.st_size)
        guard size <= maxFileBytes else { return .failed("The file is too big to import (limit 500 MB).") }
        guard batchBytes + size <= maxBatchBytes else { return .failed("The files together are too big (limit 1 GB).") }
        guard hasRoom(for: size, dirfd: dirfd) else { return .failed("There is not enough free space on the disk.") }
        // Cheap early answer when the name is already taken (the link below is the real, race free check).
        var existing = stat()
        if fstatat(dirfd, name, &existing, AT_SYMLINK_NOFOLLOW) == 0 { return .nameTaken }
        let tempName = ".iyal-import-\(UUID().uuidString).tmp"
        let output = openat(dirfd, tempName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard output >= 0 else { return .failed(describe(errno, "The copy could not be started.")) }
        var failure: String?
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var copied: Int64 = 0
        readLoop: while true {
            let n = buffer.withUnsafeMutableBytes { read(input, $0.baseAddress, $0.count) }
            if n < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                failure = describe(errno, "The file could not be read."); break
            }
            if n == 0 { break }
            copied += Int64(n)
            if copied > maxFileBytes { failure = "The file is too big to import (limit 500 MB)."; break }
            var offset = 0
            while offset < n {
                let w = buffer.withUnsafeBytes { write(output, $0.baseAddress! + offset, n - offset) }
                if w < 0 {
                    if errno == EINTR { continue }
                    failure = describe(errno, "The copy could not be written."); break readLoop
                }
                offset += w
            }
        }
        if failure == nil, fsync(output) != 0 { failure = describe(errno, "The copy could not be saved.") }
        if close(output) != 0, failure == nil { failure = describe(errno, "The copy could not be saved.") }
        if let failure {
            unlinkat(dirfd, tempName, 0)  // only the temporary file this call just created
            return .failed(failure)
        }
        // A hard link never replaces: it fails when the final name exists, so another file is never overwritten.
        let linked = linker(dirfd, tempName, name)
        let linkError = errno
        if linked != 0 {
            if linkError == EEXIST { unlinkat(dirfd, tempName, 0); return .nameTaken }
            // Some disks (FAT, exFAT, some network disks) have no hard links. Then the final name is created exclusively
            // and filled from the temporary copy; if that fails, only the file created here is removed.
            // While both files exist the disk holds the bytes twice, so the free space is checked again for the second copy.
            guard hasRoom(for: size, dirfd: dirfd) else { unlinkat(dirfd, tempName, 0); return .failed("There is not enough free space on the disk.") }
            let outcome = copyExclusively(from: tempName, to: name, dirfd: dirfd)
            unlinkat(dirfd, tempName, 0)
            if case .done = outcome {} else { return outcome }
        } else {
            // The final name must be the very file just written (same device and inode); if another file stands there
            // now, nothing of ours is reported as saved and nothing of the other file is touched.
            var a = stat(), b = stat()
            let same = fstatat(dirfd, tempName, &a, AT_SYMLINK_NOFOLLOW) == 0 && fstatat(dirfd, name, &b, AT_SYMLINK_NOFOLLOW) == 0
                && a.st_dev == b.st_dev && a.st_ino == b.st_ino
            unlinkat(dirfd, tempName, 0)
            guard same else { return .failed("The copy could not be checked after it was saved.") }
        }
        batchBytes += size
        return .done
    }

    /// Fallback for disks without hard links: `O_EXCL` create of the final name, then the bytes of the temporary copy.
    /// Known limit: here the bytes are written at the final name itself, so a crash or power loss in the middle leaves a
    /// partial file at the final name (the temporary file and the link step cannot protect against that on such disks).
    /// A failure that the program sees removes the partial file; the user's own files are never touched.
    private static func copyExclusively(from tempName: String, to name: String, dirfd: Int32) -> CopyOutcome {
        let input = openat(dirfd, tempName, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard input >= 0 else { return .failed(describe(errno, "The copy could not be put in place.")) }
        defer { close(input) }
        let output = openat(dirfd, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        if output < 0 { return errno == EEXIST ? .nameTaken : .failed(describe(errno, "The copy could not be put in place.")) }
        var failure: String?
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        readLoop: while true {
            let n = buffer.withUnsafeMutableBytes { read(input, $0.baseAddress, $0.count) }
            if n < 0 { if errno == EINTR { continue }; failure = describe(errno, "The copy could not be read."); break }
            if n == 0 { break }
            var offset = 0
            while offset < n {
                let w = buffer.withUnsafeBytes { write(output, $0.baseAddress! + offset, n - offset) }
                if w < 0 { if errno == EINTR { continue }; failure = describe(errno, "The copy could not be written."); break readLoop }
                offset += w
            }
        }
        if failure == nil, fsync(output) != 0 { failure = describe(errno, "The copy could not be saved.") }
        if close(output) != 0, failure == nil { failure = describe(errno, "The copy could not be saved.") }
        if let failure {
            unlinkat(dirfd, name, 0)  // only the file this call just created
            return .failed(failure)
        }
        return .done
    }

    // MARK: Old temporary files

    /// A temporary file name this importer makes: `.iyal-import-` + a UUID + `.tmp`.
    static func isTemporaryName(_ name: String) -> Bool {
        let prefix = ".iyal-import-", suffix = ".tmp"
        guard name.hasPrefix(prefix), name.hasSuffix(suffix), name.utf8.count == prefix.utf8.count + 36 + suffix.utf8.count else { return false }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(suffix.count))) != nil
    }

    /// Removes temporary files an earlier crashed import left behind: exact name pattern, regular files (not links),
    /// older than a day.
    static func removeOldTemporaryFiles(in folder: URL, olderThan age: TimeInterval = 24 * 3600, now: Date = Date()) {
        let dirfd = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dirfd >= 0 else { return }
        defer { close(dirfd) }
        removeOldTemporaryFiles(dirfd: dirfd, olderThan: age, now: now)
    }

    static func removeOldTemporaryFiles(dirfd: Int32, olderThan age: TimeInterval = 24 * 3600, now: Date = Date()) {
        for name in names(in: dirfd) where isTemporaryName(name) {
            var st = stat()
            guard fstatat(dirfd, name, &st, AT_SYMLINK_NOFOLLOW) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
            #if canImport(Darwin)
            let modified = Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9
            #else
            let modified = Double(st.st_mtim.tv_sec) + Double(st.st_mtim.tv_nsec) / 1e9
            #endif
            if now.timeIntervalSince1970 - modified > age { unlinkat(dirfd, name, 0) }
        }
    }

    private static func hasRoom(for size: Int64, dirfd: Int32) -> Bool {
        var info = statvfs()
        guard fstatvfs(dirfd, &info) == 0 else { return true }  // unknown: let the copy itself report a full disk
        let free = Int64(info.f_bavail) * Int64(info.f_frsize)
        return free >= size + spareBytes
    }


    /// A short reason a person can act on.
    private static func describe(_ code: Int32, _ fallback: String) -> String {
        switch code {
        case ENOSPC, EDQUOT: return "The disk is full."
        case EACCES, EPERM, EROFS: return "IYAL has no permission to write in the assets folder."
        case ENAMETOOLONG: return "The file name is too long."
        default: return fallback
        }
    }
}
