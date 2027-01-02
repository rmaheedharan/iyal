// Sidebar folder tree (SHIP-04). FR-WS-002, AC-WORK-002; UXC-SHELL-01 section 5:
// S01 (name and icon), S03..S05 (system source-list selection and focus), S06 (no disabled rows),
// S08 (unreadable folder), S10 (names as the file system gives them), S25 with P13/P14/P15 (never a blank list).
// Context menu (SHIP-09): S23 (Reveal in Finder, Copy Path, Copy Relative Path, Open with Default Application),
// S12 (no rename/delete stubs; they come with SHIP-12 below).
// File operations (SHIP-12): UXC-FILEOPS-01 M02..M05 (New Folder, Rename, Move To..., Move to Trash in the row menu),
// R01 (the inline field for Rename), T05 (items disabled when they cannot apply), K14 (Return renames).
// New Markdown file (SHIP-11 part b): UXC-FILEOPS-01 M01 (context menus), T02 (folders open by the model), section 4
// steps 3 to 6 (inline name field), N03, N04, NR01..NR07, A01, A04, A07. FR-WS-003, AC-WORK-007.
import AppKit
import MarkdownParser
import SwiftUI

struct SidebarView: View {
    @Bindable var model: WorkspaceModel
    /// R5-12: View > Sort By. An app setting, kept in the app's own preferences, never in the folder.
    @AppStorage(SidebarSortKey.storageKey) private var sortSetting = SidebarSortKey.default.rawValue
    /// R5-11: the filter field at the top. Cmd+Opt+F focuses it; Escape clears it.
    @FocusState private var filterFocused: Bool

    /// The rows to show: sorted (R5-12), then reduced to the matches while a filter is typed (R5-11).
    private var shownNodes: [WorkspaceNode] {
        model.tree.nodes.sortedForSidebar(SidebarSortKey(stored: sortSetting)).filtered(by: model.sidebarFilter)
    }

