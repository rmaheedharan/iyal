// New Folder, Move, Move to Trash and Restore for items in the workspace (SHIP-12). FR-WS-003, AC-WORK-007, AC-WORK-008,
// AC-WORK-009; UXC-FILEOPS-01 N01, N02, V05, D01, D06, D07, Y01..Y03, E01..E07; SYMLINK-001. Core only: the sheets, the
// menus and undo are in `WorkspaceModel+FileOperations.swift`. Blocking file-system work: call it off the main thread.
//
// Every change is made relative to a folder descriptor that `OpenWorkspaceFolder` has proved to be inside the workspace,
// and never replaces an item (the system call is `RENAME_EXCL`). Nothing is written in the workspace except the
// one change asked for: no marker, no hidden file, no temporary copy.
import Foundation

/// A path in one fixed form, for comparing places. It removes "." and ".." and a leading "/private", and never touches the
/// disk. `URL.standardizedFileURL` is not used for this: it strips "/private" only for paths that exist, so a name that was
/// just renamed or moved no longer matched the folder it is in.
enum PathKey {
    static func of(_ url: URL) -> String { of(url.path) }

    static func of(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(part)
        }
        if parts.first == "private" { parts.removeFirst() }
        return "/" + parts.joined(separator: "/")
    }

    /// Whether `path` is `folder` or below it.
    static func isInside(_ path: String, _ folder: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }
}

/// What a move does when the target folder already has an item with the same name (UXC-FILEOPS-01-V04, FILEOPS-CLASH-001).
enum ClashChoice: Sendable {
    /// Refuse with `nameTaken`.
    case refuse
    /// Use "name 2", "name 3" and so on (before the extension for a file).
    case keepBoth
}

extension FileNames {
    /// N02 for folders: "untitled folder", then "untitled folder 2", "untitled folder 3".
    static func untitledFolderName(_ number: Int) -> String {
        number <= 1 ? "untitled folder" : "untitled folder \(number)"
    }

    /// V04: the name "Keep Both" gives: "a 2.md", "a 3.md" (a folder: "docs 2"). The first number that is free,
    /// comparing ignoring case and Unicode form, is used.
    static func keepBothName(for name: String, isFolder: Bool, taken: Set<String>) -> String {
        let ns = name as NSString
        let ext = isFolder ? "" : ns.pathExtension
        // A name such as ".gitignore" has no stem to number; treat the whole thing as the stem.
        let stem = ext.isEmpty || ns.deletingPathExtension.isEmpty ? name : ns.deletingPathExtension
        let suffix = ext.isEmpty || ns.deletingPathExtension.isEmpty ? "" : "." + ext
        var number = 2
        while true {
            let candidate = "\(stem) \(number)\(suffix)"
            if !taken.contains(folded(candidate)) { return candidate }
            number += 1
        }
    }
}

extension WorkspaceFileOperations {
    /// N01 for a folder: creates an empty folder "untitled folder" (or the first free "untitled folder N") in `folder`.
    /// The create is exclusive (`mkdirat` fails when the name exists), so another app that wins the race makes the
    /// next number be used. Returns `folder` plus the new name.
    func newFolder(in folder: URL, inside root: URL) throws -> URL {
        let dir = try OpenWorkspaceFolder(folder, inside: root)
        defer { dir.close() }
        var taken = try dir.foldedNames()
        for number in 1...Self.maxUntitledNumber {
            let name = FileNames.untitledFolderName(number)
            if taken.contains(FileNames.folded(name)) { continue }
            try beforeCreate?(folder, name)
            if mkdirat(dir.fd, name, 0o777) != 0 {
                let code = errno
                if code == EEXIST { taken.insert(FileNames.folded(name)); continue }
                if code == ENOENT { throw FileOperationError.folderMissing(folder: dir.name) }
                throw FileOperationError.from(errno: code, item: name, folder: dir.name)
            }
            dir.flush()
            return folder.appendingPathComponent(name, isDirectory: true)
        }
        throw FileOperationError.failed(item: dir.name, reason: "There are too many untitled folders in this folder.")
    }

