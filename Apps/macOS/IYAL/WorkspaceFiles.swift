// Non-UI workspace file logic. Folder tree: FR-WS-002, AC-WORK-002; UXC-SHELL-01-S01, S08, S10 (SHIP-04).
// Requirements/acceptance: AC-WORK-002 (open existing workspace without rewriting contents),
// AC-WORK-003 (partial: native folder selection, no bookmark persistence; panel lives in the UI layer),
// AC-WORK-004 (partial, not yet evidenced: open/edit/save, no offline check), AC-DOC-006 (partial: save and reopen).
// Safe save (SHIP-06): FR-EXP-001, AC-DOC-006, AC-WORK-013 (part); ADR-006 save path. Invariant: nothing is ever created in the workspace except the saved file itself.
import Foundation

struct WorkspaceFile: Hashable, Sendable, Identifiable {
    /// Path relative to the workspace root, for display and sorting.
    let relativePath: String
    let url: URL
    var id: URL { url }

    /// The workspace root this file was listed under: `url` without the `relativePath` components.
    var root: URL {
        var u = url
        for _ in relativePath.split(separator: "/") { u.deleteLastPathComponent() }
        return u
    }
}

/// One row of the sidebar tree (UXC-SHELL-01 section 5). Read-only snapshot; never written back to disk.
struct WorkspaceNode: Hashable, Sendable, Identifiable {
    enum Kind: Hashable, Sendable {
        case folder
        case file
        /// Non-selectable child of an unreadable folder (UXC-SHELL-01-S08).
        case accessNeeded
    }

    let kind: Kind
    /// Name as the file system gives it (UXC-SHELL-01-S10).
    let name: String
    /// Path relative to the workspace root; unique per row.
    let relativePath: String
    let url: URL
    /// Folder that the app could not list (UXC-SHELL-01-S08).
    var isUnreadable = false
    /// Folders: children (possibly empty). Files: nil, so the outline shows no disclosure triangle.
    var children: [WorkspaceNode]?

    var id: String { kind == .accessNeeded ? relativePath + "/\u{0}access-needed" : relativePath }
    var isMarkdown: Bool { kind == .file && WorkspaceFiles.markdownExtensions.contains(url.pathExtension.lowercased()) }
    var file: WorkspaceFile? { kind == .file ? WorkspaceFile(relativePath: relativePath, url: url) : nil }
}

/// Result of listing a workspace root.
struct WorkspaceTree: Sendable, Equatable {
    var nodes: [WorkspaceNode]
    /// The root itself could not be listed (UXC-SHELL-01-P15).
    var rootUnreadable: Bool

    /// All file rows, depth first in display order.
    var allFiles: [WorkspaceNode] {
        var out: [WorkspaceNode] = []
        func walk(_ list: [WorkspaceNode]) {
            for n in list {
                if n.kind == .file { out.append(n) }
                if let c = n.children { walk(c) }
            }
        }
        walk(nodes)
        return out
    }
}

enum WorkspaceFiles {
    static let markdownExtensions: Set<String> = ["md", "markdown"]

    /// Full folder tree below `root` (UXC-SHELL-01 5.1): folders first, then files; each group in Finder-like
    /// natural order ("2.md" before "10.md", case-insensitive, locale-aware). Names starting with "." (and so `.git`)
    /// are not shown. A folder that cannot be listed is kept and marked unreadable; its siblings still load.
    /// Symbolic links are listed but never followed into, so a link cycle cannot recurse (full S09 is a follow-up).
    /// If the rule for hidden names changes, change `WorkspaceWatcher.isInsideHiddenFolder` with it (SHIP-08).
    /// Blocking file-system work: call it off the main thread.
    static func listTree(in root: URL) -> WorkspaceTree {
        let base = root.resolvingSymlinksInPath()
        do {
            return WorkspaceTree(nodes: try children(of: base, relative: ""), rootUnreadable: false)
        } catch {
            return WorkspaceTree(nodes: [], rootUnreadable: true)
        }
    }

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

