// Workspace shell: sidebar folder tree (SidebarView), source editor detail (EditorTextView, M1-21). AC-WORK-002, AC-WORK-003.
// Unsaved edits (SHIP-05, UXC-EDIT-01): Edited mark and dot (E01), Save / Don't Save / Cancel sheet (S01..S06),
// window close guard (L02). Each window owns its model (L05, PR #6 item 6).
// Changed on disk (SHIP-10): banner, subtitle notice and announcements (UXC-SHELL-01-X01, X05, X06).
import AppKit
import SwiftUI

/// L03: the open panel comes first; only a picked folder can lead to the unsaved-changes sheet.
@MainActor
func presentOpenFolderPanel(for model: WorkspaceModel) {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Open"
    panel.message = "Choose a folder to open as a workspace"
    if panel.runModal() == .OK, let url = panel.url {
        model.requestOpen(folder: url)
    }
}

/// The standard unsaved-changes alert (UXC-EDIT-01 section 3; UNSAVED-DEFAULT-001).
/// Return = Save, Esc and Cmd+. = Cancel, Cmd+D = Don't Save.
@MainActor
func makeUnsavedChangesAlert(for model: WorkspaceModel) -> NSAlert {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = model.unsavedSheetTitle
    alert.informativeText = model.unsavedSheetMessage
    alert.addButton(withTitle: "Save")
    let dontSave = alert.addButton(withTitle: "Don\u{2019}t Save")
    dontSave.keyEquivalent = "d"
    dontSave.keyEquivalentModifierMask = .command
    dontSave.hasDestructiveAction = true
    let cancel = alert.addButton(withTitle: "Cancel")
    cancel.keyEquivalent = "\u{1b}"
    return alert
}

/// Maps the alert's buttons (in the order added above) to the user's answer.
func unsavedChoice(for response: NSApplication.ModalResponse) -> UnsavedChoice {
    switch response {
    case .alertFirstButtonReturn: return .save
    case .alertSecondButtonReturn: return .dontSave
    default: return .cancel
    }
}

/// UXC-TERM-01 C02/C03 alert for running terminal programs. Cancel is first, so it is the default (Return).
@MainActor
func makeTerminalCloseAlert(_ question: (title: String, message: String), confirmTitle: String) -> NSAlert {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = question.title
    alert.informativeText = question.message
    alert.addButton(withTitle: "Cancel")
    let stop = alert.addButton(withTitle: confirmTitle)
    stop.hasDestructiveAction = true
    return alert
}

/// Root of one window: owns the window's model and publishes it to the menu commands.
struct WorkspaceWindow: View {
    let registry: WindowRegistry
    @State private var model = WorkspaceModel(recentStore: .shared, autosave: .shared)
    @State private var terminal = TerminalPanelModel()  // CORE-T2: one terminal panel per window

    var body: some View {
        WorkspaceView(model: model, registry: registry, terminal: terminal)
            .focusedSceneValue(\.workspaceModel, model)
            .focusedSceneValue(\.terminalPanel, terminal)
            .task { model.restoreAtLaunch() }  // SHIP-07: first window reopens the last folder.
    }
}

extension FocusedValues {
    @Entry var workspaceModel: WorkspaceModel?
    @Entry var terminalPanel: TerminalPanelModel?
}

/// Weak list of open windows, used by the quit guard (L04).
@MainActor
final class WindowRegistry {
    private var coordinators: [WeakCoordinator] = []

    func add(_ c: WindowCoordinator) {
        coordinators.removeAll { $0.value == nil || $0.value === c }
        coordinators.append(WeakCoordinator(value: c))
    }

    func remove(_ c: WindowCoordinator) { coordinators.removeAll { $0.value == nil || $0.value === c } }

    var open: [WindowCoordinator] { coordinators.compactMap(\.value) }

    private struct WeakCoordinator { weak var value: WindowCoordinator? }
}

/// Connects one SwiftUI window to its model: the edited dot, the close guard and the unsaved-changes sheet.
/// It becomes the window's delegate and forwards everything it does not handle to SwiftUI's own delegate.
@MainActor
final class WindowCoordinator: NSObject, NSWindowDelegate {
    let model: WorkspaceModel
    /// CORE-T2: the window's terminal panel (C03 close check; sessions end when the window closes).
    weak var terminal: TerminalPanelModel?
    private var terminalCloseConfirmed = false
    private(set) weak var window: NSWindow?
    private weak var registry: WindowRegistry?
    nonisolated(unsafe) private weak var forwardee: NSObject?
    var sheetShown = false

    init(model: WorkspaceModel, registry: WindowRegistry) {
        self.model = model
        self.registry = registry
    }

