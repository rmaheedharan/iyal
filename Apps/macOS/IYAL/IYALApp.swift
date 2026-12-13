import AppKit
import SwiftUI

/// Quit guard: with unsaved edits, offer Save / Don't Save / Cancel. Window-close interception is a follow-up.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: WorkspaceModel?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, model.isEdited else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Do you want to save the changes to \u{201C}\(model.selection?.relativePath ?? "document")\u{201D}?"
        alert.informativeText = "Your changes will be lost if you don\u{2019}t save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don\u{2019}t Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return model.saveForQuit() ? .terminateNow : .terminateCancel
        case .alertSecondButtonReturn:
            return .terminateNow
        default:
            return .terminateCancel
        }
    }
}

@main
struct IYALApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = WorkspaceModel()

    var body: some Scene {
        WindowGroup("IYAL") {
            WorkspaceView(model: model)
                .onAppear { delegate.model = model }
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
