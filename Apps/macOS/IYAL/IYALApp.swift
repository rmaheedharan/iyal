import AppKit
import MarkdownParser
import SwiftUI

/// Quit guard (UXC-EDIT-01-L04): each window with unsaved edits asks Save / Don't Save / Cancel, one after another.
/// Quit is app-wide, so the alert is app-modal here (allowed by L04 in SHIP-05). Cancel cancels the quit.
/// Saves run in the background (M1-22-F2), so quit waits (`.terminateLater`) until every save has ended, and it goes
/// on only when each one is proven. A failed save cancels the quit and its window shows why.
/// With autosave on (UXC-AUTOSAVE-01-L05) every edited window is saved first; only windows whose save failed ask.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let registry = WindowRegistry()
    /// Shows the unsaved-changes alert. Tests answer it here.
    var askUnsaved: (WindowCoordinator) -> UnsavedChoice = { coordinator in
        coordinator.window?.makeKeyAndOrderFront(nil)
        return unsavedChoice(for: makeUnsavedChangesAlert(for: coordinator.model).runModal())
    }
    /// The late answer after `.terminateLater`. Tests read it here.
    var replyToQuit: (Bool) -> Void = { NSApplication.shared.reply(toApplicationShouldTerminate: $0) }
    /// Asks AppKit to quit again, for the questions after a failed autosave. From the run loop, not from a task or the
    /// main queue: a modal alert there would hold back the end of every save. Tests replace it.
    var quitAgain: () -> Void = {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApplication.shared.terminate(nil) }
        }
    }
    /// Waits for the saves of a quit in progress.
    private var quitTask: Task<Void, Never>?
    /// This quit has saved every window it could, and the terminal question was answered.
    private var savedBeforeQuit = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // UXC-AUTOSAVE-01-T02: the edits are on disk before the Mac sleeps.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(flushAutosaves), name: NSWorkspace.willSleepNotification, object: nil)
    }

    /// UXC-AUTOSAVE-01-T02: another app comes to the front (it may read or change the file).
    func applicationDidResignActive(_ notification: Notification) { flushAutosaves() }

    /// The user may have changed a read-only file in Finder or a terminal.
    func applicationDidBecomeActive(_ notification: Notification) {
        for coordinator in registry.open { coordinator.model.recheckAutosaveProblem() }
    }

    @objc private func flushAutosaves() {
        for coordinator in registry.open { coordinator.model.flushAutosave() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitTask != nil { return .terminateLater }  // already waiting for the saves
        // No timer saves text while the questions are up: the user may answer Don't Save.
        holdAutosaves(true)
        let reply = decideQuit()
        if reply == .terminateCancel { holdAutosaves(false) }
        if reply == .terminateNow { WindowTabs.quitApproved() }  // TABS-1: closing windows is not a change of tabs
        return reply
    }

    private func holdAutosaves(_ held: Bool) {
        for coordinator in registry.open { coordinator.model.holdAutosave(held) }
    }

    private func decideQuit() -> NSApplication.TerminateReply {
        let alreadySaved = savedBeforeQuit
        savedBeforeQuit = false
        let windows = registry.open
        // A Tamil syllable still being composed is committed first, so the Edited check below sees it.
        for coordinator in windows { coordinator.model.commitPendingEdit?() }
        // A sheet is already up in some window: let the user answer it first (S06).
        if windows.contains(where: { $0.model.pendingAction != nil }) { return .terminateCancel }
        // UXC-TERM-01 C03: programs still running in any terminal ask once before quitting. Cancel is the default.
        if !alreadySaved, let question = TerminalPanelModel.runningProgramsQuestion(for: TerminalPanelModel.openPanels) {
            let alert = makeTerminalCloseAlert(question, confirmTitle: "Quit")
            if alert.runModal() != .alertSecondButtonReturn { return .terminateCancel }
        }
        if !alreadySaved, windows.contains(where: { $0.model.autosaveOn && $0.model.flushForQuit() }) {
            for coordinator in windows where coordinator.model.autosaveOn { _ = coordinator.model.flushForQuit() }
            return waitForAutosaves(windows.map(\.model))
        }
        // The alerts run here, not in a task: a modal alert inside a main-actor task would hold back the main actor,
        // and with it the end of every save.
        var toBeSaved = windows.map(\.model)
        for coordinator in windows where coordinator.model.needsQuitQuestion {
            let model = coordinator.model
            switch askUnsaved(coordinator) {
            case .cancel: return .terminateCancel
            case .dontSave: toBeSaved.removeAll { $0 === model }
            case .save:
                model.saveFromSheet()
                // Refused before anything was written (the reason shows in the window).
                if model.isEdited && !model.hasSaveInProgress { return .terminateCancel }
            }
        }
        let models = windows.map(\.model)
        guard models.contains(where: \.hasSaveInProgress) else {
            // A save can end, and fail, while another window's alert is up (Vignesh PR 118 B1): its text is still only
            // in the window, so the same rule as below decides.
            return toBeSaved.contains(where: \.isEdited) ? .terminateCancel : .terminateNow
        }
        quitTask = Task {
            for model in models { await model.waitForSaves() }
            quitTask = nil
            let mayQuit = !toBeSaved.contains(where: \.isEdited)
            if !mayQuit { holdAutosaves(false) }
            if mayQuit { WindowTabs.quitApproved() }
            replyToQuit(mayQuit)
        }
        return .terminateLater
    }

    /// UXC-AUTOSAVE-01-L05: quits when every autosave worked. If not, this quit is answered with no and asked again at
    /// once, and the second time the windows that are still Edited show the alert.
    private func waitForAutosaves(_ models: [WorkspaceModel]) -> NSApplication.TerminateReply {
        quitTask = Task {
            for model in models { await model.waitForSaves() }
            quitTask = nil
            if !models.contains(where: \.isEdited) {
                WindowTabs.quitApproved()
                replyToQuit(true)
                return
            }
            holdAutosaves(false)
            savedBeforeQuit = true
            replyToQuit(false)
            quitAgain()
        }
        return .terminateLater
    }

    /// Every terminal session ends before the app goes away (A05, C03): hang-up, a short wait, then SIGKILL to
    /// programs that ignore the hang-up (V-CORE-T2-N1). The app would exit before a later timer could fire.
    func applicationWillTerminate(_ notification: Notification) {
        for coordinator in registry.open { coordinator.model.rememberViewPlace() }  // DOC-STATE-1
        TerminalPanelModel.endAllForQuit(TerminalPanelModel.openPanels, stopNewShells: true)
    }
}