    func attach(to window: NSWindow?) {
        guard let window else { return }
        if self.window !== window {
            self.window = window
            registry?.add(self)
        }
        if window.delegate !== self {
            forwardee = window.delegate as? NSObject
            window.delegate = self
        }
        window.isDocumentEdited = model.showsEditedDot
        WindowTabs.configure(window, model: model, registry: registry)  // TABS-1: tab identity and Open in New Tab
        // M1-22-F2: a close that waited for a save goes on here. Set on the live coordinator only: SwiftUI makes and
        // drops others.
        model.closeWindow = { [weak self] in self?.closeAfterSave() }
    }

    /// Shows the sheet for the model's waiting action, if any (S01). One sheet at a time (S06).
    func presentSheetIfNeeded() {
        guard model.pendingAction != nil, !sheetShown, let window else { return }
        sheetShown = true
        let alert = makeUnsavedChangesAlert(for: model)
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sheetShown = false
                if self.model.resolvePending(unsavedChoice(for: response)) == .closeWindow {
                    self.window?.close()
                }
            }
        }
    }

    /// The save that a close waited for has ended. The close questions run again (newer edits, running programs).
    private func closeAfterSave() {
        guard let window, windowShouldClose(window) else { return }
        window.close()
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.requestClose() else {
            presentSheetIfNeeded()
            return false
        }
        // UXC-TERM-01 C03 (TERM-UX-002): a program still running in a terminal is stopped only after a yes.
        if !terminalCloseConfirmed, let terminal,
           let question = TerminalPanelModel.runningProgramsQuestion(for: [terminal]) {
            presentTerminalCloseSheet(question, on: sender)
            return false
        }
        return (forwardee as? NSWindowDelegate)?.windowShouldClose?(sender) ?? true
    }

    private func presentTerminalCloseSheet(_ question: (title: String, message: String), on window: NSWindow) {
        guard !sheetShown else { return }
        sheetShown = true
        let alert = makeTerminalCloseAlert(question, confirmTitle: "Close Window")
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sheetShown = false
                if response == .alertSecondButtonReturn {
                    self.terminalCloseConfirmed = true
                    self.window?.close()
                }
            }
        }
    }

    /// UXC-AUTOSAVE-01-T02: a minimised window has its edits on disk.
    func windowDidMiniaturize(_ notification: Notification) {
        model.flushAutosave()
        (forwardee as? NSWindowDelegate)?.windowDidMiniaturize?(notification)
    }

    func windowWillClose(_ notification: Notification) {
        model.rememberViewPlace()  // DOC-STATE-1-F1: closing a window keeps the place of its file
        terminal?.closeAll()  // hang-up to every session of this window
        registry?.remove(self)
        WindowTabs.tabsChanged(afterClosing: model)  // TABS-1 R01
        (forwardee as? NSWindowDelegate)?.windowWillClose?(notification)
    }

    // MARK: Forwarding to SwiftUI's delegate

    nonisolated override func responds(to aSelector: Selector!) -> Bool {
        if super.responds(to: aSelector) { return true }
        return forwardee?.responds(to: aSelector) ?? false
    }

    nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
        if let forwardee, forwardee.responds(to: aSelector) { return forwardee }
        return super.forwardingTarget(for: aSelector)
    }
}

/// Finds the hosting NSWindow and keeps the coordinator attached to it.
private struct WindowAccessor: NSViewRepresentable {
    let coordinator: WindowCoordinator
    /// Passed so SwiftUI calls `updateNSView` when the dot changes (UXC-EDIT-01-E01, E02; none with autosave on).
    let showsEditedDot: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { [weak view] in coordinator.attach(to: view?.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        coordinator.attach(to: view.window)
    }
}

struct WorkspaceView: View {
    @Bindable var model: WorkspaceModel
    let terminal: TerminalPanelModel
    @State private var coordinator: WindowCoordinator
    /// M1-21: keeps the document structure current while typing (asks again after busy or stale parses).
    @State private var structure = StructureTracker()
    /// FR-DOC-006: the outline moves the editor's caret through this.
    @State private var outline = OutlineController()
    /// FR-DOC-002: Format menu, status bar and Go to Line act on the editor through this.
    @State private var tools = EditorTools()
    /// AI-2: the Assistant panel of this window. A fake provider answers until the engine is linked (UXC-AI-01).
    @State private var assistant = AssistantPanelModel(provider: FakeAssistantProvider())
    @SceneStorage("assistant.width") private var assistantWidth = AssistantLayout.defaultWidth  // per window, app-owned state (AI-L02)
    @AppStorage(EditorTools.statusBarKey) private var showStatusBar = true
    /// GIT-GUTTER-2: change bars beside the text.
    @State private var changeBars = ChangeBars()
    @AppStorage(ChangeGutter.showKey) private var showChangeBars = true

