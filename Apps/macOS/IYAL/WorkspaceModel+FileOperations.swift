// New Folder, Rename (existing items), Move To..., Move to Trash and undo of file actions (SHIP-12).
// FR-WS-003, AC-WORK-007; UXC-FILEOPS-01 T01..T05, M02..M06, N06, R01..R08, V03..V06, D01..D07, U01, L01..L03, E01..E08.
// The core is `WorkspaceFileOperations` (WorkspaceFiles.swift, FileItemOperations.swift). The sheets are shown by the
// window (WorkspaceView.swift); this file decides what each answer does.
//
// One item at a time: the sidebar selects one row (UXC-SHELL-01 S03). The core already takes one item per call, so
// many rows (T03) is a later change of the selection, not of the core.
// Not in this slice: drag and drop to move (V01, V02, needs a real pointer to check) and several rows at once.
import Foundation
import MarkdownParser

// MARK: Sheets

/// A sheet of a file operation that waits for an answer. The first button is the default (Return); the button at
/// `cancelIndex` answers Esc. The window shows it as an alert sheet.
struct FileSheet: Equatable {
    struct Button: Equatable {
        let title: String
        var isDestructive = false
    }

    let id: Int
    let title: String
    let text: String
    let buttons: [Button]
    var cancelIndex: Int
}

// MARK: Undo history

/// The disk state of a file right after a rename: undo is offered only while it is the same (U01).
struct FileStamp: Equatable, Sendable {
    let size: Int
    let modified: Date?

    static func of(_ url: URL) -> FileStamp? {
        // A fresh URL: a URL object keeps the values it read before, which would hide a change on disk.
        guard let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
        return FileStamp(size: values.fileSize ?? 0, modified: values.contentModificationDate)
    }
}

/// One file action that can be undone. `before` is where the item was, `after` where the action put it. For a trashed
/// item `after` is its place in the Trash; for a new item `before` is the item and `after` is its place in the Trash
/// once undone (it starts equal to `before`).
struct FileEntry: Equatable, Sendable {
    enum Kind: Sendable { case created, renamed, moved, trashed }

    let kind: Kind
    var before: URL
    var after: URL
    var isFolder = false
    var stamp: FileStamp?
    /// Which item it is (device and inode), recorded when the action was done. Undo and redo are blocked when the item
    /// at the place is another one (SHIP-12-F10).
    var identity: ItemIdentity?
    /// LINKS-UI: set when the step also changed links; undo then goes through `LinkUpdateSession.undo`, and Redo is not offered.
    var receipt: LinkRewriteReceipt?

    /// Where the item is right now, before this undo or redo step: the place the step works on.
    func itemURL(undo: Bool) -> URL {
        switch kind {
        case .created: return undo ? before : after
        case .trashed: return undo ? after : before
        case .renamed, .moved: return undo ? after : before
        }
    }

    /// False when the item at `itemURL(undo:)` is not the one this entry recorded (or none was recorded).
    func identityHolds(undo: Bool) -> Bool { ItemIdentity.holds(identity, at: itemURL(undo: undo)) }

    /// The words after "Undo " and "Redo " (M06).
    var actionName: String {
        switch kind {
        case .created: return isFolder ? "New Folder" : "New Markdown File"
        case .renamed: return receipt == nil ? "Rename" : "Rename and Update Links"
        case .moved: return receipt == nil ? "Move" : "Move and Update Links"
        case .trashed: return "Move to Trash"
        }
    }
}

/// The undo and redo stacks of one window (UXC-FILEOPS-01-M06). Never stored in the workspace.
struct FileHistory: Equatable {
    static let limit = 50

    private(set) var undoStack: [FileEntry] = []
    private(set) var redoStack: [FileEntry] = []
    /// The last undo or redo found that its conditions no longer hold; the menu item is greyed (U01).
    var undoBlocked = false
    var redoBlocked = false

    mutating func record(_ entry: FileEntry) {
        undoStack.append(entry)
        if undoStack.count > Self.limit { undoStack.removeFirst() }
        redoStack = []
        undoBlocked = false
        redoBlocked = false
    }

    /// A new item that is named right after it is made: undo of the create then trashes the item under its new name.
    mutating func renameCreated(from old: URL, to new: URL) {
        guard let last = undoStack.last, last.kind == .created, last.before == old else { return }
        undoStack[undoStack.count - 1].before = new
        undoStack[undoStack.count - 1].after = new
    }

