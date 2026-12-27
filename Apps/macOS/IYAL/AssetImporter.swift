// NEXT-06 (FR-DOC-007, AC-DOC-004): copies the files of an `AssetImportPlan` into the workspace's assets folder.
//
// This is a file write path, so it is strict:
// - the assets folder is made one level at a time with `mkdirat`-style checks: every level must be a real folder (a
//   link in the way is refused), and the result is checked to be inside the workspace before anything is written;
// - each file is created exclusively (`O_CREAT | O_EXCL | O_NOFOLLOW`): an existing file or link is never overwritten or
//   followed, and the name is planned again when another file took it at the last moment;
// - the source is opened without following a link, must be a regular file and must not be bigger than `maxFileBytes`;
// - a failed copy removes only the partial file this call created.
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
}

enum AssetImporter {
    static let maxFileBytes: Int64 = 500 * 1024 * 1024
    static let maxRounds = 3

    /// Plans and copies. `sources` are the files the user chose; `documentFolder` and `assetsFolder` are relative to
    /// `workspaceRoot` (see `AssetImportPlanner`).
    static func importFiles(_ sources: [URL], workspaceRoot: URL, assetsFolder: String = "assets",
                            documentFolder: String = "") -> AssetImportResult {
        var result = AssetImportResult()
        let entries = sources.map { AssetImportSource(name: $0.lastPathComponent, isDirectory: isDirectory($0)) }
        guard AssetImportPlanner.isAcceptableFolder(assetsFolder), AssetImportPlanner.isAcceptableFolder(documentFolder) else {
            result.refused = Array(sources.indices)
            return result
        }
        guard let folder = prepareAssetsFolder(root: workspaceRoot, assetsFolder: assetsFolder) else {
            result.failed = sources.indices.map { .init(sourceIndex: $0, reason: "The assets folder is not safe to write in.") }
            return result
        }
        // Names that were given up because another file took them in the meantime are planned again (a few rounds).
        var pending = Array(sources.indices)
        for _ in 0..<maxRounds where !pending.isEmpty {
            let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            let plan = AssetImportPlanner.plan(sources: pending.map { entries[$0] }, assetsFolder: assetsFolder,
                                              documentFolder: documentFolder, existingNames: existing)
            for refusal in plan.refused { result.refused.append(pending[refusal.sourceIndex]) }
            var again: [Int] = []
            for item in plan.items {
                let index = pending[item.sourceIndex]
                let destination = folder.appendingPathComponent(item.fileName)
                switch copyOne(from: sources[index], to: destination) {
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

    // MARK: Folder

    private static func isDirectory(_ url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }

    /// The assets folder, made level by level. Returns nil when a level is a link or a file, or the result is not
    /// inside the workspace.
    static func prepareAssetsFolder(root: URL, assetsFolder: String) -> URL? {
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
        return URL(fileURLWithPath: real, isDirectory: true)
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

    private static func copyOne(from source: URL, to destination: URL) -> CopyOutcome {
        let input = open(source.path, O_RDONLY | O_NOFOLLOW)
        guard input >= 0 else { return .failed(errno == ELOOP ? "The file is a link." : "The file could not be opened.") }
        defer { close(input) }
        var st = stat()
        guard fstat(input, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return .failed("This is not a normal file.") }
        guard Int64(st.st_size) <= maxFileBytes else { return .failed("The file is too big to import.") }
        let output = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        if output < 0 { return errno == EEXIST ? .nameTaken : .failed("The copy could not be started.") }
        var ok = true
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var copied: Int64 = 0
        readLoop: while true {
            let n = buffer.withUnsafeMutableBytes { read(input, $0.baseAddress, $0.count) }
            if n < 0 { if errno == EINTR { continue }; ok = false; break }
            if n == 0 { break }
            copied += Int64(n)
            if copied > maxFileBytes { ok = false; break }
            var offset = 0
            while offset < n {
                let w = buffer.withUnsafeBytes { write(output, $0.baseAddress! + offset, n - offset) }
                if w < 0 { if errno == EINTR { continue }; ok = false; break readLoop }
                offset += w
            }
        }
        if ok, fsync(output) != 0 { ok = false }
        if close(output) != 0 { ok = false }
        if !ok {
            unlink(destination.path)  // only the file this call just created
            return .failed("The copy failed.")
        }
        return .done
    }
}
