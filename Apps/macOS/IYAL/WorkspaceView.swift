// Workspace shell: sidebar of Markdown files, plain-text editor detail. AC-WORK-002, AC-WORK-003.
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
            List(selection: Binding(get: { model.selection }, set: { model.select($0) })) {
                ForEach(model.files) { file in
                    Text(file.relativePath).tag(file)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 240)
            .overlay {
                if model.root == nil {
                    ContentUnavailableView("No Folder Open", systemImage: "folder",
                                           description: Text("Choose File > Open Folder\u{2026} (\u{2318}O)."))
                } else if model.files.isEmpty {
                    ContentUnavailableView("No Markdown Files", systemImage: "doc.text")
                }
            }
        } detail: {
            if model.selection != nil {
                TextEditor(text: $model.text)
                    .font(.system(.body, design: .monospaced))
                    .accessibilityLabel("Document text")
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