    /// The undo of a step that also changed links: it is gone and cannot be redone.
    mutating func dropLastUndo() {
        if !undoStack.isEmpty { undoStack.removeLast() }
        undoBlocked = false
        redoBlocked = false
    }

    mutating func finishUndo(_ updated: FileEntry) {
        if !undoStack.isEmpty { undoStack.removeLast() }
        redoStack.append(updated)
        undoBlocked = false
        redoBlocked = false
    }

    mutating func finishRedo(_ updated: FileEntry) {
        if !redoStack.isEmpty { redoStack.removeLast() }
        undoStack.append(updated)
        undoBlocked = false
        redoBlocked = false
    }

    var undoTitle: String {
        guard let entry = undoStack.last else { return "Undo File Action" }
        return (undoBlocked ? "Can\u{2019}t Undo " : "Undo ") + entry.actionName
    }

    var redoTitle: String {
        guard let entry = redoStack.last else { return "Redo File Action" }
        return (redoBlocked ? "Can\u{2019}t Redo " : "Redo ") + entry.actionName
    }

    var canUndo: Bool { !undoStack.isEmpty && !undoBlocked }
    var canRedo: Bool { !redoStack.isEmpty && !redoBlocked }
}

/// What a history step found.
enum FileHistoryOutcome: Sendable {
    case done(FileEntry)
    /// The conditions of U01, D06 or N06 no longer hold. Nothing was changed; the item is greyed.
    case blocked
    case failed(FileOperationError)
}

// MARK: Model

extension WorkspaceModel {
    /// Rows that can be changed now: a listed row (not "Access Needed"), and no other change, name step, sheet or
    /// unsaved-changes question in progress (T05: the menu items stay visible and are disabled when they cannot apply).
    func canChange(row id: String?) -> Bool {
        guard newFileStateAllows, let id, let node = SidebarMenuItem.node(withID: id, in: tree.nodes) else { return false }
        return node.kind != .accessNeeded
    }

    /// Shows a sheet; `handler` gets the index of the button pressed.
    func presentFileSheet(title: String, text: String, buttons: [FileSheet.Button], cancelIndex: Int,
                          handler: @escaping (Int) -> Void) {
        fileSheetCount += 1
        fileSheetHandler = handler
        fileSheet = FileSheet(id: fileSheetCount, title: title, text: text, buttons: buttons, cancelIndex: cancelIndex)
    }

    /// The window calls this with the button the user pressed.
    func answerFileSheet(_ index: Int) {
        let handler = fileSheetHandler
        fileSheet = nil
        fileSheetHandler = nil
        handler?(index)
    }

    // MARK: Rename (UXC-FILEOPS-01 section 5.1)

    /// M03: the name field opens on the row, with the current name (R01). A file selects the name without its extension.
    func renameRow(_ id: String?) {
        guard let id, canChange(row: id), let node = SidebarMenuItem.node(withID: id, in: tree.nodes) else { return }
        commitPendingEdit?()
        naming = NewFileNaming(id: node.id, url: node.url, kind: node.kind == .folder ? .renameFolder : .renameFile)
        nameDraft = node.name
        nameCommitError = nil
    }

    /// R04: a typed name with another extension asks first. Returns true when the sheet was shown.
    func askAboutExtensionChange(_ naming: NewFileNaming, typed name: String, fieldHasFocus: Bool) -> Bool {
        guard naming.kind == .renameFile else { return false }
        let old = (naming.name as NSString).pathExtension
        let new = (name as NSString).pathExtension
        guard !old.isEmpty, old.lowercased() != new.lowercased() else { return false }
        let title = new.isEmpty ? "Remove the extension .\(old)?" : "Change the extension from .\(old) to .\(new)?"
        presentFileSheet(
            title: title, text: "The file may no longer open as a Markdown document.",
            buttons: [.init(title: "Keep .\(old)"), .init(title: new.isEmpty ? "Remove .\(old)" : "Use .\(new)")],
            cancelIndex: 0) { [weak self] index in
                guard let self, self.naming == naming else { return }
                if index == 0 {
                    let stem = new.isEmpty ? name : (name as NSString).deletingPathExtension
                    self.nameDraft = stem + "." + old
                    self.startRename(naming, to: self.nameDraft, fieldHasFocus: fieldHasFocus)
                } else {
                    self.startRename(naming, to: name, fieldHasFocus: fieldHasFocus)
                }
        }
        return true
    }

