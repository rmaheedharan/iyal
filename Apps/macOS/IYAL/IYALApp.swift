import AppKit
import SwiftUI

/// Quit guard (UXC-EDIT-01-L04): each window with unsaved edits asks Save / Don't Save / Cancel, one after another.
/// Quit is app-wide, so the alert is app-modal here (allowed by L04 in SHIP-05). Cancel cancels the quit.
/// Saves run in the background (M1-22-F2), so quit waits (`.terminateLater`) until every save has ended, and it goes
/// on only when each one is proven. A failed save cancels the quit and its window shows why.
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
    /// Waits for the saves of a quit in progress.
    private var quitTask: Task<Void, Never>?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitTask != nil { return .terminateLater }  // already waiting for the saves
        let windows = registry.open
        // A Tamil syllable still being composed is committed first, so the Edited check below sees it.
        for coordinator in windows { coordinator.model.commitPendingEdit?() }
        // A sheet is already up in some window: let the user answer it first (S06).
        if windows.contains(where: { $0.model.pendingAction != nil }) { return .terminateCancel }
        // UXC-TERM-01 C03: programs still running in any terminal ask once before quitting. Cancel is the default.
        if let question = TerminalPanelModel.runningProgramsQuestion(for: TerminalPanelModel.openPanels) {
            let alert = makeTerminalCloseAlert(question, confirmTitle: "Quit")
            if alert.runModal() != .alertSecondButtonReturn { return .terminateCancel }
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
                model.save()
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
            replyToQuit(!toBeSaved.contains(where: \.isEdited))
        }
        return .terminateLater
    }

    /// Every terminal session ends before the app goes away (A05, C03): hang-up, a short wait, then SIGKILL to
    /// programs that ignore the hang-up (V-CORE-T2-N1). The app would exit before a later timer could fire.
    func applicationWillTerminate(_ notification: Notification) {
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

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            // UXC-FILEOPS-01-M01 (SHIP-11): Cmd+N is New Markdown File, in the selected row's folder (T01).
            // Disabled, with a tooltip, when that folder can't be changed (N05).
            Button("New Markdown File") { model?.newMarkdownFile() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(model?.canCreateNewFile != true)
                .help(model?.newFileStateAllows == true && model?.newFileTargetWritable == false
                      ? WorkspaceModel.folderCannotChangeHelp : "")
            Divider()
            Button("Open Folder\u{2026}") { if let model { presentOpenFolderPanel(for: model) } }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model == nil)
            OpenRecentMenu(model: model)
        }
        CommandGroup(replacing: .saveItem) {
            // UXC-EDIT-01-E04: enabled only when the document is edited.
            Button("Save") { model?.save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model?.isEdited != true)
        }
        CommandGroup(after: .undoRedo) {
            // Decision P-1: the text from before a reload from disk stays reachable by a visible command.
            Button("Undo Reload from Disk") { model?.undoReloadFromDisk() }
                .disabled(model?.textBeforeReload == nil)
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
            TerminalCommands()
        }
    }
}
