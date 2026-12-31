// R5-08 Duplicate file: the sidebar action. FR-WS-003, AC-WORK-007..009. The copy is made off the main thread, the sidebar
// lists the folder again, and the copy opens. One undo removes it (the same undo as a new file).
import Foundation

extension WorkspaceModel {
    /// File > Duplicate: the selected row is a file that can be changed.
    var canDuplicate: Bool {
        guard canChange(row: sidebarSelection), let id = sidebarSelection,
              let node = SidebarMenuItem.node(withID: id, in: tree.nodes) else { return false }
        return node.kind == .file
    }

    func duplicateRow(_ id: String?) {
        guard let id, canChange(row: id), !isChangingFiles, let root,
              let node = SidebarMenuItem.node(withID: id, in: tree.nodes), node.kind == .file else { return }
        commitPendingEdit?()
        isChangingFiles = true
        let source = node.url
        let unsaved = isEdited && selection?.relativePath == id  // the copy has the saved text only
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.run(item: source.lastPathComponent) {
                    try WorkspaceFileOperations().duplicate(source, inside: root)
                }
            }.value
            await self?.finishDuplicate(result, sourcePath: id, root: root, unsaved: unsaved)
        }
    }

    private func finishDuplicate(_ result: Result<URL, FileOperationError>, sourcePath: String, root: URL, unsaved: Bool) async {
        defer { changeEnded() }
        guard root == self.root else { return }
        refresh()  // on failure too: the sidebar matches the disk
        guard case .success(let url) = result else {
            if case .failure(let error) = result { showFileError(error) }
            return
        }
        await loadTask?.value
        guard root == self.root else { return }
        let folderPath = (sourcePath as NSString).deletingLastPathComponent
        let id = folderPath.isEmpty ? url.lastPathComponent : folderPath + "/" + url.lastPathComponent
        var path = folderPath
        while !path.isEmpty {
            expandedFolders.insert(path)
            path = (path as NSString).deletingLastPathComponent
        }
        select(WorkspaceFile(relativePath: id, url: url))  // the copy opens
        guard selection?.url == url else { return }
        fileHistory.record(FileEntry(kind: .created, before: url, after: url, isFolder: false, identity: ItemIdentity.of(url)))
        announceNow("Duplicated as \(url.lastPathComponent)." + (unsaved ? " Changes not saved yet are not in the copy." : ""))
    }
}