    /// The path of `url` in the workspace ("" for the root itself), or its name when it is not below the root.
    func relativePath(of url: URL) -> String {
        guard let root else { return url.lastPathComponent }
        let path = PathKey.of(url), base = PathKey.of(root)
        if path == base { return "" }
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : url.lastPathComponent
    }

    /// R05..R07: the item at `old` is now at `new` (a rename, a move or an undo). The open document, the selected row
    /// and the open folders follow it. The document keeps its text, its unsaved edits and its disk baseline; a disk
    /// check that started with the old name is dropped, and a "moved or deleted" banner it showed is taken away.
    func retarget(from old: URL, to new: URL) {
        let oldRel = relativePath(of: old), newRel = relativePath(of: new)
        func mapped(_ rel: String) -> String? {
            if rel == oldRel { return newRel }
            if rel.hasPrefix(oldRel + "/") { return newRel + rel.dropFirst(oldRel.count) }
            return nil
        }
        expandedFolders = Set(expandedFolders.map { mapped($0) ?? $0 })
        followPins(from: old, to: new)
        if let current = selection {
            let path = PathKey.of(current.url), from = PathKey.of(old)
            if PathKey.isInside(path, from) {
                // Built from `new` itself, so the URL keeps the form the rest of the model uses.
                let moved = URL(fileURLWithPath: new.path + path.dropFirst(from.count))
                selection = WorkspaceFile(relativePath: relativePath(of: moved), url: moved)
                documentGeneration += 1
                if externalChange == .deleted { externalChange = nil }
            }
        }
        if let row = sidebarSelection, let now = mapped(row) { sidebarSelection = now }
        WindowTabs.relayMove(from: old, to: new, source: self)  // TABS-1 F01: other tabs of this folder follow too
    }

    // MARK: New Folder (section 4)

    /// M02: File > New Folder, in the folder of the selected row (T01).
    func newFolder() { newFolder(forRow: sidebarSelection) }

