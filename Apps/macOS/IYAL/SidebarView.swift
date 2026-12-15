// Sidebar folder tree (SHIP-04). FR-WS-002, AC-WORK-002; UXC-SHELL-01 section 5:
// S01 (name and icon), S03..S05 (system source-list selection and focus), S06 (no disabled rows),
// S08 (unreadable folder), S10 (names as the file system gives them), S25 with P13/P14/P15 (never a blank list).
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
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 400)
        .overlay { emptyState }
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.root == nil {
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