    init(model: WorkspaceModel, registry: WindowRegistry, terminal: TerminalPanelModel = TerminalPanelModel()) {
        self.model = model
        self.terminal = terminal
        let coordinator = WindowCoordinator(model: model, registry: registry)
        coordinator.terminal = terminal
        _coordinator = State(initialValue: coordinator)
    }

    /// GIT-GUTTER-2: reads the change map of the open Markdown file (nothing for other files or outside a folder).
    private func reloadChangeBars() {
        let path = model.selectionIsMarkdown ? model.selection?.relativePath : nil
        changeBars.reload(path: path, root: model.root, tools: tools) { [model] in (model.text, !model.isEdited) }
    }

    /// The size of what the Assistant would send for `scope`: nil when no Markdown file is open or nothing is selected.
    private func assistantBytes(_ scope: AIContextScope) -> Int? {
        guard model.selection != nil, model.selectionIsMarkdown else { return nil }
        switch scope {
        case .selection: return tools.selectionBytes
        case .document: return model.text.utf8.count
        case .block, .project: return nil
        }
    }

    /// The window's split view with its first modifiers. The body is split in three parts so the compiler can type-check each.
    private var splitView: some View {
        NavigationSplitView {
            SidebarView(model: model)
        } detail: {
            GeometryReader { proxy in
            HStack(spacing: 0) {
            TerminalPanelContainer(panel: terminal) {
            if let file = model.selection, model.selectionIsMarkdown {
                VStack(spacing: 0) {
                    // SHIP-10 (X05, X06, P-1): non-modal banner above the text; it never takes focus.
                    // M1-24b (UXC-AUTOSAVE-01-B07): one banner at a time.
                    if let problem = model.visibleAutosaveProblem {
                        AutosaveBanner(model: model, problem: problem, name: model.displayName(file))
                        Divider()
                    } else if let change = model.externalChange {
                        ExternalChangeBanner(model: model, change: change, name: model.displayName(file))
                        Divider()
                    }
                    // M1-21: native TextKit 2 source editor (EDITOR-TK2-001). Its accessibility label is "Document text".
                    EditorTextView(text: $model.text, structure: structure,
                                   registerCommit: { [model] in model.commitPendingEdit = $0 },
                                   registerComposing: { [model] in model.isComposing = $0 },
                                   registerReveal: { [outline] in outline.reveal = $0 },
                                   onLoaded: { [outline] in outline.textLoaded() },
                                   registerPlace: { [model] in model.readViewPlace = $0 },
                                   takePlace: { [model] in model.takeViewPlace() },
                                   tools: tools)
                    if showStatusBar { EditorStatusBar(tools: tools, format: model.fileFormat) }
                }
            } else if let file = model.selection, SvgFileLoader.isSvg(file.url) {
                SvgFileView(url: file.url, root: model.root)  // R5-17: a picked .svg is shown from its safe copy
            } else if let file = model.selection {
                // UXC-SHELL-01-S06: other file types are listed and select to a placeholder.
                ContentUnavailableView(file.url.lastPathComponent, systemImage: "doc",
                                       description: Text("IYAL can\u{2019}t show this kind of file yet."))
            } else if let problem = model.openProblem {
                OpenProblemView(problem: problem, model: model)  // M1-12f: UXC-SHELL-01-D07, D08
            } else if let missing = model.missingFolder {
                MissingFolderView(model: model, missing: missing)  // UXC-SHELL-01-P17..P19
            } else {
                if model.root == nil {
                    // UXC-SHELL-01-P01, P10, K20 (M1-12a): one default action, reachable by Return and by Cmd+O.
                    ContentUnavailableView {
                        Label(ShellText.welcomeTitle, systemImage: "text.book.closed")
                    } description: {
                        Text(ShellText.welcomeMessage)
                    } actions: {
                        Button(ShellText.openFolderTitle) { presentOpenFolderPanel(for: model) }
                            .keyboardShortcut(.defaultAction)
                            .accessibilityIdentifier("shell.openFolder")
                    }
                    .accessibilityIdentifier("shell.welcome")
                } else {
                    // UXC-SHELL-01-P12 (M1-12e).
                    ContentUnavailableView(ShellText.noDocumentTitle, systemImage: "doc.text",
                                           description: Text(ShellText.noDocumentMessage))
                        .accessibilityIdentifier("shell.noDocument")
                }
            }
            }
            if assistant.isShown && model.root != nil {  // AI-A06: not available without a workspace
                AssistantDivider(width: $assistantWidth, windowWidth: proxy.size.width)
                AssistantPanelView(model: assistant, contextBytes: assistantBytes, hasSelection: tools.selectionBytes != nil)
                    .frame(width: AssistantLayout.clamp(assistantWidth, window: proxy.size.width))
            }
            }
            }
        }
        .focusedSceneValue(\.assistantPanel, assistant)
        .onChange(of: model.visibleAutosaveProblem == .readOnly, initial: true) { _, readOnly in assistant.documentIsReadOnly = readOnly }  // AI-S08
        .sheet(isPresented: $model.quickOpenShown) { QuickOpenView(model: model) }
        .sheet(item: Binding(get: { model.linkUpdateSheet },
                             set: { if $0 == nil { model.answerLinkUpdate(.cancel) } })) { state in
            LinkUpdateSheetView(state: state) { model.answerLinkUpdate($0) }
        }
        .sheet(isPresented: Binding(get: { model.linkCheckShown }, set: { _ in })) {
            LinkCheckProgressView { model.cancelLinkCheck() }
        }
        .sheet(isPresented: Binding(get: { model.linkWriteShown }, set: { _ in })) {
            LinkCheckProgressView(cancel: nil).interactiveDismissDisabled()
        }
        .sheet(isPresented: $tools.goToLineShown) { GoToLineView(tools: tools) }
        .focusedSceneValue(\.editorTools, tools)
        .toolbar { ToolbarItem { OutlineButton(model: model, controller: outline) } }
        .toolbar { ToolbarItem { AssistantToolbarButton(model: assistant).disabled(model.root == nil) } }  // AI-A03
        .modifier(MarkdownPreviewHost(model: model, tools: tools))  // PREVIEW-1
    }