    private static func children(of dir: URL, relative: String) throws -> [WorkspaceNode] {
        let urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [])
        var folders: [WorkspaceNode] = []
        var files: [WorkspaceNode] = []
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            let rel = relative.isEmpty ? name : relative + "/" + name
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isLink = values?.isSymbolicLink == true
            if values?.isDirectory == true && !isLink {
                var node = WorkspaceNode(kind: .folder, name: name, relativePath: rel, url: url, children: [])
                do {
                    node.children = try children(of: url, relative: rel)
                } catch {
                    node.isUnreadable = true
                    node.children = [WorkspaceNode(kind: .accessNeeded, name: "Access Needed", relativePath: rel, url: url)]
                }
                folders.append(node)
            } else {
                files.append(WorkspaceNode(kind: .file, name: name, relativePath: rel, url: url))
            }
        }
        let order: (WorkspaceNode, WorkspaceNode) -> Bool = {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return folders.sorted(by: order) + files.sorted(by: order)
    }

    /// Markdown files below `root`, recursive, hidden files and folders skipped, sorted by relative path.
    static func listMarkdownFiles(in root: URL) -> [WorkspaceFile] {
        listTree(in: root).allFiles
            .filter(\.isMarkdown)
            .compactMap(\.file)
            .sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    /// Reads a workspace file as exact UTF-8 text (SHIP-06). See `read(_:inside:)`.
    static func read(_ file: WorkspaceFile) throws -> String {
        try read(file.url, inside: file.root)
    }

    /// Saves a workspace file safely (SHIP-06, ADR-006 save path, PR #6 item 2). See `SafeSave`.
    static func save(_ text: String, to file: WorkspaceFile) throws {
        try save(text, to: file.url, inside: file.root)
    }

    /// Saves only if the file on disk still holds `expected`, the bytes the app last read, wrote or chose to keep
    /// over (SHIP-10-F3, F4; AC-WORK-006). The check runs inside `SafeSave`, next to the swap. See
    /// `SafeSave.write(_:to:inside:expecting:)`.
    static func save(_ text: String, to file: WorkspaceFile, expecting expected: Data) throws {
        try SafeSave().write(Data(text.utf8), to: file.url, inside: file.root, expecting: expected)
    }

    /// Reads exact UTF-8 text. The bytes are kept as they are: a byte order mark stays as U+FEFF at the start and
    /// CRLF, CR and LF line endings stay as they are, so saving without an edit writes the same bytes back. A file
    /// that is not valid UTF-8 is refused, never decoded with replacement characters. A symbolic link is read only
    /// when its final target is inside `root` (`WorkspacePath`).
    static func read(_ url: URL, inside root: URL) throws -> String {
        let target = try WorkspacePath.resolve(url, inside: root)
        let data: Data
        do {
            data = try Data(contentsOf: target)
        } catch {
            throw WorkspaceFileError.readFailed(reason: WorkspaceFileError.reason(for: error))
        }
        guard let text = String(validating: data, as: UTF8.self) else { throw WorkspaceFileError.notUTF8 }
        return text
    }

    static func save(_ text: String, to url: URL, inside root: URL) throws {
        try SafeSave().write(Data(text.utf8), to: url, inside: root)
    }
}

/// Keeps reads and saves inside the open folder (SHIP-06, Yazhini PR 22 Y1). A symbolic link is followed only when
/// its final target, after every link in the chain and every `..`, is inside the workspace root. A link that points
/// outside, or to nothing, is refused. Outside links stay refused until the owner chooses otherwise.
enum WorkspacePath {
    /// The real path of `url`, checked to be inside `root`. A file that does not exist (removed outside the app)
    /// resolves to its real parent folder plus its name; a link whose target does not exist is refused.
    static func resolve(_ url: URL, inside root: URL) throws -> URL {
        guard let rootPath = realPath(root.path) else {
            throw WorkspaceFileError.readFailed(reason: "The open folder no longer exists.")
        }
        let resolved: String
        if let real = realPath(url.path) {
            resolved = real
        } else if isSymbolicLink(url.path) {
            throw WorkspaceFileError.danglingLink
        } else if let parent = realPath(url.deletingLastPathComponent().path) {
            resolved = (parent as NSString).appendingPathComponent(url.lastPathComponent)
        } else {
            throw WorkspaceFileError.readFailed(reason: "The file or its folder no longer exists.")
        }
        guard resolved.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") else {
            throw WorkspaceFileError.linkOutsideWorkspace
        }
        return URL(fileURLWithPath: resolved)
    }

    static func realPath(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    static func isSymbolicLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }
}

/// Read and save errors, with messages the app shows to the user (SHIP-06). The app shows them as
/// "Could not open <file>: <message>" or "Could not save <file>: <message>".
enum WorkspaceFileError: LocalizedError, Equatable {
    /// The file is not valid UTF-8 text.
    case notUTF8
    /// The save target is a folder or another kind of item that is not an ordinary file.
    case notAFile
    /// A symbolic link whose target is outside the open folder (Yazhini PR 22 Y1).
    case linkOutsideWorkspace
    /// A symbolic link whose target does not exist.
    case danglingLink
    case readFailed(reason: String)
    /// The file on disk is unchanged when this error is thrown.
    case saveFailed(reason: String)
    /// Another app changed the file since IYAL last read or wrote it (AC-WORK-006). Nothing was written.
    /// `diskData` is what the disk holds now.
    case changedOnDisk(diskData: Data)

