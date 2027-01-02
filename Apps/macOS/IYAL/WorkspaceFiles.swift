// Non-UI workspace file logic. Folder tree: FR-WS-002, AC-WORK-002; UXC-SHELL-01-S01, S08, S10 (SHIP-04).
// Requirements/acceptance: AC-WORK-002 (open existing workspace without rewriting contents),
// AC-WORK-003 (partial: native folder selection, no bookmark persistence; panel lives in the UI layer),
// AC-WORK-004 (partial, not yet evidenced: open/edit/save, no offline check), AC-DOC-006 (partial: save and reopen).
// Safe save (SHIP-06): FR-EXP-001, AC-DOC-006, AC-WORK-013 (part); ADR-006 save path. Invariant: nothing is ever created in the workspace except the saved file itself.
import Foundation
import MarkdownParser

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
extension WorkspaceNode {
    fileprivate var flattenedDates: [Date?] { [modified] + (children ?? []).flatMap { $0.flattenedDates } }
}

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
    /// The modified date, for Sort By > Date Modified (R5-12). Never written anywhere.
    var modified: Date?

    /// Two rows are the same row when everything but the modified date is the same: a save of the open file changes only
    /// the date, and that must not redraw the sidebar (UXC-SHELL-01-S24). The model compares dates itself when the
    /// sidebar is sorted by date (`WorkspaceTree.datesDiffer`).
    static func == (a: WorkspaceNode, b: WorkspaceNode) -> Bool {
        a.kind == b.kind && a.name == b.name && a.relativePath == b.relativePath && a.url == b.url
            && a.isUnreadable == b.isUnreadable && a.children == b.children
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(kind)
        hasher.combine(name)
        hasher.combine(relativePath)
        hasher.combine(url)
        hasher.combine(isUnreadable)
        hasher.combine(children)
    }

    var id: String { kind == .accessNeeded ? relativePath + "/\u{0}access-needed" : relativePath }
    var isMarkdown: Bool { kind == .file && WorkspaceFiles.markdownExtensions.contains(url.pathExtension.lowercased()) }
    var file: WorkspaceFile? { kind == .file ? WorkspaceFile(relativePath: relativePath, url: url) : nil }
}

/// Result of listing a workspace root.
struct WorkspaceTree: Sendable, Equatable {
    var nodes: [WorkspaceNode]