    /// New Folder for the sidebar row `id`, or for the workspace root when `id` is nil.
    func newFolder(forRow id: String?) {
        guard newFileStateAllows, let target = newFileTarget(forRow: id), let root, !isChangingFiles else { return }
        let folder = target.url, folderPath = target.relativePath
        isChangingFiles = true
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()  // M1-22-F2: a running save ends first, so it cannot put the old name back
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.run(item: folder.lastPathComponent) {
                    try WorkspaceFileOperations().newFolder(in: folder, inside: root)
                }
            }.value
            await self?.finishNewFolder(result, folder: folder, folderPath: folderPath, root: root)
        }
    }

    private func finishNewFolder(_ result: Result<URL, FileOperationError>, folder: URL, folderPath: String,
                                 root: URL) async {
        defer { changeEnded() }
        guard root == self.root else { return }
        refresh()  // on failure too: the sidebar matches the disk (N07)
        let url: URL
        switch result {
        case .failure(let error):
            showFileError(error)
            return
        case .success(let created):
            url = created
        }
        await loadTask?.value
        guard root == self.root else { return }
        let id = folderPath.isEmpty ? url.lastPathComponent : folderPath + "/" + url.lastPathComponent
        var path = folderPath
        while !path.isEmpty {  // T02: the target folder and the folders above it are open, so the new row shows
            expandedFolders.insert(path)
            path = (path as NSString).deletingLastPathComponent
        }
        showAllRowsForNaming()  // a filter must not hide the row that is being named
        sidebarSelection = id
        naming = NewFileNaming(id: id, url: url, kind: .newFolder)
        nameDraft = url.lastPathComponent
        nameCommitError = nil
        fileHistory.record(FileEntry(kind: .created, before: url, after: url, isFolder: true, identity: ItemIdentity.of(url)))
        let place = folderPath.isEmpty ? root.lastPathComponent : folder.lastPathComponent
        announceNow("New folder \(url.lastPathComponent) created in \(place). Editing name.")  // N08
    }

    // MARK: Move (section 5.2)

    /// V03: moves the row into `folder`. A folder outside the workspace is refused. A clash asks first (V04), and links
    /// to the item are named before the move (L01, L02).
    func moveRow(_ id: String?, to folder: URL) {
        guard let id, canChange(row: id), let node = SidebarMenuItem.node(withID: id, in: tree.nodes), let root else { return }
        let target = PathKey.of(folder), base = PathKey.of(root)
        guard PathKey.isInside(target, base) else {
            errorTitle = "Can\u{2019}t Move Here"
            errorMessage = "IYAL can only move items inside the workspace. Use Finder to move them out."
            return
        }
        if target == PathKey.of(node.url.deletingLastPathComponent()) { return }  // V05
        commitPendingEdit?()
        isChangingFiles = true
        fileTask = Task { [weak self] in
            let clash = await Task.detached(priority: .userInitiated) { () -> Bool in
                !((try? WorkspaceFileOperations().clashingNames(of: [node.url], in: folder, inside: root)) ?? []).isEmpty
            }.value
            self?.changeEnded()
            self?.continueMove(node, to: folder, clash: clash, keepBoth: false)
        }
    }

    private func continueMove(_ node: WorkspaceNode, to folder: URL, clash: Bool, keepBoth: Bool) {
        let place = root.map({ PathKey.of(folder) == PathKey.of($0) }) == true
            ? (root?.lastPathComponent ?? "") : folder.lastPathComponent
        if clash && !keepBoth {
            // V04, FILEOPS-CLASH-001: no Replace. Cancel is the default.
            presentFileSheet(
                title: "An item named \u{201C}\(node.name)\u{201D} already exists in \u{201C}\(place)\u{201D}.",
                text: "IYAL does not replace items. You can keep both.",
                buttons: [.init(title: "Cancel"), .init(title: "Keep Both")], cancelIndex: 0) { [weak self] index in
                    if index == 1 { self?.continueMove(node, to: folder, clash: clash, keepBoth: true) }
            }
            return
        }
        performMove(node, to: folder, keepBoth: keepBoth)
    }

    private func performMove(_ node: WorkspaceNode, to folder: URL, keepBoth: Bool) {
        guard let root, !isChangingFiles else { return }
        isChangingFiles = true
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()  // a save must not write to a path that is moving away (M1-22-F2, M1-24a)
            if !keepBoth, let self {
                // LINKS-UI: links to the item may be updated in the same step (UXC-FILEOPS-01 section 8). With Keep
                // Both the item gets another name, so links to the old name are left alone.
                let target = folder.appendingPathComponent(node.url.lastPathComponent)
                let moves = [LinkMove(from: self.relativePath(of: node.url), to: self.relativePath(of: target))]
                switch await self.linkUpdateStep(moves: moves, itemName: node.name, itemCount: 1, root: root) {
                case .cancel:
                    self.changeEnded()
                    return
                case .reported:
                    self.refresh()
                    self.changeEnded()
                    return
                case .failed(let error):
                    await self.finishMove(node, folder: folder, .failure(error), root: root)
                    return
                case .committed(let receipt):
                    await self.finishMove(node, folder: folder, .success(target), root: root, receipt: receipt)
                    return
                case .plain:
                    break
                }
            }
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.run(item: node.name) {
                    try WorkspaceFileOperations().move(node.url, into: folder, inside: root,
                                                       onClash: keepBoth ? .keepBoth : .refuse)
                }
            }.value
            await self?.finishMove(node, folder: folder, result, root: root)
        }
    }

    private func finishMove(_ node: WorkspaceNode, folder: URL, _ result: Result<URL, FileOperationError>,
                            root: URL, receipt: LinkRewriteReceipt? = nil) async {
        defer { changeEnded() }
        guard root == self.root else { return }
        refresh()
        switch result {
        case .failure(let error):
            showFileError(error)
        case .success(let moved):
            guard PathKey.of(moved) != PathKey.of(node.url) else { return }
            retarget(from: node.url, to: moved)
            fileHistory.record(FileEntry(kind: .moved, before: node.url, after: moved, isFolder: node.kind == .folder,
                                            identity: ItemIdentity.of(moved), receipt: receipt))
            var path = relativePath(of: folder)  // V06: the new parent is open and the moved row stays selected
            while !path.isEmpty {
                expandedFolders.insert(path)
                path = (path as NSString).deletingLastPathComponent
            }
            sidebarSelection = relativePath(of: moved)
            let place = relativePath(of: folder).isEmpty ? root.lastPathComponent : folder.lastPathComponent
            announceNow("Moved \(moved.lastPathComponent) to \(place).")
            if receipt != nil { checkOpenDocument() }  // L15
        }
    }

    // MARK: Move to Trash (section 5.3)

    /// M05: asks first (D02). The sheet names the links that point at the item (D03) and, for the open document with
    /// unsaved edits, says they will be lost (D04). Cancel is the default.
    func requestTrash(row id: String?) {
        guard let id, canChange(row: id), let node = SidebarMenuItem.node(withID: id, in: tree.nodes), let root else { return }
        commitPendingEdit?()
        isChangingFiles = true
        fileTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) { () -> (links: WorkspaceLinks.Result, count: Int) in
                (WorkspaceLinks.documents(linkingTo: [node.url], inside: root),
                 node.kind == .folder ? WorkspaceFileOperations.countItems(in: node.url) : 0)
            }.value
            self?.changeEnded()
            self?.showTrashSheet(node, links: scan.links, itemCount: scan.count, root: root)
        }
    }

    /// True when the open document is `node` or inside it.
    func openDocument(isIn node: WorkspaceNode) -> Bool {
        guard let path = selection.map({ PathKey.of($0.url) }) else { return false }
        return PathKey.isInside(path, PathKey.of(node.url))
    }

    private func showTrashSheet(_ node: WorkspaceNode, links: WorkspaceLinks.Result, itemCount: Int, root: URL) {
        guard root == self.root else { return }
        var lines = ["You can get it back from the Trash."]
        if node.kind == .folder && itemCount > 0 {
            lines = ["This folder and the \(itemCount >= 10_000 ? "many" : String(itemCount)) items inside it will be moved."]
                + lines
        }
        if let summary = WorkspaceLinks.summary(links) { lines.append(summary) }
        let affected = openDocument(isIn: node)
        if affected && isEdited { lines.append("It has unsaved changes. They will be lost.") }
        presentFileSheet(
            title: "Move \u{201C}\(node.name)\u{201D} to the Trash?", text: lines.joined(separator: "\n"),
            buttons: [.init(title: "Cancel"), .init(title: "Move to Trash", isDestructive: true)],
            cancelIndex: 0) { [weak self] index in
                if index == 1 { self?.performTrash(node, root: root) }
        }
    }

    private func performTrash(_ node: WorkspaceNode, root: URL) {
        guard root == self.root, !isChangingFiles else { return }
        let nearest = nearestRow(to: node.id)
        isChangingFiles = true
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()  // a save must not write to a path that is moving away (M1-22-F2, M1-24a)
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.run(item: node.name) { try WorkspaceFileOperations().trash(node.url, inside: root) }
            }.value
            self?.finishTrash(node, nearest: nearest, result, root: root)
        }
    }

    private func finishTrash(_ node: WorkspaceNode, nearest: String?, _ result: Result<URL, FileOperationError>,
                             root: URL) {
        defer { changeEnded() }
        guard root == self.root else { return }
        switch result {
        case .failure(let error):
            refresh()
            showFileError(error)
        case .success(let trashed):
            if openDocument(isIn: node) { closeDocument() }  // D04: a clean document closes; edits were confirmed lost
            WindowTabs.relayTrash(node.url, source: self)  // TABS-1 F02: clean tabs of this file close
            fileHistory.record(FileEntry(kind: .trashed, before: node.url, after: trashed, isFolder: node.kind == .folder,
                                            identity: ItemIdentity.of(trashed)))
            refresh()
            if let nearest { selectRow(nearest) }  // D05
            announceNow("Moved \(node.name) to the Trash.")
        }
    }

    /// D05: the next row in the same folder, else the previous one, else the parent folder row.
    func nearestRow(to id: String) -> String? {
        func search(_ list: [WorkspaceNode], parent: String?) -> (found: Bool, row: String?) {
            let rows = list.filter { $0.kind != .accessNeeded }
            if let index = rows.firstIndex(where: { $0.id == id }) {
                if index + 1 < rows.count { return (true, rows[index + 1].id) }
                if index > 0 { return (true, rows[index - 1].id) }
                return (true, parent)
            }
            for node in list {
                if let children = node.children {
                    let hit = search(children, parent: node.id)
                    if hit.found { return hit }
                }
            }
            return (false, nil)
        }
        return search(tree.nodes, parent: nil).row
    }

    // MARK: Undo and redo (M06, N06, U01, D06)

    var canUndoFileAction: Bool { fileHistory.canUndo && newFileStateAllows }
    var canRedoFileAction: Bool { fileHistory.canRedo && newFileStateAllows }

    func undoFileAction() { performHistory(undo: true) }
    func redoFileAction() { performHistory(undo: false) }

    private func performHistory(undo: Bool) {
        guard newFileStateAllows, let root,
              let entry = undo ? fileHistory.undoStack.last : fileHistory.redoStack.last else { return }
        guard !(undo ? fileHistory.undoBlocked : fileHistory.redoBlocked) else { return }
        // N06: the open file of a new item that was typed in is not "unedited". Trashing a document with edits by
        // undo or redo would lose them, so it is not offered either.
        let trashes = (undo && entry.kind == .created) || (!undo && entry.kind == .trashed)
        if trashes, let doc = selection.map({ PathKey.of($0.url) }) {
            if PathKey.isInside(doc, PathKey.of(entry.before)) && isEdited {
                if undo { fileHistory.undoBlocked = true } else { fileHistory.redoBlocked = true }
                return
            }
        }
        if undo, entry.receipt != nil { performLinkUndo(entry); return }
        commitPendingEdit?()
        isChangingFiles = true
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()  // a save must not write to a path that is moving away (M1-22-F2, M1-24a)
            let outcome = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.step(entry, undo: undo, root: root)
            }.value
            self?.finishHistory(entry, undo: undo, outcome, root: root)
        }
    }

    private func finishHistory(_ entry: FileEntry, undo: Bool, _ outcome: FileHistoryOutcome, root: URL) {
        defer { changeEnded() }
        guard root == self.root else { return }
        refresh()
        switch outcome {
        case .blocked:
            if undo { fileHistory.undoBlocked = true } else { fileHistory.redoBlocked = true }
        case .failed(let error):
            showFileError(error)
        case .done(let updated):
            switch (entry.kind, undo) {
            case (.renamed, true), (.moved, true): retarget(from: entry.after, to: entry.before)
            case (.renamed, false), (.moved, false): retarget(from: entry.before, to: entry.after)
            case (.created, true): if documentIsInside(entry.before) { closeDocument() }
            case (.trashed, false): if documentIsInside(entry.before) { closeDocument() }
            default: break
            }
            if undo { fileHistory.finishUndo(updated) } else { fileHistory.finishRedo(updated) }
            announceNow((undo ? "Undid " : "Redid ") + entry.actionName + ".")
        }
    }

    private func documentIsInside(_ url: URL) -> Bool {
        guard let path = selection.map({ PathKey.of($0.url) }) else { return false }
        return PathKey.isInside(path, PathKey.of(url))
    }

    /// One undo or redo step on disk. Any refusal that means "the place has changed" is `.blocked`: nothing is
    /// overwritten, nothing is asked (U01, D06).
    nonisolated static func step(_ entry: FileEntry, undo: Bool, root: URL) -> FileHistoryOutcome {
        let ops = WorkspaceFileOperations()
        var updated = entry
        // SHIP-12-F10: the item at the place must be the one that was recorded, not another with the same name.
        guard entry.identityHolds(undo: undo) else { return .blocked }
        do {
            switch (entry.kind, undo) {
            case (.created, true):
                guard WorkspaceFileOperations.isStillEmpty(entry.before) else { return .blocked }  // N06
                updated.after = try ops.trash(entry.before, inside: root)
            case (.created, false), (.trashed, true):
                _ = try ops.restore(entry.after, to: entry.before, inside: root)
            case (.trashed, false):
                updated.after = try ops.trash(entry.before, inside: root)
            case (.renamed, true):
                // U01: still at the new name, and not changed on disk since the rename.
                if let stamp = entry.stamp, FileStamp.of(entry.after) != stamp { return .blocked }
                _ = try ops.rename(entry.after, to: entry.before.lastPathComponent, inside: root, enforceNameRules: false)
            case (.renamed, false):
                _ = try ops.rename(entry.before, to: entry.after.lastPathComponent, inside: root, enforceNameRules: false)
            case (.moved, true):
                _ = try ops.move(entry.after, into: entry.before.deletingLastPathComponent(), inside: root,
                                 onClash: .refuse, finalName: entry.before.lastPathComponent)
            case (.moved, false):
                _ = try ops.move(entry.before, into: entry.after.deletingLastPathComponent(), inside: root,
                                 onClash: .refuse, finalName: entry.after.lastPathComponent)
            }
            // The item is now where the opposite step will look; read its identity again (it changes when a copy
            // across disks made a new item). When it cannot be read, the entry stays unverifiable and is blocked.
            updated.identity = ItemIdentity.of(updated.itemURL(undo: !undo))
            return .done(updated)
        } catch let error as FileOperationError {
            switch error {
            case .nameTaken, .itemMissing, .folderMissing, .linkOutsideWorkspace: return .blocked
            default: return .failed(error)
            }
        } catch {
            return .failed(.failed(item: entry.before.lastPathComponent, reason: error.localizedDescription))
        }
    }
}
