// "Can't Find" state for a remembered folder (SHIP-07): UXC-SHELL-01-P17 (moved, renamed or deleted),
// P18 (disk not connected), P19 (no longer a folder), R03 (shown in the window, not as a dialog at launch).
import AppKit
import SwiftUI

/// Locate Folder... opens the system panel at the folder's old parent (P17). The picked folder opens normally.
@MainActor
func presentLocateFolderPanel(for model: WorkspaceModel) {
    guard let missing = model.missingFolder else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Open"
    panel.message = "Locate \u{201C}\(missing.name)\u{201D}"
    panel.directoryURL = URL(fileURLWithPath: missing.entry.path).deletingLastPathComponent()
    if panel.runModal() == .OK, let url = panel.url {
        model.requestOpen(folder: url)
    }
}

struct MissingFolderView: View {
    let model: WorkspaceModel
    let missing: MissingFolder

    var body: some View {
        ContentUnavailableView {
            Label(missing.title, systemImage: "questionmark.folder")
        } description: {
            Text(missing.message)
        } actions: {
            Button("Locate Folder\u{2026}") { presentLocateFolderPanel(for: model) }
                .keyboardShortcut(.defaultAction)
            if missing.offersRetry {
                Button("Retry") { model.retryMissingFolder() }
            }
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
        }
    }
}
