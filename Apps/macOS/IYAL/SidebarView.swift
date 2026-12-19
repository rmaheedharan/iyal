// Sidebar folder tree (SHIP-04). FR-WS-002, AC-WORK-002; UXC-SHELL-01 section 5:
// S01 (name and icon), S03..S05 (system source-list selection and focus), S06 (no disabled rows),
// S08 (unreadable folder), S10 (names as the file system gives them), S25 with P13/P14/P15 (never a blank list).
// Context menu (SHIP-09): S23 (Reveal in Finder, Copy Path, Copy Relative Path, Open with Default Application),
// S12 (no rename/delete stubs).
// New Markdown file (SHIP-11 part b): UXC-FILEOPS-01 M01 (context menus), T02 (folders open by the model), section 4
// steps 3 to 6 (inline name field), N03, N04, NR01..NR07, A01, A04, A07. FR-WS-003, AC-WORK-007.
import AppKit
import SwiftUI

struct SidebarView: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        // Redraw when a file pick is held or cancelled, so the edited file stays selected (UXC-EDIT-01-L01).
        let _ = model.sidebarRevision
        ScrollViewReader { proxy in
            List(selection: Binding(get: { model.sidebarSelection }, set: { model.selectRow($0) })) {
                if let root = model.root, !model.isLoading, !model.tree.rootUnreadable, !model.tree.nodes.isEmpty {
                    Section {
                        SidebarRows(nodes: model.tree.nodes, model: model)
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
            .onChange(of: model.naming) { _, naming in
                // UXC-FILEOPS-01-T02: the new row scrolls into view.
                if let naming { proxy.scrollTo(naming.id) }
            }
            .onChange(of: model.documentFocusRequest) { focusDocumentText() }
        }
    }

    /// UXC-FILEOPS-01-A01: when a new file's name step ends, keyboard focus moves to the document text.
    private func focusDocumentText() {
        let model = model
        DispatchQueue.main.async {
            guard model.selectionIsMarkdown, let window = NSApp.keyWindow, let content = window.contentView,
                  let text = Self.documentTextView(in: content) else { return }
            window.makeFirstResponder(text)
        }
    }

    /// The window's editable document text view (not a field editor).
    static func documentTextView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView, text.isEditable, !text.isFieldEditor { return text }
        for child in view.subviews {
            if let hit = documentTextView(in: child) { return hit }
        }
        return nil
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

/// Rows of the folder tree. Folder rows open and close with the model's `expandedFolders`, so live updates keep
/// them and a new file's folder can be opened (UXC-FILEOPS-01-T02). Each row is tagged with its id for selection.
struct SidebarRows: View {
    let nodes: [WorkspaceNode]
    let model: WorkspaceModel

    var body: some View {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: Binding(
                    get: { model.expandedFolders.contains(node.id) },
                    set: { open in
                        if open {
                            _ = model.expandedFolders.insert(node.id)
                        } else {
                            _ = model.expandedFolders.remove(node.id)
                        }
                    })) {
                    SidebarRows(nodes: children, model: model)
                } label: {
                    SidebarRow(node: node, model: model).tag(node.id)
                }
            } else {
                SidebarRow(node: node, model: model).tag(node.id)
            }
        }
    }
}

struct SidebarRow: View {
    let node: WorkspaceNode
    var model: WorkspaceModel?

    var body: some View {
        if let model, model.naming?.id == node.id {
            SidebarNameField(model: model)
        } else {
            label
        }
    }