    /// Whether any row's modified date differs from `other`'s. `==` ignores dates (see `WorkspaceNode.==`).
    func datesDiffer(from other: WorkspaceTree) -> Bool {
        let mine = nodes.flatMap { $0.flattenedDates }, theirs = other.nodes.flatMap { $0.flattenedDates }
        return mine != theirs
    }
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

/// M1-22: a file opened into the engine. `model.bytes`, `data` and the UTF-8 bytes of `text` are the same bytes.
struct OpenedDocument: Sendable {
    let model: SourceModel
    let text: String
    let data: Data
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

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]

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
                var node = WorkspaceNode(kind: .folder, name: name, relativePath: rel, url: url, children: [],
                                         modified: values?.contentModificationDate)
                do {
                    node.children = try children(of: url, relative: rel)
                } catch {
                    node.isUnreadable = true
                    node.children = [WorkspaceNode(kind: .accessNeeded, name: "Access Needed", relativePath: rel, url: url)]
                }
                folders.append(node)
            } else {
                files.append(WorkspaceNode(kind: .file, name: name, relativePath: rel, url: url,
                                           modified: values?.contentModificationDate))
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
        try open(url, inside: root).text
    }

    /// M1-22: opens a workspace file into the engine. See `open(_:inside:)`.
    static func open(_ file: WorkspaceFile) throws -> OpenedDocument {
        try open(file.url, inside: file.root)
    }

    /// M1-22: opens a file into the engine (the source model) and gives the text the window shows. The rules are
    /// those of `read(_:inside:)`; the model's bytes and the text's UTF-8 bytes are the same bytes.
    static func open(_ url: URL, inside root: URL) throws -> OpenedDocument {
        let target = try WorkspacePath.resolve(url, inside: root)
        let data: Data
        do {
            data = try Data(contentsOf: target)
        } catch {
            throw WorkspaceFileError.readFailed(reason: WorkspaceFileError.reason(for: error))
        }
        // M1-19 read hook: the source-aware model (DocumentEngine) takes the bytes first. It must give the same bytes
        // back, or the file is not opened. A file that is not valid UTF-8 is read only in the model and is still
        // refused here until the editor can show a read-only document (M1-21).
        let model = SourceModel(data: data)
        if model.editability == .readOnly(.notUTF8) { throw WorkspaceFileError.notUTF8 }
        guard model.serializedData() == data else {
            throw WorkspaceFileError.readFailed(reason: "The file could not be read without changing it.")
        }
        guard let text = String(validating: data, as: UTF8.self) else { throw WorkspaceFileError.notUTF8 }
        return OpenedDocument(model: model, text: text, data: data)
    }

    /// M1-22: the bytes a save writes. A read-only document gives none.
    static func ticket(for editor: DocumentEditor) throws -> SaveTicket {
        do {
            return try editor.saveTicket()
        } catch SaveError.readOnly(let why) {
            throw WorkspaceFileError.saveFailed(reason: why == .notUTF8
                ? "The file is not UTF-8 text, so IYAL opens it read only."
                : "IYAL could not prove that it can save this file without changing other parts of it.")
        }
    }

    /// M1-22, M1-22-F2: the slow part of a save (AC-DOC-006, AC-WORK-013). It needs no editor and no actor, so the
    /// window runs it on a background thread. `SafeSave` writes the ticket's bytes only while the disk still holds
    /// `expected` and reads the file back inside the same coordinated block; the proof is given only when the bytes
    /// read back are the ticket's bytes and reopen to the same bytes. The proof then goes to the live editor
    /// (`DocumentEditor.recordSaved`), and `proof.ticket.bytes` are the bytes on disk (the new baseline).
    /// Throws `notVerified` when the new bytes were written but the check after the swap failed: the editor then
    /// stays dirty, and the caller must take `written` as its new baseline.
    static func write(_ ticket: SaveTicket, to file: WorkspaceFile, expecting expected: Data,
                      using safeSave: SafeSave = SafeSave()) throws -> VerifiedSave {
        let written = Data(ticket.bytes)
        let readBack = try safeSave.write(written, to: file.url, inside: file.root, expecting: expected)
        guard let readBack else { throw WorkspaceFileError.notVerified(written: written, diskData: nil) }
        do {
            return try ticket.verified(readBack: [UInt8](readBack))
        } catch {
            throw WorkspaceFileError.notVerified(written: written, diskData: readBack)
        }
    }

    /// M1-22: all steps of a save in one call, for a caller that owns the editor (tests). The window uses `ticket`,
    /// `write` and `recordSaved` apart. Returns the bytes now on disk.
    @discardableResult
    static func save(_ editor: inout DocumentEditor, to file: WorkspaceFile, expecting expected: Data,
                     using safeSave: SafeSave = SafeSave()) throws -> Data {
        let proof = try write(ticket(for: editor), to: file, expecting: expected, using: safeSave)
        try editor.recordSaved(proof)
        return Data(proof.ticket.bytes)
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
    /// M1-22: the new bytes were written, but the file read back afterwards was not the same bytes (another app
    /// wrote at that moment) or could not be read (`diskData` nil). The document stays marked as edited.
    case notVerified(written: Data, diskData: Data?)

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
        case .notVerified:
            return "IYAL saved the file but could not check it afterwards, so it may not hold your latest changes."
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
///    A file that was already missing when the save started is put back, as before. With `onlyIfExists` (autosave,
///    M1-31 G2) it is not: a missing file stays missing, also when it vanishes during the save.
///
/// 7. M1-22: right after the swap, still inside the coordinated block, the file is read back (no link followed,
///    ordinary files only) and the bytes are returned, so the engine can prove that the disk holds what it gave
///    before it counts the document as saved.
///
/// Known limits (follow-ups): a hard link to the file is split by the swap (the user is warned when the file is
/// opened, HARDLINK-001; saving is not refused); an app that writes without file
/// coordination can still change the bytes (or remove the file) in the very short time between the final read and the swap; when the
/// workspace is itself a volume root on an external disk, the system may put its replacement folder
/// (`.TemporaryItems`) at that root (SPK-WS-01).
struct SafeSave {
    /// Test seam (PR #6 item 11): runs after the new bytes are staged and their metadata set, just before the swap.
    /// Throwing from it stops the save, as a failure at that point would.
    var beforeSwap: ((_ staged: URL) throws -> Void)?
    /// Test seam (SHIP-10-F4): runs inside the coordinated block, after staging, just before the final disk check of
    /// `expecting`. A test changes the file here to show that a late outside change is still caught.
    var beforeDiskCheck: ((_ target: URL) throws -> Void)?
    /// Test seam (M1-22): runs inside the coordinated block right after the swap, before the read-back. A test
    /// changes or removes the file here to show that the engine does not count such a save as done. It cannot
    /// throw: the swap already happened.
    var afterSwap: ((_ target: URL) -> Void)?
    /// Test seam (M1-24a, AC-NFR-004): runs while the staged copy is made: the file is there, its bytes are not.
    var whileStaging: ((_ staged: URL) throws -> Void)?
    /// M1-31 G2: write only over a file that is there; never create one. Autosave sets it.
    var onlyIfExists = false

    init(beforeSwap: ((_ staged: URL) throws -> Void)? = nil,
         beforeDiskCheck: ((_ target: URL) throws -> Void)? = nil,
         afterSwap: ((_ target: URL) -> Void)? = nil,
         whileStaging: ((_ staged: URL) throws -> Void)? = nil) {
        self.whileStaging = whileStaging
        self.beforeSwap = beforeSwap
        self.beforeDiskCheck = beforeDiskCheck
        self.afterSwap = afterSwap
    }

    /// Writes `data` safely. With `expected`, the save goes ahead only while the file still holds those bytes (or
    /// was already missing when the save started); see step 6 above. Returns the bytes read back from the file
    /// right after the swap, inside the same coordinated block (step 7), or nil when they could not be read.
    @discardableResult
    func write(_ data: Data, to url: URL, inside root: URL, expecting expected: Data? = nil) throws -> Data? {
        let target: URL
        do {
            target = try WorkspacePath.resolve(url, inside: root)
        } catch WorkspaceFileError.readFailed(let reason) {
            throw WorkspaceFileError.saveFailed(reason: reason)
        }
        let values = try? target.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
        let exists = values != nil
        if !exists && onlyIfExists { throw Self.fileIsGone }
        if exists && values?.isRegularFile != true { throw WorkspaceFileError.notAFile }
        if exists && !FileManager.default.isWritableFile(atPath: target.path) {
            throw WorkspaceFileError.saveFailed(reason: "The file is read-only.")
        }

        var coordinationError: NSError?
        var failure: Error?
        var readBack: Data?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: target, options: exists ? .forReplacing : [], error: &coordinationError
        ) { coordinated in
            do {
                // Yazhini PR 22 Y2: the path must still lead to the same real file inside the root.
                guard try WorkspacePath.resolve(url, inside: root).path == target.path else {
                    throw WorkspaceFileError.saveFailed(reason: "The file was moved or changed into a link while saving.")
                }
                try replace(coordinated, with: data, exists: exists, expected: expected)
                afterSwap?(coordinated)
                readBack = Self.readBack(coordinated)
            } catch {
                failure = error
            }
        }
        if let error = failure ?? coordinationError {
            if let known = error as? WorkspaceFileError { throw known }
            throw WorkspaceFileError.saveFailed(reason: WorkspaceFileError.reason(for: error))
        }
        return readBack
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
        // The swap itself must never make a file that was removed since the check above.
        if onlyIfExists && !FileManager.default.fileExists(atPath: target.path) { throw Self.fileIsGone }
        if exists {
            _ = try fm.replaceItemAt(target, withItemAt: staged, backupItemName: nil, options: [])
        } else {
            // The file was removed outside the app: put it back. moveItem never overwrites an item that appeared since.
            try fm.moveItem(at: staged, to: target)
        }
        flushFolder(folder)
    }

    /// M1-22 step 7 (Yazhini PR 112 finding 1): reads the file just written without following a link put at its
    /// path, and only when it is an ordinary file. Any other answer is nil (not verified), never success.
    private static func readBack(_ url: URL) -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        do { return try handle.readToEnd() ?? Data() } catch { return nil }
    }

    private static let fileIsGone = WorkspaceFileError.saveFailed(reason: "The file was moved or deleted while saving.")

    /// SHIP-10-F3, F4: the file must still hold `expected`. A file that cannot be read is never saved over, because
    /// IYAL cannot tell whether another app changed it.
    private func checkDisk(_ target: URL, holds expected: Data) throws {
        let current: Data
        do {
            current = try Data(contentsOf: target)
        } catch {
            if !FileManager.default.fileExists(atPath: target.path) {
                throw Self.fileIsGone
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
        try whileStaging?(url)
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

// MARK: - New Markdown file (SHIP-11 part a)
// FR-WS-003, AC-WORK-007, AC-WORK-008, AC-WORK-009; UXC-FILEOPS-01 N01, N02, N05, R02, R03, R08, NR01..NR06, Y01, Y02,
// E01..E07; SYMLINK-001. Core only: the menu, the inline name field and undo come in SHIP-11 part b.

/// A name the user typed that the disk or the contract does not allow (UXC-FILEOPS-01 section 6).
/// `message` is the text shown under the name field.
enum FileNameProblem: Equatable, Sendable {
    case empty              // NR01
    case slashOrColon       // NR02
    case notAllowed         // NR03 ("." or ".."), NR06 (control characters)
    case tooLong            // NR04

    var message: String {
        switch self {
        case .empty: return "Enter a name."
        case .slashOrColon: return "A name can't contain / or :."
        case .notAllowed: return "That name isn't allowed."
        case .tooLong: return "That name is too long."
        }
    }
}

/// Name rules for items the user creates or names (UXC-FILEOPS-01 section 6). Pure functions; no disk access.
enum FileNames {
    /// NR04: the disk limit for one name, in UTF-8 bytes, extension included.
    static let maxBytes = 255
    /// M1-34: the Unicode direction-control characters (marks, embeddings, overrides, isolates). Joiners such as
    /// U+200C and U+200D are NOT in this list: Tamil and other scripts need them in ordinary names.
    static let directionControls: Set<UInt32> =
        Set<UInt32>([0x061C, 0x200E, 0x200F]).union(0x202A...0x202E).union(0x2066...0x2069)
    /// NR05: a warning only; the name is still allowed.
    static let hiddenWarning = "Names that start with a dot are hidden in Finder."

    /// R08, NR01: leading and trailing spaces are not part of a name.
    static func trimmed(_ typed: String) -> String { typed.trimmingCharacters(in: .whitespaces) }

    /// NR01..NR04, NR06 for the whole name as it will be written (after trimming, and after N03 adds ".md").
    static func problem(in name: String) -> FileNameProblem? {
        if name.isEmpty { return .empty }
        if name == "." || name == ".." { return .notAllowed }
        if name.contains("/") || name.contains(":") { return .slashOrColon }
        if name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) { return .notAllowed }
        // M1-34, NAME-BIDI-001: hidden direction-control characters can make a name read differently from what it is.
        if name.unicodeScalars.contains(where: { directionControls.contains($0.value) }) { return .notAllowed }
        if name.utf8.count > maxBytes { return .tooLong }
        return nil
    }

    /// NR05.
    static func warning(for name: String) -> String? { name.hasPrefix(".") ? hiddenWarning : nil }

    /// N03: the name to write for a new Markdown file. It always ends in ".md"; a typed name without it gets it
    /// ("notes" and "notes.txt" become "notes.md" and "notes.txt.md"). The text is otherwise kept as typed (NR07).
    static func markdownName(fromTyped typed: String) -> String {
        let name = trimmed(typed)
        return name.isEmpty || name.lowercased().hasSuffix(".md") ? name : name + ".md"
    }

    /// The form used to compare names: a Mac disk can treat names that differ only in upper and lower case, or in
    /// Unicode form, as the same name (N02, R03).
    static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: nil).decomposedStringWithCanonicalMapping
    }

    /// N02: "Untitled.md", then "Untitled 2.md", "Untitled 3.md" and so on.
    static func untitledName(_ number: Int) -> String { number <= 1 ? "Untitled.md" : "Untitled \(number).md" }
}

