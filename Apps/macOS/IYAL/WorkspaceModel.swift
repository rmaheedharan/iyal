// UI state for the workspace shell. Logic lives in WorkspaceFiles. AC-WORK-002, AC-DOC-006; AC-WORK-003/004 partial.
// Folder tree (SHIP-04): FR-WS-002; UXC-SHELL-01-S03..S05, S22, S25. Listing runs off the main thread.
import Foundation
import Observation

@MainActor
@Observable
final class WorkspaceModel {
    private(set) var root: URL?
    /// Sidebar tree of the open folder.
    private(set) var tree = WorkspaceTree(nodes: [], rootUnreadable: false)
    /// True while the folder is being listed in the background.
    private(set) var isLoading = false
    /// Row selected in the sidebar (a folder or a file), by `WorkspaceNode.id`.
    private(set) var sidebarSelection: String?
    /// File shown in the content area. Selecting a folder does not change it (UXC-SHELL-01-S22).
    private(set) var selection: WorkspaceFile?
    /// The task listing the folder; tests await it.
    private(set) var loadTask: Task<Void, Never>?
    private var loadGeneration = 0
    var text: String = ""
    private var savedText: String = ""
    var errorMessage: String?
    private var scopedRoot: URL?
    private var previousAccessGranted = false

    /// Markdown files in tree order.
    var files: [WorkspaceFile] { tree.allFiles.filter(\.isMarkdown).compactMap(\.file) }

    /// The selected file can be shown and edited as text.
    var selectionIsMarkdown: Bool {
        guard let selection else { return false }
        return WorkspaceFiles.markdownExtensions.contains(selection.url.pathExtension.lowercased())
    }

    var isEdited: Bool { selection != nil && text != savedText }

    var windowTitle: String {
        let name = selection?.relativePath ?? root?.lastPathComponent ?? "IYAL"
        return isEdited ? "\(name) \u{2014} Edited" : name
    }

    func open(folder: URL) {
        if isEdited {
            errorMessage = "Save (\u{2318}S) before opening another folder."
            return
        }
        if let previous = scopedRoot, previousAccessGranted { previous.stopAccessingSecurityScopedResource() }
        previousAccessGranted = folder.startAccessingSecurityScopedResource()
        scopedRoot = folder
        root = folder
        selection = nil
        sidebarSelection = nil
        text = ""
        savedText = ""
        reload()
    }

    /// Lists the open folder on a background thread and publishes the result on the main actor.
    /// A newer request wins: results of an older one are dropped.
    func reload() {
        guard let folder = root else { return }
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        tree = WorkspaceTree(nodes: [], rootUnreadable: false)
        loadTask = Task { [weak self] in
            let listed = await Task.detached(priority: .userInitiated) {
                WorkspaceFiles.listTree(in: folder)
            }.value
            guard let self, generation == self.loadGeneration else { return }
            self.tree = listed
            self.isLoading = false
        }
    }

    /// Sidebar row selection. Folders only select (S22); files open in the content area.
    func selectRow(_ id: String?) {
        guard let id else { return }
        guard let node = findNode(id, in: tree.nodes) else { return }
        switch node.kind {
        case .accessNeeded:
            return
        case .folder:
            sidebarSelection = id
        case .file:
            select(node.file)
            if selection == node.file { sidebarSelection = id }
        }
    }

    private func findNode(_ id: String, in list: [WorkspaceNode]) -> WorkspaceNode? {
        for n in list {
            if n.id == id { return n }
            if let c = n.children, let hit = findNode(id, in: c) { return hit }
        }
        return nil
    }

    func select(_ file: WorkspaceFile?) {
        guard file != selection else { return }
        if isEdited {
            errorMessage = "Save (\u{2318}S) before opening another file."
            return
        }
        guard let file else { selection = nil; text = ""; savedText = ""; return }
        guard WorkspaceFiles.markdownExtensions.contains(file.url.pathExtension.lowercased()) else {
            // Shown normally, opens to a placeholder (UXC-SHELL-01-S06); never read or written.
            selection = file
            text = ""
            savedText = ""
            return
        }
        do {
            let loaded = try WorkspaceFiles.read(file.url)
            selection = file
            sidebarSelection = file.relativePath
            text = loaded
            savedText = loaded
        } catch {
            errorMessage = "Could not open \(file.relativePath): \(error.localizedDescription)"
        }
    }

    func save() {
        guard let file = selection, selectionIsMarkdown, isEdited else { return }
        do {
            try WorkspaceFiles.save(text, to: file.url)
            savedText = text
        } catch {
            errorMessage = "Could not save \(file.relativePath): \(error.localizedDescription)"
        }
    }

    /// Result used by the quit guard. Returns true when it is safe to proceed (saved or nothing to save).
    func saveForQuit() -> Bool {
        save()
        return !isEdited
    }
}