    var errorDescription: String? {
        switch self {
        case .notUTF8:
            return "The file is not UTF-8 text, so IYAL did not open it. The file was not changed."
        case .notAFile:
            return "The item is not an ordinary file. Nothing was written."
        case .linkOutsideWorkspace:
            return "This file is a link to a place outside the open folder, so IYAL does not open or save it. Nothing was changed."
        case .danglingLink:
            return "This file is a link to a file that does not exist. Nothing was changed."
        case .readFailed(let reason):
            return reason
        case .saveFailed(let reason):
            return "\(reason) The file on disk was not changed."
        case .changedOnDisk:
            return "The file changed on disk since IYAL last read it, so IYAL did not save over it. The file on disk was not changed."
        }
    }

    /// A short reason in plain words for common file-system errors; otherwise the system's own description.
    static func reason(for error: Error) -> String {
        let ns = error as NSError
        let posix: Int32? = {
            if ns.domain == NSPOSIXErrorDomain { return Int32(ns.code) }
            if let under = ns.userInfo[NSUnderlyingErrorKey] as? NSError, under.domain == NSPOSIXErrorDomain {
                return Int32(under.code)
            }
            return nil
        }()
        switch posix {
        case ENOSPC?: return "The disk is full."
        case EACCES?, EPERM?: return "IYAL does not have permission to change this file or its folder."
        case EROFS?: return "The disk is read-only."
        case ENOENT?: return "The file or its folder no longer exists."
        default: break
        }
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileWriteOutOfSpaceError: return "The disk is full."
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError:
                return "IYAL does not have permission to change this file or its folder."
            case NSFileWriteVolumeReadOnlyError: return "The disk is read-only."
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: return "The file or its folder no longer exists."
            default: break
            }
        }
        return ns.localizedDescription
    }
}

/// Safe save (SHIP-06; ADR-006 save path; AC-WORK-013, AC-DOC-006; PR #6 items 2 and 11).
///
/// 1. A symbolic link is followed only when its target is inside the workspace root (`WorkspacePath`); the link
///    stays a link and its target file gets the new bytes. Links outside the root and dangling links are refused.
/// 2. The new bytes are written and flushed to disk (`F_FULLFSYNC`) in the system's item-replacement folder for
///    the target's volume. That folder is app-owned and outside the workspace; nothing is written next to the file.
/// 3. Extended attributes (Finder tags included) and the ACL are copied from the old file, and its permission bits
///    are set on the new one. The modification date is not copied: it shows the save.
/// 4. `FileManager.replaceItemAt` swaps the new file into place under `NSFileCoordinator`, which also keeps the
///    creation date. If any step fails, the old file is left as it was and the staged copy is removed.
///
/// 5. The real path is checked again inside the coordinated block; if a link was changed in between, nothing is
///    written. After the swap the folder is flushed too (best effort).
/// 6. With `expecting`, the file's bytes are read inside the coordinated block before staging, and once more
///    after the new bytes are staged, just before the swap (SHIP-10-F4). If they differ, `changedOnDisk` is
///    thrown; if they cannot be read, or the file vanished during the save, nothing is written (SHIP-10-F3).
///    A file that was already missing when the save started is put back, as before.
///
/// Known limits (follow-ups): a hard link to the file is split by the swap; an app that writes without file
/// coordination can still change the bytes in the very short time between the final read and the swap; when the
/// workspace is itself a volume root on an external disk, the system may put its replacement folder
/// (`.TemporaryItems`) at that root (SPK-WS-01).
struct SafeSave {
    /// Test seam (PR #6 item 11): runs after the new bytes are staged and their metadata set, just before the swap.
    /// Throwing from it stops the save, as a failure at that point would.
    var beforeSwap: ((_ staged: URL) throws -> Void)?
    /// Test seam (SHIP-10-F4): runs inside the coordinated block, after staging, just before the final disk check of
    /// `expecting`. A test changes the file here to show that a late outside change is still caught.
    var beforeDiskCheck: ((_ target: URL) throws -> Void)?

    init(beforeSwap: ((_ staged: URL) throws -> Void)? = nil,
         beforeDiskCheck: ((_ target: URL) throws -> Void)? = nil) {
        self.beforeSwap = beforeSwap
        self.beforeDiskCheck = beforeDiskCheck
    }