/// Errors of file operations (UXC-FILEOPS-01 section 7). The UI shows `title` and `message` in a sheet with one
/// OK button, except `invalidName` and `nameTaken`, which stay under the name field. After any of these errors
/// nothing was created, renamed or replaced.
enum FileOperationError: LocalizedError, Equatable {
    case invalidName(FileNameProblem)
    /// R03: another item in the folder has this name, ignoring case and Unicode form.
    case nameTaken(name: String)
    /// E01. `item` is the folder that could not be changed.
    case noPermission(item: String)
    /// E02.
    case diskFull(item: String)
    /// E03.
    case itemMissing(item: String)
    /// E04.
    case folderMissing(folder: String)
    /// E05 (SYMLINK-001): the folder or item is a link to a place outside the workspace, or to nothing.
    case linkOutsideWorkspace(item: String)
    /// E07.
    case failed(item: String, reason: String)
    /// D07: macOS can't move the item to the Trash (for example a volume with no Trash). IYAL never deletes instead.
    case cannotTrash(item: String, reason: String)

    var title: String {
        switch self {
        case .invalidName(let problem): return problem.message
        case .nameTaken(let name): return "An item named \"\(name)\" already exists in this folder."
        case .noPermission(let item), .linkOutsideWorkspace(let item), .failed(let item, _):
            return "\"\(item)\" can't be changed."
        case .diskFull(let item): return "\"\(item)\" can't be created."
        case .cannotTrash: return "This item can't be moved to the Trash."
        case .itemMissing(let item): return "\"\(item)\" is no longer there."
        case .folderMissing(let folder): return "The folder \"\(folder)\" is no longer there."
        }
    }

