import AppKit
import SwiftUI

/// Quit guard (UXC-EDIT-01-L04): each window with unsaved edits asks Save / Don't Save / Cancel, one after another.
/// Quit is app-wide, so the alert is app-modal here (allowed by L04 in SHIP-05). Cancel cancels the quit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let registry = WindowRegistry()

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let windows = registry.open
        // A sheet is already up in some window: let the user answer it first (S06).
        if windows.contains(where: { $0.model.pendingAction != nil }) { return .terminateCancel }
        for coordinator in windows where coordinator.model.isEdited {
            coordinator.window?.makeKeyAndOrderFront(nil)
            let alert = makeUnsavedChangesAlert(for: coordinator.model)
            if !coordinator.model.quitDecision(unsavedChoice(for: alert.runModal())) {
                return .terminateCancel
            }
        }
        return .terminateNow
    }
}

/// File menu commands act on the focused window's model (one model per window, PR #6 item 6).
struct WorkspaceCommands: Commands {
    @FocusedValue(\.workspaceModel) private var model

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Folder\u{2026}") { if let model { presentOpenFolderPanel(for: model) } }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model == nil)
        }
        CommandGroup(replacing: .saveItem) {
            // UXC-EDIT-01-E04: enabled only when the document is edited.
            Button("Save") { model?.save() }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model?.isEdited != true)
        }
    }
}

@main
struct IYALApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup("IYAL") {
            WorkspaceWindow(registry: delegate.registry)
        }
        .commands { WorkspaceCommands() }
    }
}
