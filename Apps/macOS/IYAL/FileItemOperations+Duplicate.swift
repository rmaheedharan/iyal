// R5-08 Duplicate file: core. FR-WS-003, AC-WORK-007, AC-WORK-008, AC-WORK-009; SYMLINK-001. Blocking file-system work:
// call it off the main thread. The copy is a new file next to the original ("name copy.md", "name copy 2.md"; the rule is
// `CopyName`). The create is exclusive (`O_EXCL`), so an existing item is never replaced. A link is never followed and a
// folder is not copied here. Nothing else is written in the workspace: if the copy fails half way, the partial file is removed.
import Darwin
import Foundation
import MarkdownParser

extension WorkspaceFileOperations {
    /// Makes a copy of the file `item` in its own folder and returns its URL.
    func duplicate(_ item: URL, inside root: URL) throws -> URL {
        let name = item.lastPathComponent
        let folder = item.deletingLastPathComponent()
        let dir = try OpenWorkspaceFolder(folder, inside: root)
        defer { dir.close() }
        // O_NONBLOCK: opening a named pipe must not wait for a writer; the type is checked right after.
        let source = openat(dir.fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard source >= 0 else {
            let code = errno
            if code == ENOENT { throw FileOperationError.itemMissing(item: name) }
            if code == ELOOP { throw FileOperationError.failed(item: name, reason: "A link can't be duplicated.") }
            throw FileOperationError.from(errno: code, item: name, folder: dir.name)
        }
        defer { Darwin.close(source) }
        var info = stat()
        guard fstat(source, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw FileOperationError.failed(item: name, reason: "Only a file can be duplicated.")
        }
        var taken = try dir.foldedNames()
        while let copyName = CopyName.first(for: name, isFolder: false, siblings: taken) {
            try beforeCreate?(folder, copyName)
            let target = openat(dir.fd, copyName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o666)
            if target < 0 {
                let code = errno
                if code == EEXIST { taken.insert(FileNames.folded(copyName)); continue }
                if code == ENOENT { throw FileOperationError.folderMissing(folder: dir.name) }
                throw FileOperationError.from(errno: code, item: copyName, folder: dir.name)
            }
            var copied = fcopyfile(source, target, nil, copyfile_flags_t(COPYFILE_DATA))
            // The copy keeps the permissions of the original: a private file (0600) stays private.
            if copied == 0 { copied = fchmod(target, info.st_mode & 0o7777) }
            let code = errno
            Darwin.close(target)
            if copied != 0 {
                _ = unlinkat(dir.fd, copyName, 0)  // never leave a half copy
                throw FileOperationError.from(errno: code, item: copyName, folder: dir.name)
            }
            dir.flush()
            return folder.appendingPathComponent(copyName)
        }
        throw FileOperationError.failed(item: name, reason: "There are too many copies of this file.")
    }
}