    var message: String {
        switch self {
        case .invalidName: return ""
        case .nameTaken: return "Choose a different name."
        case .noPermission: return "You don't have permission to change this folder."
        case .diskFull: return "The disk is full."
        case .itemMissing: return "It was moved or deleted outside IYAL. The sidebar has been updated."
        case .folderMissing: return "Nothing was changed."
        case .linkOutsideWorkspace: return "This is a link to something outside the workspace. IYAL does not follow it."
        case .failed(_, let reason), .cannotTrash(_, let reason): return reason
        }
    }

    var errorDescription: String? { message.isEmpty ? title : "\(title) \(message)" }

    /// Plain words for a failed system call on `item` in `folder`.
    static func from(errno code: Int32, item: String, folder: String) -> FileOperationError {
        switch code {
        case EACCES, EPERM: return .noPermission(item: folder)
        case ENOSPC, EDQUOT: return .diskFull(item: item)
        case EROFS: return .failed(item: item, reason: "The disk is read-only.")
        case ENAMETOOLONG: return .invalidName(.tooLong)
        default: return .failed(item: item, reason: String(cString: strerror(code)))
        }
    }
}

/// A workspace folder opened for a change (SYMLINK-001, UXC-FILEOPS-01-Y02). It may be the root itself or reached
/// through links, but its real path must be inside the root. The check is made again on the open descriptor, so a
/// folder swapped for a link after the first check is refused; every change is then made relative to that descriptor.
struct OpenWorkspaceFolder {
    let fd: Int32
    /// The folder's name as the caller gave it, for messages.
    let name: String