    /// V04: the names in `items` that `folder` already has (ignoring case and Unicode form), in the order given.
    /// An item that is already in `folder` is not a clash with itself (V05).
    func clashingNames(of items: [URL], in folder: URL, inside root: URL) throws -> [String] {
        let dir = try OpenWorkspaceFolder(folder, inside: root)
        defer { dir.close() }
        let taken = try dir.foldedNames()
        let here = WorkspacePath.realPath(folder.path)
        return items.compactMap { item in
            let parent = WorkspacePath.realPath(item.deletingLastPathComponent().path)
            if parent != nil, parent == here { return nil }
            return taken.contains(FileNames.folded(item.lastPathComponent)) ? item.lastPathComponent : nil
        }
    }

    /// V05, Y01, Y03: moves `item` into `folder`, inside the workspace. A link is moved itself, never its target.
    /// A move into the folder the item is already in does nothing (the same URL is returned). A folder into itself
    /// or into its own child is refused. With `finalName` the item gets that name (used by undo); otherwise it keeps
    /// its name, or, with `.keepBoth` on a clash, the next free "name N". Returns the item's new URL.
    func move(_ item: URL, into folder: URL, inside root: URL, onClash: ClashChoice = .refuse,
              finalName: String? = nil) throws -> URL {
        let name = item.lastPathComponent
        let sourceFolder = try OpenWorkspaceFolder(item.deletingLastPathComponent(), inside: root)
        defer { sourceFolder.close() }
        let target = try OpenWorkspaceFolder(folder, inside: root)
        defer { target.close() }
        var info = stat()
        guard fstatat(sourceFolder.fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw FileOperationError.itemMissing(item: name)
        }
        let isFolder = (info.st_mode & S_IFMT) == S_IFDIR
        var sourceInfo = stat(), targetInfo = stat()
        if fstat(sourceFolder.fd, &sourceInfo) == 0, fstat(target.fd, &targetInfo) == 0,
           sourceInfo.st_ino == targetInfo.st_ino, sourceInfo.st_dev == targetInfo.st_dev, finalName == nil {
            return item  // V05: already there
        }
        if isFolder, let targetPath = OpenWorkspaceFolder.path(of: target.fd),
           let sourcePath = OpenWorkspaceFolder.path(of: sourceFolder.fd) {
            let own = (sourcePath.hasSuffix("/") ? sourcePath : sourcePath + "/") + name
            if targetPath == own || targetPath.hasPrefix(own + "/") {
                throw FileOperationError.failed(item: name, reason: "A folder can't be moved into itself.")
            }
        }
        var taken = try target.foldedNames()
        var destination = finalName ?? name
        if taken.contains(FileNames.folded(destination)) {
            guard onClash == .keepBoth else { throw FileOperationError.nameTaken(name: destination) }
            destination = FileNames.keepBothName(for: destination, isFolder: isFolder, taken: taken)
        }
        while true {
            if renameatx_np(sourceFolder.fd, name, target.fd, destination, UInt32(RENAME_EXCL)) == 0 { break }
            let code = errno
            switch code {
            case EEXIST:
                guard onClash == .keepBoth else { throw FileOperationError.nameTaken(name: destination) }
                taken.insert(FileNames.folded(destination))  // another app made it meanwhile: next number
                destination = FileNames.keepBothName(for: destination, isFolder: isFolder, taken: taken)
            case ENOENT: throw FileOperationError.itemMissing(item: name)
            case EXDEV:
                throw FileOperationError.failed(item: name, reason: "IYAL can only move items inside one disk. Use Finder to move them.")
            default: throw FileOperationError.from(errno: code, item: name, folder: target.name)
            }
        }
        sourceFolder.flush()
        target.flush()
        return folder.appendingPathComponent(destination, isDirectory: isFolder)
    }

