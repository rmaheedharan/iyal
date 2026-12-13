import SwiftUI

@main
struct IYALApp: App {
    @State private var model = WorkspaceModel()

    var body: some Scene {
        WindowGroup("IYAL") {
            WorkspaceView(model: model)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Folder\u{2026}") { presentOpenFolderPanel(for: model) }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { model.save() }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(!model.isEdited)
            }
        }
    }
}