    init(_ folder: URL, inside root: URL) throws {
        name = folder.lastPathComponent
        guard let real = WorkspacePath.realPath(folder.path) else {
            if WorkspacePath.isSymbolicLink(folder.path) { throw FileOperationError.linkOutsideWorkspace(item: name) }
            throw FileOperationError.folderMissing(folder: name)
        }
        guard let rootPath = Self.descriptorPath(root.path), let realRoot = WorkspacePath.realPath(root.path) else {
            throw FileOperationError.folderMissing(folder: root.lastPathComponent)
        }
        guard real == realRoot || real.hasPrefix(realRoot.hasSuffix("/") ? realRoot : realRoot + "/") else {
            throw FileOperationError.linkOutsideWorkspace(item: name)
        }
        let fd = open(real, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 {
            let code = errno
            switch code {
            case ENOENT: throw FileOperationError.folderMissing(folder: name)
            case ELOOP: throw FileOperationError.linkOutsideWorkspace(item: name)
            case ENOTDIR: throw FileOperationError.failed(item: name, reason: "This is not a folder.")
            default: throw FileOperationError.from(errno: code, item: name, folder: name)
            }
        }
        // Both paths come from the kernel the same way, so firmlinks and "/private" cannot make them differ.
        guard let opened = Self.path(of: fd),
              opened == rootPath || opened.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") else {
            _ = Darwin.close(fd)
            throw FileOperationError.linkOutsideWorkspace(item: name)
        }
        self.fd = fd
    }