    @ViewBuilder
    private var label: some View {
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

/// The inline name field of a new file (UXC-FILEOPS-01 section 4, steps 3 to 5). Return commits, Esc keeps the
/// default name, a click elsewhere commits. The messages under the field follow section 6.
struct SidebarNameField: View {
    @Bindable var model: WorkspaceModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label {
                TextField("Name", text: $model.nameDraft)
                    .focused($focused)
                    .onSubmit { if !model.commitName(fieldHasFocus: true) { focused = true } }
                    .onExitCommand { model.cancelNaming() }
                    .accessibilityLabel("Name")  // A04
                    .accessibilityHint("Press Return to save the name, Escape to keep the default name.")
            } icon: {
                Image(systemName: "doc.text")
            }
            // A07: each message carries a symbol, so colour is never the only signal.
            if let error = model.nameError {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
            } else if let warning = model.nameWarning {
                Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.yellow)
            }
            if let note = model.extensionNote {
                Label(note, systemImage: "info.circle").foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .onAppear { focused = true }
        .onChange(of: focused) { _, hasFocus in
            if hasFocus {
                selectNameStem()
            } else {
                _ = model.commitName(fieldHasFocus: false)
            }
        }
    }

    /// Step 3: only the part before ".md" is selected, so typing replaces the name and keeps the extension.
    private func selectNameStem() {
        let name = model.nameDraft
        let stem = (name as NSString).deletingPathExtension as NSString
        DispatchQueue.main.async {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor,
                  editor.string == name else { return }
            editor.setSelectedRange(NSRange(location: 0, length: stem.length))
        }
    }
}

/// Items of the sidebar context menu: New Markdown File first (UXC-FILEOPS-01 section 3), then UXC-SHELL-01-S23.
/// Rename and Move to Trash come with SHIP-12.
enum SidebarMenuItem: Equatable {
    case newMarkdownFile
    case openWithDefaultApplication
    case revealInFinder
    case copyPath
    case copyRelativePath
    case revealWorkspaceInFinder

    var title: String {
        switch self {
        case .newMarkdownFile: return "New Markdown File"
        case .openWithDefaultApplication: return "Open with Default Application"
        case .revealInFinder: return "Reveal in Finder"
        case .copyPath: return "Copy Path"
        case .copyRelativePath: return "Copy Relative Path"
        case .revealWorkspaceInFinder: return "Reveal Workspace in Finder"
        }
    }

    /// Menu for a clicked row; `nil` means the blank sidebar area. New comes first, then Open, as in Finder.
    static func items(for node: WorkspaceNode?, hasWorkspace: Bool) -> [SidebarMenuItem] {
        guard let node else { return hasWorkspace ? [.newMarkdownFile, .revealWorkspaceInFinder] : [] }
        switch node.kind {
        case .accessNeeded: return []
        case .folder: return [.newMarkdownFile, .revealInFinder, .copyPath, .copyRelativePath]
        case .file: return [.newMarkdownFile, .openWithDefaultApplication, .revealInFinder, .copyPath, .copyRelativePath]
        }
    }

    /// A separator goes after New, and between Open and the Finder items.
    static func hasDivider(before index: Int, in items: [SidebarMenuItem]) -> Bool {
        index > 0 && (items[index - 1] == .newMarkdownFile || items[index] == .revealInFinder)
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
            let items = SidebarMenuItem.items(for: node, hasWorkspace: model.root != nil)
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if SidebarMenuItem.hasDivider(before: index, in: items) { Divider() }
                if item == .newMarkdownFile {
                    // UXC-FILEOPS-01-N05: disabled, with a tooltip, when the clicked folder can't be changed.
                    let writable = canCreate(for: node)
                    Button(item.title) { perform(item, on: node) }
                        .disabled(!model.newFileStateAllows || !writable)
                        .help(writable ? "" : WorkspaceModel.folderCannotChangeHelp)
                } else {
                    Button(item.title) { perform(item, on: node) }
                }
            }
        }
    }

    /// One access check when the menu opens, for the folder New would use (T01, N05).
    private func canCreate(for node: WorkspaceNode?) -> Bool {
        guard let root = model.root, let folder = model.newFileTarget(forRow: node?.id)?.url else { return false }
        return WorkspaceFileOperations.canCreateItems(in: folder, inside: root)
    }

    private func perform(_ item: SidebarMenuItem, on node: WorkspaceNode?) {
        switch item {
        case .newMarkdownFile:
            model.newMarkdownFile(forRow: node?.id)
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