/// View and Terminal menu commands for the focused window's terminal panel (UXC-TERM-01 A01..A06, K01..K05).
struct TerminalCommands: Commands {
    @FocusedValue(\.terminalPanel) private var panel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Divider()
            // A01: the title says what Ctrl+` does now.
            Button(panel?.toggleTitle ?? "Show Terminal") { panel?.toggleFromShortcut() }
                .keyboardShortcut("`", modifiers: .control)
                .disabled(panel == nil)
            // A06: a hidden panel with running sessions says so in the menu.
            if let text = panel?.hiddenRunningText {
                Button(text) { panel?.show() }
            }
        }
        CommandMenu("Terminal") {
            Button("New Terminal") { panel?.newSession() }
                .keyboardShortcut("`", modifiers: [.control, .shift])
                .disabled(panel?.canCreateSession != true)
            // AC-TERM-002: starts in the folder of the open document.
            Button("Open Terminal Here") { panel?.newSessionHere() }
                .disabled(panel?.canOpenHere != true)
            Button("Close Terminal") { panel?.requestClose() }
                .disabled(panel?.selected == nil || panel?.isVisible != true)
            Divider()
            Button("Next Terminal") { panel?.selectNext(true) }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled((panel?.sessions.count ?? 0) < 2)
            Button("Previous Terminal") { panel?.selectNext(false) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled((panel?.sessions.count ?? 0) < 2)
            Divider()
            // K05: Cmd+K clears only when the terminal has keyboard focus.
            Button("Clear Screen") { panel?.selected?.clearScreen() }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(panel?.terminalHasFocus != true || panel?.selected == nil)
        }
    }
}