    func close() { _ = Darwin.close(fd) }

    /// Names in the folder, in the folded form of `FileNames.folded`. Hidden names are included.
    func foldedNames() throws -> Set<String> {
        guard let path = Self.path(of: fd) else { throw FileOperationError.folderMissing(folder: name) }
        do {
            return Set(try FileManager.default.contentsOfDirectory(atPath: path).map(FileNames.folded))
        } catch {
            throw FileOperationError.noPermission(item: name)
        }
    }

    /// Read is needed too: the free-name check lists the folder (Vignesh PR 52 note 4).
    func canCreate() -> Bool { faccessat(fd, ".", R_OK | W_OK | X_OK, 0) == 0 }

    /// Makes the new directory entry durable. Best effort: the change already happened.
    func flush() { if fcntl(fd, F_FULLFSYNC) != 0 { _ = fsync(fd) } }

    static func path(of fd: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buffer) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func descriptorPath(_ path: String) -> String? {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { _ = Darwin.close(fd) }
        return Self.path(of: fd)
    }
}

/// Creates and names items in the workspace (SHIP-11 part a). A create adds exactly one item and never replaces
/// or opens an existing one (AC-WORK-007, 008, 009). Nothing else is written in the workspace: no marker, no hidden
/// file, no temporary copy. Blocking file-system work: call it off the main thread.
///
/// Known limit: on a case-sensitive disk, another app can create "untitled.md" after IYAL lists the folder and
/// before it creates "Untitled.md". Both files then exist; neither is overwritten.
struct WorkspaceFileOperations {
    /// Test seam (UXC-FILEOPS-01-N02): runs just before each exclusive create, with the name about to be tried.
    /// A test makes that name here to act as another app that wins the race.
    var beforeCreate: ((_ folder: URL, _ name: String) throws -> Void)?
    /// Test seam (SHIP-13-F4): replaces the system call that moves an item to the Trash. Returns where the item went (nil: the system did not say).
    var trashItem: ((_ item: URL) throws -> URL?)?

    /// The highest N tried for "Untitled N.md".
    static let maxUntitledNumber = 9_999

    init(beforeCreate: ((_ folder: URL, _ name: String) throws -> Void)? = nil,
         trashItem: ((_ item: URL) throws -> URL?)? = nil) {
        self.beforeCreate = beforeCreate
        self.trashItem = trashItem
    }

    /// UXC-FILEOPS-01-N05: whether New may be offered for `folder` (inside the workspace by SYMLINK-001, and writable).
    static func canCreateItems(in folder: URL, inside root: URL) -> Bool {
        guard let dir = try? OpenWorkspaceFolder(folder, inside: root) else { return false }
        defer { dir.close() }
        return dir.canCreate()
    }

