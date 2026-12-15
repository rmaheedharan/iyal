// Workspace shell: sidebar folder tree (SidebarView), plain-text editor detail. AC-WORK-002, AC-WORK-003.
import AppKit
import SwiftUI

@MainActor
func presentOpenFolderPanel(for model: WorkspaceModel) {
    if model.isEdited {
        model.errorMessage = "Save (\u{2318}S) before opening another folder."
        return
    }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.prompt = "Open"
    panel.message = "Choose a folder to open as a workspace"
    if panel.runModal() == .OK, let url = panel.url {
        model.open(folder: url)
    }
}

struct WorkspaceView: View {
    @Bindable var model: WorkspaceModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
        } detail: {
            if model.selection != nil && model.selectionIsMarkdown {
                TextEditor(text: $model.text)
                    .font(.system(.body, design: .monospaced))
                    .accessibilityLabel("Document text")
            } else if let file = model.selection {
                // UXC-SHELL-01-S06: other file types are listed and select to a placeholder.
                ContentUnavailableView(file.url.lastPathComponent, systemImage: "doc",
                                       description: Text("IYAL can\u{2019}t show this kind of file yet."))
            } else {
                Text("Select a file").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(model.windowTitle)
        .frame(minWidth: 520, minHeight: 320)
        .alert("IYAL", isPresented: Binding(get: { model.errorMessage != nil },
                                            set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