/// File menu commands act on the focused window's model (one model per window, PR #6 item 6).
struct WorkspaceCommands: Commands {
    @FocusedValue(\.workspaceModel) private var model
    @FocusedValue(\.editorTools) private var editorTools  // NEXT-06
    @FocusedValue(\.sidebarFocused) private var sidebarFocused
    @AppStorage(SidebarSortKey.storageKey) private var sidebarSort = SidebarSortKey.default.rawValue  // R5-12

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            // R5-12: the order of the sidebar rows. Folders always stay first.
            Picker("Sort By", selection: $sidebarSort) {
                ForEach(SidebarSortKey.allCases, id: \.rawValue) { key in Text(key.title).tag(key.rawValue) }
            }
        }
        CommandGroup(replacing: .newItem) {
            // UXC-FILEOPS-01-M01 (SHIP-11): Cmd+N is New Markdown File, in the selected row's folder (T01).
            // Disabled, with a tooltip, when that folder can't be changed (N05).
            Button("New Markdown File") { model?.newMarkdownFile() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(model?.canCreateNewFile != true)
                .help(model?.newFileStateAllows == true && model?.newFileTargetWritable == false
                      ? WorkspaceModel.folderCannotChangeHelp : "")
            // UXC-FILEOPS-01-M02: New Folder, in the folder of the selected row (T01).
            Button("New Folder") { model?.newFolder() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model?.canCreateNewFile != true)
            Divider()
            // M03..M05: the items stay in the menu and are greyed when they cannot apply (T05). Return renames in the
            // sidebar (no menu shortcut, so Return keeps working in text). Cmd+Delete moves to the Trash only while the
            // sidebar has focus, so it never takes Cmd+Delete from the text.
            // R5-08: Cmd+D copies the selected file, only while the sidebar has focus (Cmd+D is not taken from the text).
            Button("Duplicate") { model?.duplicateRow(model?.sidebarSelection) }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(sidebarFocused != true || model?.canDuplicate != true)
            Button("Rename") { model?.renameRow(model?.sidebarSelection) }
                .disabled(model?.canChange(row: model?.sidebarSelection) != true)
            Button("Move To\u{2026}") { if let model { presentMovePanel(for: model, row: model.sidebarSelection) } }
                .disabled(model?.canChange(row: model?.sidebarSelection) != true)
            Button("Move to Trash") { model?.requestTrash(row: model?.sidebarSelection) }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(sidebarFocused != true || model?.canChange(row: model?.sidebarSelection) != true)
            Divider()
            Button("Open Folder\u{2026}") { if let model { presentOpenFolderPanel(for: model) } }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model == nil)
            OpenRecentMenu(model: model)
            Button("Open in New Tab") { model?.openSelectionInNewTab() }  // UXC-TABS-01-T02
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!(model?.canOpenInNewTab ?? false))
            // R5-11: moves the cursor to the filter at the top of the sidebar.
            Button("Filter Sidebar") { model?.sidebarFilterFocusRequest += 1 }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(model?.root == nil || model?.files.isEmpty != false)
            // R5-10: Back and Forward between the documents opened in this window.
            Button("Back") { model?.goBack() }
                .keyboardShortcut("[", modifiers: [.command, .option])
                .disabled(model?.navigationHistory.canGoBack != true)
            Button("Forward") { model?.goForward() }
                .keyboardShortcut("]", modifiers: [.command, .option])
                .disabled(model?.navigationHistory.canGoForward != true)
            Button("Open Quickly\u{2026}") { model?.quickOpenShown = true }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(model?.root == nil || model?.files.isEmpty != false)
            // AC-WORK-017: pinned documents come first in Open Quickly.
            Button(model?.selectionIsPinned == true ? "Unpin Document" : "Pin Document") { model?.togglePin() }
                .keyboardShortcut("p", modifiers: [.control, .command])   // Opt+Cmd+P is the preview toggle (Vignesh)
                .disabled(model?.canTogglePin != true)
            // FR-DOC-008: lists links that point nowhere; reads only.
            Button("Check Links\u{2026}") { model?.checkLinksShown = true }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(model?.root == nil || model?.files.isEmpty != false)
        }
        CommandGroup(replacing: .saveItem) {
            // UXC-EDIT-01-E04: enabled only when the document is edited.
            Button("Save") { model?.save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model?.isEdited != true)
            // PREVIEW-2 (FR-EXP-003): draws the formatted preview into a PDF the user names. Reads only; the document is not changed.
            Button("Export as PDF\u{2026}") { model?.exportPreviewAsPDF() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(model?.selectionIsMarkdown != true || model?.selection == nil)
            // PREVIEW-9 (FR-EXP-003): the same preview as one safe HTML page the user names. Reads only.
            Button("Export as HTML\u{2026}") { model?.exportPreviewAsHTML() }
                .disabled(model?.selectionIsMarkdown != true || model?.selection == nil)
            // DOCX-F1 (FR-EXP-004): the document as a Word file the user names (headings, lists, tables, code, local pictures). Reads only.
            Button("Export as Word Document\u{2026}") { model?.exportAsWordDocument() }
                .disabled(model?.selectionIsMarkdown != true || model?.selection == nil)
        }
        CommandGroup(after: .textEditing) {
            // P1 search document text (AC-IO-001): searches every Markdown file of the workspace; reads only.
            Button("Find in Workspace\u{2026}") { model?.findInWorkspaceShown = true }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(model?.root == nil || model?.files.isEmpty != false)
            // FR-WS-008 (status only): lists the files Git sees as changed; reads only.
            // FR-DOC-008: the documents that link to the open file; reads only.
            // FR-DOC-008: a Markdown link to another file of the workspace, typed at the caret.
            Button("Insert Link to File\u{2026}") { model?.insertLinkShown = true }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(model?.selectionIsMarkdown != true)
            // NEXT-06 (FR-DOC-007, AC-DOC-004): copies chosen files into the assets folder (never overwriting) and types their Markdown.
            Button("Insert Image or File\u{2026}") { if let editorTools { model?.insertAssets(using: editorTools) } }
                .keyboardShortcut("i", modifiers: [.command, .option, .shift])
                .disabled(model?.selectionIsMarkdown != true || editorTools?.hasEditor != true)
            Button("Linked From\u{2026}") { model?.linkedFromShown = true }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(model?.selection == nil)
            Button("Git Changes\u{2026}") { model?.gitChangesShown = true }
                .keyboardShortcut("g", modifiers: [.command, .shift, .option])
                .disabled(model?.root == nil)
        }
        CommandGroup(after: .undoRedo) {
            // Decision P-1: the text from before a reload from disk stays reachable by a visible command.
            Button("Undo Reload from Disk") { model?.undoReloadFromDisk() }
                .disabled(model?.textBeforeReload == nil)
            // UXC-FILEOPS-01-M06, U01: the last file action by name; greyed "Can't Undo ..." when it no longer applies.
            Button(model?.fileHistory.undoTitle ?? "Undo File Action") { model?.undoFileAction() }
                .disabled(model?.canUndoFileAction != true)
            Button(model?.fileHistory.redoTitle ?? "Redo File Action") { model?.redoFileAction() }
                .disabled(model?.canRedoFileAction != true)
        }
    }
}

/// File > Open Recent (UXC-SHELL-01-P06, FR-WS-006-AC-001): up to 10 folders, most recent first, Clear Menu last.
struct OpenRecentMenu: View {
    let model: WorkspaceModel?

    var body: some View {
        Menu("Open Recent") {
            let recents = model?.recentFolders ?? []
            if recents.isEmpty {
                Button("No Recent Workspaces") {}.disabled(true)
            } else {
                ForEach(recents) { entry in
                    Button(entry.name) { model?.openRecent(entry) }
                        .help(entry.path)
                        .accessibilityLabel("\(entry.name), \(entry.path)")
                }
                Divider()
                Button("Clear Menu") { model?.clearRecentFolders() }
            }
        }
        .disabled(model == nil)
    }
}

@main
struct IYALApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("IYAL") {
            WorkspaceWindow(registry: delegate.registry)
        }
        .commands {
            WorkspaceCommands()
            EditorCommands()
            TerminalCommands()
        }
        // UXC-AUTOSAVE-01-O01: IYAL > Settings (Cmd+,).
        Settings { AutosaveSettingsView(settings: .shared) }
    }
}