    /// D01: moves `item` to the user's Trash (the system Trash, so Finder's Put Back works). Never deletes for good.
    /// A link is trashed itself, never its target (Y01). Returns where the item is in the Trash.
    func trash(_ item: URL, inside root: URL) throws -> URL {
        let name = item.lastPathComponent
        let parent = try OpenWorkspaceFolder(item.deletingLastPathComponent(), inside: root)
        defer { parent.close() }
        var info = stat()
        guard fstatat(parent.fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw FileOperationError.itemMissing(item: name)
        }
        // The path of the folder that was checked, not the caller's path: a folder swapped for a link after the check
        // cannot send another item to the Trash (SHIP-12-F9, Yazhini).
        let checked = OpenWorkspaceFolder.path(of: parent.fd).map { URL(fileURLWithPath: $0).appendingPathComponent(name) } ?? item
        do {
            var result: NSURL?
            try FileManager.default.trashItem(at: checked, resultingItemURL: &result)
            parent.flush()
            return (result as URL?) ?? item
        } catch let error as NSError {
            switch error.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError:
                throw FileOperationError.itemMissing(item: name)
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError:
                throw FileOperationError.noPermission(item: parent.name)
            default:
                throw FileOperationError.cannotTrash(
                    item: name, reason: error.localizedFailureReason ?? error.localizedDescription)
            }
        }
    }

    /// D06: puts an item from the Trash back at `original` (undo of Move to Trash, and of a new item). It never
    /// replaces anything: a name that is taken again, or a folder that is gone, is refused.
    func restore(_ trashed: URL, to original: URL, inside root: URL) throws -> URL {
        let name = original.lastPathComponent
        let target = try OpenWorkspaceFolder(original.deletingLastPathComponent(), inside: root)
        defer { target.close() }
        if try target.foldedNames().contains(FileNames.folded(name)) { throw FileOperationError.nameTaken(name: name) }
        if renameatx_np(AT_FDCWD, trashed.path, target.fd, name, UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            switch code {
            case EEXIST: throw FileOperationError.nameTaken(name: name)
            case ENOENT: throw FileOperationError.itemMissing(item: name)
            default: throw FileOperationError.from(errno: code, item: name, folder: target.name)
            }
        }
        target.flush()
        return original
    }

    /// N06: whether a new item is still untouched: a file of zero bytes, or a folder with nothing in it.
    static func isStillEmpty(_ item: URL) -> Bool {
        var info = stat()
        guard lstat(item.path, &info) == 0 else { return false }
        if (info.st_mode & S_IFMT) == S_IFDIR {
            return ((try? FileManager.default.contentsOfDirectory(atPath: item.path)) ?? ["x"]).isEmpty
        }
        return (info.st_mode & S_IFMT) == S_IFREG && info.st_size == 0
    }

    /// D02: how many items a folder holds in all (for "This folder and the N items inside it"). Stops counting at `limit`.
    static func countItems(in folder: URL, limit: Int = 10_000) -> Int {
        guard let walker = FileManager.default.enumerator(atPath: folder.path) else { return 0 }
        var count = 0
        while walker.nextObject() != nil {
            count += 1
            if count >= limit { break }
        }
        return count
    }
}

/// Which Markdown documents link to an item (UXC-FILEOPS-01 section 8, L01..L05; Q3 A: identify, do not rewrite).
/// Only reads. It does not follow links out of the workspace. It has a time limit: when time runs out the result
/// says it is not complete, and the sheet says so (L03, L04).
///
/// L05 note: the parser is not used here. The scan uses a documented simple pattern: inline links and images
/// `[text](target)` and `![alt](target)`, and reference definitions `[id]: target`, outside fenced code blocks.
/// A link inside an inline code span can be counted by mistake. Targets with a scheme, a leading "/" or only "#" are
/// not relative paths and are ignored.
enum WorkspaceLinks {
    struct Result: Equatable, Sendable {
        /// Workspace-relative paths of the documents that link to the items, sorted.
        var documents: [String]
        /// False when the time limit ended the scan early.
        var complete: Bool
    }

