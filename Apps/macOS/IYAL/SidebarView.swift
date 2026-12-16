// Sidebar folder tree (SHIP-04). FR-WS-002, AC-WORK-002; UXC-SHELL-01 section 5:
// S01 (name and icon), S03..S05 (system source-list selection and focus), S06 (no disabled rows),
// S08 (unreadable folder), S10 (names as the file system gives them), S25 with P13/P14/P15 (never a blank list).
// Context menu (SHIP-09): S23 (Reveal in Finder, Copy Path, Copy Relative Path, Open with Default Application),
// S12 (no rename/delete/new stubs).
import AppKit
import SwiftUI

struct SidebarView: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        // Redraw when a file pick is held or cancelled, so the edited file stays selected (UXC-EDIT-01-L01).
        let _ = model.sidebarRevision
        List(selection: Binding(get: { model.sidebarSelection }, set: { model.selectRow($0) })) {
            if let root = model.root, !model.isLoading, !model.tree.rootUnreadable, !model.tree.nodes.isEmpty {
                Section {
                    OutlineGroup(model.tree.nodes, children: \.children) { node in
                        SidebarRow(node: node)
                    }
                } header: {
                    Text(root.lastPathComponent)
                } footer: {
                    if model.files.isEmpty {
                        // UXC-SHELL-01-P14: entries exist, none is Markdown.
                        Text("No Markdown documents here.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            // UXC-SHELL-01-S23. Right-click and Control-click; an empty set means the blank sidebar area.
            // Acts on the clicked row, not the selection, and does not change the selection (system behaviour).
            SidebarContextMenu(model: model, ids: ids)
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 400)
        .overlay { emptyState }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.root == nil, let missing = model.missingFolder {
            // UXC-SHELL-01-P17..P19 (SHIP-07): the last known name; the content area offers Locate Folder.
            ContentUnavailableView("Folder Not Found", systemImage: "questionmark.folder",
                                   description: Text(missing.name))
        } else if model.root == nil {
            ContentUnavailableView("No Folder Open", systemImage: "folder",
                                   description: Text("Choose File > Open Folder\u{2026} (\u{2318}O)."))
        } else if model.isLoading {
            ProgressView().controlSize(.small)
                .accessibilityLabel("Loading folder")
        } else if model.tree.rootUnreadable {
            // UXC-SHELL-01-P15.
            ContentUnavailableView {
                Label("IYAL Can\u{2019}t Access This Folder", systemImage: "exclamationmark.triangle")
            } description: {
                Text("macOS did not allow access. Choose the folder again, or allow access in System Settings > Privacy & Security > Files and Folders.")
            } actions: {
                Button("Choose Folder Again\u{2026}") { presentOpenFolderPanel(for: model) }
                    .keyboardShortcut(.defaultAction)
                Button("Open Privacy Settings") { openPrivacySettings() }
            }
        } else if model.tree.nodes.isEmpty {
            // UXC-SHELL-01-P13.
            ContentUnavailableView("No Files", systemImage: "folder",
                                   description: Text("This folder is empty."))
        }
    }

    private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct SidebarRow: View {
    let node: WorkspaceNode

    var body: some View {
        switch node.kind {
        case .accessNeeded:
            // UXC-SHELL-01-S08: single non-selectable child row.
            Label("Access Needed", systemImage: "lock")
                .foregroundStyle(.secondary)
                .selectionDisabled()
        case .folder where node.isUnreadable:
            Label(node.name, systemImage: "exclamationmark.triangle")
                .help(node.relativePath)
                .accessibilityLabel("\(node.name), can\u{2019}t be read")
        case .folder:
            Label(node.name, systemImage: "folder")
                .help(node.relativePath)
        case .file:
            Label(node.name, systemImage: Self.symbol(for: node))
                .help(node.relativePath)
        }
    }

    static func symbol(for node: WorkspaceNode) -> String {
        if node.isMarkdown { return "doc.text" }
        switch node.url.pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "heic", "tiff", "webp", "svg": return "photo"
        default: return "doc"
        }
    }
}

/// Items of the sidebar context menu (UXC-SHELL-01-S23). No rename/delete/new items in this slice (S12).
enum SidebarMenuItem: Equatable {
    case openWithDefaultApplication
    case revealInFinder
    case copyPath
    case copyRelativePath
    case revealWorkspaceInFinder

    var title: String {
        switch self {
        case .openWithDefaultApplication: return "Open with Default Application"
        case .revealInFinder: return "Reveal in Finder"
        case .copyPath: return "Copy Path"
        case .copyRelativePath: return "Copy Relative Path"
        case .revealWorkspaceInFinder: return "Reveal Workspace in Finder"
        }
    }

    /// Menu for a clicked row; `nil` means the blank sidebar area. Open comes first, as in Finder.
    static func items(for node: WorkspaceNode?, hasWorkspace: Bool) -> [SidebarMenuItem] {
        guard let node else { return hasWorkspace ? [.revealWorkspaceInFinder] : [] }
        switch node.kind {
        case .accessNeeded: return []
        case .folder: return [.revealInFinder, .copyPath, .copyRelativePath]
        case .file: return [.openWithDefaultApplication, .revealInFinder, .copyPath, .copyRelativePath]
        }
    }

    /// Row with `id` anywhere in the tree (read-only lookup; the model is not changed).
    static func node(withID id: String, in list: [WorkspaceNode]) -> WorkspaceNode? {
        for n in list {
            if n.id == id { return n }
            if let c = n.children, let hit = node(withID: id, in: c) { return hit }
        }
        return nil
    }

    /// Puts `text` on `pasteboard` as plain text: the full POSIX path or the workspace-relative path, unquoted,
    /// like Finder's Copy as Pathname. Only the pasteboard is written; nothing in the workspace.
    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// Context menu content for the clicked sidebar row or the blank area (UXC-SHELL-01-S23).
struct SidebarContextMenu: View {
    let model: WorkspaceModel
    let ids: Set<String>

    var body: some View {
        let node = ids.first.flatMap { SidebarMenuItem.node(withID: $0, in: model.tree.nodes) }
        // A clicked id that is no longer in the tree (it changed on disk) shows no menu.
        if ids.isEmpty || node != nil {
            ForEach(Array(SidebarMenuItem.items(for: node, hasWorkspace: model.root != nil).enumerated()),
                    id: \.offset) { index, item in
                if index > 0, item == .revealInFinder { Divider() }
                Button(item.title) { perform(item, on: node) }
            }
        }
    }

    private func perform(_ item: SidebarMenuItem, on node: WorkspaceNode?) {
        switch item {
        case .openWithDefaultApplication:
            if let node { NSWorkspace.shared.open(node.url) }
        case .revealInFinder:
            if let node { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
        case .copyPath:
            if let node { SidebarMenuItem.copy(node.url.path) }
        case .copyRelativePath:
            if let node { SidebarMenuItem.copy(node.relativePath) }
        case .revealWorkspaceInFinder:
            if let root = model.root { NSWorkspace.shared.activateFileViewerSelecting([root]) }
        }
    }
}