    var body: some View {
        // Redraw when a file pick is held or cancelled, so the edited file stays selected (UXC-EDIT-01-L01).
        let _ = model.sidebarRevision
        ScrollViewReader { proxy in
            List(selection: Binding(get: { model.sidebarSelection }, set: { model.selectRow($0) })) {
                if let root = model.root, !model.isLoading, !model.tree.rootUnreadable, !model.tree.nodes.isEmpty {
                    Section {
                        SidebarRows(nodes: shownNodes, model: model, openAll: model.isFilteringSidebar)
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
            .focusedValue(\.sidebarFocused, true)  // File > Move to Trash (Cmd+Delete) works only here, not in the text
            .onKeyPress(.return) {
                // UXC-FILEOPS-01-M03: Return renames the selected row, as in Finder (amends UXC-SHELL-01 K14).
                guard model.naming == nil, model.canChange(row: model.sidebarSelection) else { return .ignored }
                model.renameRow(model.sidebarSelection)
                return .handled
            }
            .onKeyPress(characters: CharacterSet(charactersIn: "zZ"), phases: .down) { press in
                // UXC-FILEOPS-01-M06: Cmd+Z and Shift+Cmd+Z in the sidebar undo and redo the last file action.
                guard press.modifiers.contains(.command), model.naming == nil else { return .ignored }
                if press.modifiers.contains(.shift) {
                    guard model.canRedoFileAction else { return .ignored }
                    model.redoFileAction()
                } else {
                    guard model.canUndoFileAction else { return .ignored }
                    model.undoFileAction()
                }
                return .handled
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 400)
            .overlay { emptyState }
            .safeAreaInset(edge: .top, spacing: 0) { filterField }
            .onChange(of: model.sidebarFilterFocusRequest) { filterFocused = true }
            .onChange(of: sortSetting) { _, stored in model.sidebarSortChanged(to: SidebarSortKey(stored: stored)) }
            .onChange(of: model.naming) { _, naming in
                // UXC-FILEOPS-01-T02: the new row scrolls into view.
                if let naming { proxy.scrollTo(naming.id) }
            }
            .onChange(of: model.documentFocusRequest) { focusDocumentText() }
            .onChange(of: model.revealRequest) {
                // R5-09: the folders above the file are open now; scroll after they have been drawn.
                guard let id = model.sidebarSelection else { return }
                DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) }
            }
            // SIDEBAR-NAV-1: View > Reveal Current Document in Sidebar scrolls the row into view once the folders are open.
            .onReceive(NotificationCenter.default.publisher(for: .iyalRevealInSidebar, object: model)) { _ in
                DispatchQueue.main.async {
                    if let id = model.selection?.relativePath { proxy.scrollTo(id, anchor: .center) }
                }
            }
            // SIDEBAR-NAV-1: the open folders come back with the listing, and are kept when they change.
            .onChange(of: model.tree, initial: true) { old, new in
                if (old.nodes.isEmpty || model.expandedFolders.isEmpty) && !new.nodes.isEmpty { model.restoreOpenFolders() }
            }
            .onChange(of: model.expandedFolders) { model.rememberOpenFolders() }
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
        } else if model.isFilteringSidebar, shownNodes.isEmpty {
            ContentUnavailableView.search(text: model.sidebarFilter)  // R5-11: no match
        } else if model.tree.nodes.isEmpty {
            // UXC-SHELL-01-P13.
            ContentUnavailableView("No Files", systemImage: "folder",
                                   description: Text("This folder is empty."))
        }
    }

    /// R5-11: no change to the folder; only the rows on screen. Folders that hold a match stay open while it is typed.
    @ViewBuilder
    private var filterField: some View {
        if model.root != nil, !model.tree.rootUnreadable, !model.tree.nodes.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Filter", text: $model.sidebarFilter)
                    .textFieldStyle(.plain)
                    .focused($filterFocused)
                    .accessibilityLabel("Filter files by name")
                    .onKeyPress(.escape) {
                        guard !model.sidebarFilter.isEmpty else { return .ignored }
                        model.sidebarFilter = ""
                        return .handled
                    }
                if model.isFilteringSidebar {
                    Button { model.sidebarFilter = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear filter")
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }

    private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension FocusedValues {
    /// True while the sidebar list has keyboard focus. Cmd+Delete moves a row to the Trash only then.
    @Entry var sidebarFocused: Bool?
}

/// UXC-FILEOPS-01-V03: Move To... opens the system folder panel, starting in the item's folder. A folder outside the
/// workspace is refused by the model with the message of V03.
@MainActor
func presentMovePanel(for model: WorkspaceModel, row id: String?) {
    guard let id, model.canChange(row: id), let node = SidebarMenuItem.node(withID: id, in: model.tree.nodes) else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "Move"
    panel.message = "Choose a folder in the workspace to move \u{201C}\(node.name)\u{201D} to"
    panel.directoryURL = node.url.deletingLastPathComponent()
    if panel.runModal() == .OK, let url = panel.url {
        model.moveRow(id, to: url)
    }
}

/// Rows of the folder tree. Folder rows open and close with the model's `expandedFolders`, so live updates keep
/// them and a new file's folder can be opened (UXC-FILEOPS-01-T02). Each row is tagged with its id for selection.
struct SidebarRows: View {
    let nodes: [WorkspaceNode]
    let model: WorkspaceModel
    /// R5-11: while a filter is typed, every folder that is shown is open (it holds a match).
    var openAll = false

    var body: some View {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: Binding(
                    get: { openAll || model.expandedFolders.contains(node.id) },
                    set: { open in
                        if open {
                            _ = model.expandedFolders.insert(node.id)
                        } else {
                            _ = model.expandedFolders.remove(node.id)
                        }
                    })) {
                    SidebarRows(nodes: children, model: model, openAll: openAll)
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
                .accessibilityLabel(AccessibilityText.sidebarRow(name: node.name, kind: .folder, isOpen: model?.expandedFolders.contains(node.id) == true,
                                                                 isUnreadable: true))
        case .folder:
            HStack(spacing: 4) {
                Label(node.name, systemImage: "folder")
                Spacer(minLength: 0)
                if model?.gitMarks.folderHasChanges(node.relativePath) == true {
                    Circle().fill(.secondary).frame(width: 6, height: 6)
                }
            }
            .help(node.relativePath)
            // A11Y-1: one label in full words; the dot is never the only signal. The plain name stays the identifier and the row stays a
            // static text, so the UI tests (which look the row up by its name) and other tools can still find it.
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(node.name)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(AccessibilityText.sidebarRow(
                name: node.name, kind: .folder, isOpen: model?.expandedFolders.contains(node.id) == true,
                folderHasChanges: model?.gitMarks.folderHasChanges(node.relativePath) == true))
        case .file:
            HStack(spacing: 4) {
                Label(node.name, systemImage: Self.symbol(for: node))
                Spacer(minLength: 0)
                if let mark = model?.gitMarks.mark(forFile: node.relativePath) {
                    Text(String(mark.rawValue))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .help(mark.help)
                }
            }
            .help(node.relativePath)
            // A11Y-1: name, kind, what the Git mark means, and unsaved changes, in full words. The plain name stays the identifier and the row
            // stays a static text, so the UI tests (which look the row up by its name) and other tools can still find it.
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(node.name)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(AccessibilityText.sidebarRow(
                name: node.name, kind: .file, mark: model?.gitMarks.mark(forFile: node.relativePath),
                isEdited: model?.isEdited == true && model?.selection?.relativePath == node.relativePath))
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
                    .accessibilityHint(model.naming?.kind == .newFile || model.naming?.kind == .newFolder
                                       ? "Press Return to save the name, Escape to keep the default name."
                                       : "Press Return to save the name, Escape to keep the old name.")
            } icon: {
                Image(systemName: (model.naming?.kind == .newFolder || model.naming?.kind == .renameFolder)
                      ? "folder" : "doc.text")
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
        // A folder's whole name is selected; a file's name without its extension (R01).
        let isFolder = model.naming?.kind == .newFolder || model.naming?.kind == .renameFolder
        let stem = (isFolder ? name : (name as NSString).deletingPathExtension) as NSString
        DispatchQueue.main.async {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isFieldEditor,
                  editor.string == name else { return }
            editor.setSelectedRange(NSRange(location: 0, length: stem.length))
        }
    }
}

/// Items of the sidebar context menu: New Markdown File first (UXC-FILEOPS-01 section 3), then UXC-SHELL-01-S23.
/// Then Rename and Move To... (SHIP-12), and Move to Trash last (section 3).
enum SidebarMenuItem: Equatable {
    case newMarkdownFile
    case newFolder
    case rename
    case moveTo
    case moveToTrash
    case findInFolder
    case openInNewTab
    case openWithDefaultApplication
    case revealInFinder
    case copyPath
    case copyRelativePath
    case revealWorkspaceInFinder

    var title: String {
        switch self {
        case .newMarkdownFile: return "New Markdown File"
        case .newFolder: return "New Folder"
        case .rename: return "Rename"
        case .moveTo: return "Move To\u{2026}"
        case .moveToTrash: return "Move to Trash"
        case .findInFolder: return "Find in Folder\u{2026}"
        case .openInNewTab: return "Open in New Tab"
        case .openWithDefaultApplication: return "Open with Default Application"
        case .revealInFinder: return "Reveal in Finder"
        case .copyPath: return "Copy Path"
        case .copyRelativePath: return "Copy Relative Path"
        case .revealWorkspaceInFinder: return "Reveal Workspace in Finder"
        }
    }

    /// Menu for a clicked row; `nil` means the blank sidebar area. New comes first, then Open, as in Finder.
    static func items(for node: WorkspaceNode?, hasWorkspace: Bool) -> [SidebarMenuItem] {
        guard let node else { return hasWorkspace ? [.newMarkdownFile, .newFolder, .revealWorkspaceInFinder] : [] }
        switch node.kind {
        case .accessNeeded: return []
        case .folder:
            return [.newMarkdownFile, .newFolder, .rename, .moveTo, .findInFolder, .revealInFinder, .copyPath, .copyRelativePath,
                    .moveToTrash]
        case .file:
            return [.newMarkdownFile, .newFolder, .rename, .moveTo, .openInNewTab, .openWithDefaultApplication, .revealInFinder,
                    .copyPath, .copyRelativePath, .moveToTrash]
        }
    }

    /// A separator goes after the New items, after Move To..., between Open and the Finder items, and before Move to Trash.
    static func hasDivider(before index: Int, in items: [SidebarMenuItem]) -> Bool {
        guard index > 0 else { return false }
        return items[index - 1] == .newFolder || items[index - 1] == .moveTo || items[index] == .revealInFinder
            || items[index] == .moveToTrash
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
                if item == .newMarkdownFile || item == .newFolder {
                    // UXC-FILEOPS-01-N05: disabled, with a tooltip, when the clicked folder can't be changed.
                    let writable = canCreate(for: node)
                    Button(item.title) { perform(item, on: node) }
                        .disabled(!model.newFileStateAllows || !writable)
                        .help(writable ? "" : WorkspaceModel.folderCannotChangeHelp)
                } else if item == .rename || item == .moveTo || item == .moveToTrash {
                    // T05: stays in the menu and is greyed when it cannot apply.
                    Button(item.title) { perform(item, on: node) }
                        .disabled(!model.canChange(row: node?.id))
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
        case .newFolder:
            model.newFolder(forRow: node?.id)
        case .rename:
            model.renameRow(node?.id)
        case .moveTo:
            presentMovePanel(for: model, row: node?.id)
        case .moveToTrash:
            model.requestTrash(row: node?.id)
        case .openInNewTab:
            if let node, let file = model.files.first(where: { $0.relativePath == node.relativePath }) {
                WindowTabs.openInNewTab(file, from: model)
            }
        case .findInFolder:
            if let node { FindScope.open(folder: node.relativePath, in: model) }
        case .openWithDefaultApplication:
            if let node { NSWorkspace.shared.open(node.url) }
        case .revealInFinder:
            if let node { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
        case .copyPath:
            if let node { SidebarMenuItem.copy(FilePathText.absolutePath(of: node.url)) }
        case .copyRelativePath:
            // R3-UI-3: the path is built from the workspace folder; if that cannot be done (a link that leads outside, or the
            // folder is not known), the row's own relative path is copied, as before. It never holds the home folder.
            if let node {
                if let root = model.root, let text = FilePathText.relativePath(of: node.url, in: root) {
                    SidebarMenuItem.copy(text)
                } else {
                    SidebarMenuItem.copy(node.relativePath)
                }
            }
        case .revealWorkspaceInFinder:
            if let root = model.root { NSWorkspace.shared.activateFileViewerSelecting([root]) }
        }
    }
}