    /// Largest document the scan reads. A bigger one is skipped and the result is marked incomplete.
    static let maxDocumentBytes = 5 * 1024 * 1024

    private static let inline = try! NSRegularExpression(pattern: #"\]\(\s*<?([^)>\s]+)"#)
    private static let reference = try! NSRegularExpression(pattern: #"^ {0,3}\[[^\]]+\]:\s*<?(\S+?)>?(?:\s|$)"#,
                                                            options: .anchorsMatchLines)

    static func documents(linkingTo items: [URL], inside root: URL, timeLimit: TimeInterval = 2) -> Result {
        let deadline = Date().addingTimeInterval(timeLimit)
        let targets = items.map { FileNames.folded(PathKey.of($0)) }
        let inItems = { (path: String) -> Bool in
            let folded = FileNames.folded(path)
            return targets.contains { folded == $0 || folded.hasPrefix($0 + "/") }
        }
        var found: [String] = []
        var complete = true
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return Result(documents: [], complete: false) }
        let rootPath = PathKey.of(root)
        for case let url as URL in walker {
            if Date() > deadline { complete = false; break }
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            if values?.isSymbolicLink == true { walker.skipDescendants(); continue }
            guard values?.isRegularFile == true,
                  WorkspaceFiles.markdownExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if inItems(PathKey.of(url)) { continue }  // moves with the item: its own links stay valid
            if (values?.fileSize ?? 0) > maxDocumentBytes { complete = false; continue }
            guard let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
                complete = false
                continue
            }
            let folder = url.deletingLastPathComponent()
            if targetsOf(text).contains(where: { target in
                guard let resolved = resolve(target, from: folder) else { return false }
                return inItems(resolved)
            }) {
                let path = PathKey.of(url)
                found.append(path.hasPrefix(rootPath + "/") ? String(path.dropFirst(rootPath.count + 1)) : url.lastPathComponent)
            }
        }
        return Result(documents: found.sorted(), complete: complete)
    }

    /// The link targets in `text`, outside fenced code blocks.
    static func targetsOf(_ text: String) -> [String] {
        var kept: [Substring] = []
        var fence: Character?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.drop(while: { $0 == " " })
            if let mark = trimmed.first, mark == "`" || mark == "~", trimmed.prefix(3).allSatisfy({ $0 == mark }) {
                if fence == nil { fence = mark } else if fence == mark { fence = nil }
                continue
            }
            if fence == nil { kept.append(line) }
        }
        let body = kept.joined(separator: "\n")
        let whole = NSRange(body.startIndex..., in: body)
        var targets: [String] = []
        for regex in [inline, reference] {
            for match in regex.matches(in: body, range: whole) {
                if let range = Range(match.range(at: 1), in: body) { targets.append(String(body[range])) }
            }
        }
        return targets
    }

    /// The absolute path a relative link target points at, or nil for anything that is not a relative path.
    static func resolve(_ target: String, from folder: URL) -> String? {
        var path = target
        if let cut = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = String(path[..<cut]) }
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("://"), !path.lowercased().hasPrefix("mailto:"),
              let decoded = path.removingPercentEncoding else { return nil }
        return PathKey.of(URL(fileURLWithPath: decoded, relativeTo: folder).path)
    }

    /// The text of the confirmation sheets (L01, L02): "N documents link to this." and up to 5 names.
    static func summary(_ result: Result) -> String? {
        var lines: [String] = []
        if !result.documents.isEmpty {
            let n = result.documents.count
            lines.append(n == 1 ? "1 document links to this." : "\(n) documents link to this.")
            lines.append(result.documents.prefix(5).joined(separator: ", ")
                         + (n > 5 ? " and \(n - 5) more" : ""))
        }
        if !result.complete { lines.append("IYAL could not check every document for links.") }  // L03
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }
}