    /// N01, N02: creates an empty (zero-byte) "Untitled.md" in `folder`, or the first free "Untitled N.md".
    /// Names are compared ignoring case and Unicode form. The create is exclusive (`O_CREAT | O_EXCL`), so if another
    /// app makes the same name first, the next number is used. Returns `folder` plus the new name.
    func newMarkdownFile(in folder: URL, inside root: URL) throws -> URL {
        let dir = try OpenWorkspaceFolder(folder, inside: root)
        defer { dir.close() }
        var taken = try dir.foldedNames()
        for number in 1...Self.maxUntitledNumber {
            let name = FileNames.untitledName(number)
            if taken.contains(FileNames.folded(name)) { continue }
            try beforeCreate?(folder, name)
            let fd = openat(dir.fd, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o666)
            if fd < 0 {
                let code = errno
                if code == EEXIST { taken.insert(FileNames.folded(name)); continue }
                if code == ENOENT { throw FileOperationError.folderMissing(folder: dir.name) }
                throw FileOperationError.from(errno: code, item: name, folder: dir.name)
            }
            _ = Darwin.close(fd)
            dir.flush()
            return folder.appendingPathComponent(name)
        }
        throw FileOperationError.failed(item: dir.name, reason: "There are too many untitled files in this folder.")
    }

    /// Names an item in its own folder: the name step after New (UXC-FILEOPS-01 section 4, step 5). SHIP-12 adds the
    /// rest of Rename (extension sheet, links, open files, undo). The name is trimmed (R08) and checked (NR01..NR06).
    /// It never replaces another item: a name that another item in the folder has, ignoring case and Unicode form,
    /// is refused (R03). A change of only case or Unicode form of the same item works (R02); the same name does
    /// nothing. A link is renamed itself, never its target (Y01). Returns the item's new URL.
    /// An empty name throws `invalidName(.empty)`; the caller (SHIP-11 part b) turns an empty commit into "keep the
    /// name" before calling, as NR01 says.
    /// `enforceNameRules: false` is for undo and redo: the name is one an existing item had or has, so it is used as it
    /// is, not trimmed and not checked again (SHIP-12-F8, Yazhini).
    func rename(_ item: URL, to typed: String, inside root: URL, enforceNameRules: Bool = true) throws -> URL {
        let name = enforceNameRules ? FileNames.trimmed(typed) : typed
        if enforceNameRules, let problem = FileNames.problem(in: name) { throw FileOperationError.invalidName(problem) }
        if name.isEmpty || name.contains("/") { throw FileOperationError.invalidName(.notAllowed) }  // never a path, even for undo
        let old = item.lastPathComponent
        let folder = item.deletingLastPathComponent()
        if name == old { return item }
        let dir = try OpenWorkspaceFolder(folder, inside: root)
        defer { dir.close() }
        var itemInfo = stat()
        guard fstatat(dir.fd, old, &itemInfo, AT_SYMLINK_NOFOLLOW) == 0 else {
            throw FileOperationError.itemMissing(item: old)
        }
        let sameItem = FileNames.folded(name) == FileNames.folded(old)
        var flags = UInt32(RENAME_EXCL)
        if sameItem {
            // R02: on a case-insensitive disk the new name is the item itself, so RENAME_EXCL would refuse it.
            // On a case-sensitive disk another item may have exactly the new name: never replace it. Flags 0 only
            // when the exact new name is the item itself; otherwise keep RENAME_EXCL (Yazhini PR 52 N1, Vignesh 3).
            var other = stat()
            if fstatat(dir.fd, name, &other, AT_SYMLINK_NOFOLLOW) == 0 {
                guard other.st_ino == itemInfo.st_ino && other.st_dev == itemInfo.st_dev else {
                    throw FileOperationError.nameTaken(name: name)
                }
                flags = 0
            }
        } else if try dir.foldedNames().contains(FileNames.folded(name)) {
            throw FileOperationError.nameTaken(name: name)
        }
        if renameatx_np(dir.fd, old, dir.fd, name, flags) != 0 {
            let code = errno
            switch code {
            case EEXIST: throw FileOperationError.nameTaken(name: name)
            case ENOENT: throw FileOperationError.itemMissing(item: old)
            default: throw FileOperationError.from(errno: code, item: old, folder: dir.name)
            }
        }
        dir.flush()
        return folder.appendingPathComponent(name)
    }
}