    /// Writes `data` safely. With `expected`, the save goes ahead only while the file still holds those bytes (or
    /// was already missing when the save started); see step 6 above.
    func write(_ data: Data, to url: URL, inside root: URL, expecting expected: Data? = nil) throws {
        let target: URL
        do {
            target = try WorkspacePath.resolve(url, inside: root)
        } catch WorkspaceFileError.readFailed(let reason) {
            throw WorkspaceFileError.saveFailed(reason: reason)
        }
        let values = try? target.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
        let exists = values != nil
        if exists && values?.isRegularFile != true { throw WorkspaceFileError.notAFile }
        if exists && !FileManager.default.isWritableFile(atPath: target.path) {
            throw WorkspaceFileError.saveFailed(reason: "The file is read-only.")
        }

        var coordinationError: NSError?
        var failure: Error?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: target, options: exists ? .forReplacing : [], error: &coordinationError
        ) { coordinated in
            do {
                // Yazhini PR 22 Y2: the path must still lead to the same real file inside the root.
                guard try WorkspacePath.resolve(url, inside: root).path == target.path else {
                    throw WorkspaceFileError.saveFailed(reason: "The file was moved or changed into a link while saving.")
                }
                try replace(coordinated, with: data, exists: exists, expected: expected)
            } catch {
                failure = error
            }
        }
        if let error = failure ?? coordinationError {
            if let known = error as? WorkspaceFileError { throw known }
            throw WorkspaceFileError.saveFailed(reason: WorkspaceFileError.reason(for: error))
        }
    }

    private func replace(_ target: URL, with data: Data, exists: Bool, expected: Data?) throws {
        let fm = FileManager.default
        if exists, let expected {
            // First check: fail early, before any staging or metadata copy (an unreadable file would otherwise
            // fail later with a less clear reason).
            try checkDisk(target, holds: expected)
        }
        let folder = target.deletingLastPathComponent()
        let staging = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: exists ? target : folder, create: true)
        defer { try? fm.removeItem(at: staging) }
        // The staging folder must never be inside the file's own folder (ADR-004, ADR-006).
        let folderPath = folder.resolvingSymlinksInPath().path + "/"
        if staging.resolvingSymlinksInPath().path.hasPrefix(folderPath) {
            throw WorkspaceFileError.saveFailed(reason: "The system offered a temporary folder inside the workspace.")
        }
        let staged = staging.appendingPathComponent(target.lastPathComponent)
        try writeFlushed(data, to: staged)

        if exists {
            try copyMetadata(from: target, to: staged)
        }
        if exists, let expected {
            // Final check, right before the swap (F4).
            try beforeDiskCheck?(target)
            try checkDisk(target, holds: expected)
        }
        try beforeSwap?(staged)
        if exists {
            _ = try fm.replaceItemAt(target, withItemAt: staged, backupItemName: nil, options: [])
        } else {
            // The file was removed outside the app: put it back. moveItem never overwrites an item that appeared since.
            try fm.moveItem(at: staged, to: target)
        }
        flushFolder(folder)
    }

    /// SHIP-10-F3, F4: the file must still hold `expected`. A file that cannot be read is never saved over, because
    /// IYAL cannot tell whether another app changed it.
    private func checkDisk(_ target: URL, holds expected: Data) throws {
        let current: Data
        do {
            current = try Data(contentsOf: target)
        } catch {
            if !FileManager.default.fileExists(atPath: target.path) {
                throw WorkspaceFileError.saveFailed(reason: "The file was moved or deleted while saving.")
            }
            throw WorkspaceFileError.saveFailed(
                reason: "IYAL could not read the file on disk to check it for changes made by other apps."
            )
        }
        if current != expected { throw WorkspaceFileError.changedOnDisk(diskData: current) }
    }

    /// Writes the bytes to a new file and flushes them to the disk before the swap (crash safety, AC-WORK-013).
    private func writeFlushed(_ data: Data, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw WorkspaceFileError.saveFailed(reason: "IYAL could not create its temporary copy.")
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.write(contentsOf: data)
        if fcntl(handle.fileDescriptor, F_FULLFSYNC) != 0 {
            try handle.synchronize()
        }
    }

    /// Makes the new directory entry durable (Vignesh PR 22 finding 6). Best effort: the swap already happened.
    private func flushFolder(_ folder: URL) {
        let fd = open(folder.path, O_RDONLY)
        guard fd >= 0 else { return }
        defer { close(fd) }
        if fcntl(fd, F_FULLFSYNC) != 0 { _ = fsync(fd) }
    }

    /// Copies extended attributes and the ACL, then the permission bits, from the old file to the staged one.
    /// A volume that has no extended attributes or ACLs (some exFAT or network disks) has none to keep, so
    /// `ENOTSUP` there is not an error (Vignesh PR 22 finding 1).
    private func copyMetadata(from source: URL, to staged: URL) throws {
        for part in [COPYFILE_XATTR, COPYFILE_ACL] {
            if copyfile(source.path, staged.path, nil, copyfile_flags_t(part)) != 0 && errno != ENOTSUP {
                throw WorkspaceFileError.saveFailed(reason: "IYAL could not copy the file's tags and attributes (error \(errno)).")
            }
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
        if let mode = attributes[.posixPermissions] {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: staged.path)
        }
    }
}