    /// The sheets and toolbar items on top of the split view.
    private var sheetedView: some View {
        splitView
        .sheet(isPresented: $model.findInWorkspaceShown) {
            FindInWorkspaceView(model: model) { [outline] offset, afterLoad in
                if afterLoad { outline.revealWhenLoaded(offset) } else { outline.reveal?(offset) }
            }
        }
        .sheet(isPresented: $model.checkLinksShown) {
            CheckLinksView(model: model) { [outline] offset, afterLoad in
                if afterLoad { outline.revealWhenLoaded(offset) } else { outline.reveal?(offset) }
            }
        }
        .sheet(isPresented: $model.gitChangesShown) { GitChangesView(model: model) }
        .sheet(isPresented: $model.insertLinkShown) { InsertLinkView(model: model, tools: tools) }
        .sheet(isPresented: $model.linkedFromShown) {
            LinkedFromView(model: model) { [outline] offset, afterLoad in
                if afterLoad { outline.revealWhenLoaded(offset) } else { outline.reveal?(offset) }
            }
        }
        .toolbar { ToolbarItem { CompatibilityButton(model: model) { [outline] in outline.reveal?($0) } } }  // FR-EXP-005
    }

    var body: some View {
        sheetedView
        .navigationTitle(model.windowTitle)
        .navigationSubtitle(model.statusNotice ?? "")  // UXC-SHELL-01-X01: "Updated from disk" for 5 s
        .frame(minWidth: 520, minHeight: 320)
        .background(WindowAccessor(coordinator: coordinator, showsEditedDot: model.showsEditedDot))
        .onChange(of: model.announcement) { _, note in
            if let note { postAnnouncement(note.text) }
        }
        .onChange(of: model.root, initial: true) { _, root in terminal.workspaceRoot = root }  // CORE-T2 (A01)
        .onChange(of: model.missingFolder != nil, initial: true) { _, missing in terminal.workspaceMissing = missing }
        .onChange(of: model.selection?.url, initial: true) { _, url in terminal.activeDocument = url }  // AC-TERM-002
        .onChange(of: model.selection) { _, file in  // QOPEN-2: every opened document counts as recent
            if let file, let root = model.root { RecentFilesStore.shared?.noteOpened(file.relativePath, in: root) }
        }
        .onChange(of: model.selection?.relativePath, initial: true) { _, _ in reloadChangeBars() }
        .onChange(of: model.liveRefreshCount) { _, _ in reloadChangeBars() }
        .onChange(of: showChangeBars) { _, _ in reloadChangeBars() }
        .onChange(of: model.text) { _, text in changeBars.textChanged(to: text, tools: tools) }
        .onChange(of: model.pendingAction) { _, action in
            if action != nil { coordinator.presentSheetIfNeeded() }
        }
        .onChange(of: model.fileSheet) { _, sheet in
            if sheet != nil { coordinator.presentFileSheetIfNeeded() }  // SHIP-12
        }
        .alert(model.errorTitle ?? "IYAL",
               isPresented: Binding(get: { model.errorMessage != nil },
                                    set: { if !$0 { model.errorMessage = nil; model.errorTitle = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
