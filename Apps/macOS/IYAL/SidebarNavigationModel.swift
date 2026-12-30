// SIDEBAR-NAV-1 (FR-WS-002, AC-WORK-010, AC-WORK-011, AC-UX-001): View > Reveal Current Document in Sidebar and Collapse
// All Folders, and the open folders kept per workspace. The list lives in the app's own storage
// (Application Support/<bundle id>/OpenFolders.json), never inside a workspace. A file that cannot be read is replaced
// by a new list on the next change; a file from a newer version is never written over.
import Foundation

@MainActor
final class OpenFoldersStore {
    static let fileName = "OpenFolders.json"

    static let shared: OpenFoldersStore? = {
        guard let dir = try? WorkspaceBookmarkStore.appStorageDirectory() else { return nil }
        return OpenFoldersStore(directory: dir)
    }()

    let fileURL: URL
    private var library: OpenFoldersLibrary
    private var writable: Bool

    init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: fileURL) {
            library = OpenFoldersLibrary.decoded(from: data)
            writable = !OpenFoldersLibrary.isNewer(data)
        } else {
            library = OpenFoldersLibrary()
            writable = true
        }
    }

    static func key(for folder: URL) -> String { folder.resolvingSymlinksInPath().standardizedFileURL.path }

    func folders(for folder: URL) -> [String] { library.folders(for: Self.key(for: folder)) }

    /// Keeps the open folders of `folder`. Writes only when something changed. A failed save is silent: it is a convenience.
    func save(_ paths: Set<String>, for folder: URL) {
        let key = Self.key(for: folder)
        guard Set(library.folders(for: key)) != paths else { return }
        library.set(paths, for: key)
        guard writable else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try library.encoded().write(to: fileURL, options: [.atomic])
        } catch {}
    }
}

extension Notification.Name {
    /// Posted (object: the model) when the sidebar should scroll the open document's row into view.
    static let iyalRevealInSidebar = Notification.Name("IYAL.revealInSidebar")
}

extension WorkspaceModel {
    /// The paths of every folder row of the listing.
    var folderPaths: Set<String> {
        var result = Set<String>()
        func walk(_ nodes: [WorkspaceNode]) {
            for node in nodes where node.kind == .folder {
                result.insert(node.relativePath)
                walk(node.children ?? [])
            }
        }
        walk(tree.nodes)
        return result
    }

    var canRevealInSidebar: Bool { root != nil && selection != nil }

    /// View > Reveal Current Document in Sidebar: opens the folders above the open document and scrolls to its row.
    func revealCurrentDocumentInSidebar() {
        guard let path = selection?.relativePath else { return }
        let rows = folderPaths.union(files.map(\.relativePath))
        guard let opened = SidebarNavigation.revealed(path, opening: expandedFolders, exists: { rows.contains($0) }) else { return }
        if opened != expandedFolders { expandedFolders = opened }
        NotificationCenter.default.post(name: .iyalRevealInSidebar, object: self)
    }

    /// View > Collapse All Folders.
    func collapseAllFolders() {
        if !expandedFolders.isEmpty { expandedFolders = [] }
    }

    /// Opens the folders that were open the last time this workspace was shown, those that still exist.
    func restoreOpenFolders() {
        guard let root, let saved = OpenFoldersStore.shared?.folders(for: root), !saved.isEmpty else { return }
        let existing = folderPaths
        let open = SidebarNavigation.restored(saved) { existing.contains($0) }
        if !open.isEmpty { expandedFolders = expandedFolders.union(open) }
    }

    func rememberOpenFolders() {
        guard let root, !isLoading else { return }  // a folder that is being listed again must not erase the memory
        OpenFoldersStore.shared?.save(expandedFolders.intersection(folderPaths), for: root)
    }
}
