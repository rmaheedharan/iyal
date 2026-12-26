// The window shows the sheets of file operations (SHIP-12): extension change, name clash, links, Move to Trash.
// UXC-FILEOPS-01 R04, V04, L02, D02. The model decides what each answer does (`WorkspaceModel.answerFileSheet`).
import AppKit

extension WindowCoordinator {
    /// SHIP-12: shows the sheet of a file operation (extension change, clash, links, Trash). The first button is the
    /// default; Esc answers the cancel button. A destructive button also answers Cmd+Delete (UXC-FILEOPS-01-D02).
    func presentFileSheetIfNeeded() {
        guard let sheet = model.fileSheet, !sheetShown, let window else { return }
        sheetShown = true
        let alert = NSAlert()
        alert.messageText = sheet.title
        alert.informativeText = sheet.text
        alert.alertStyle = sheet.buttons.contains(where: \.isDestructive) ? .warning : .informational
        for (index, button) in sheet.buttons.enumerated() {
            let added = alert.addButton(withTitle: button.title)
            if button.isDestructive {
                added.hasDestructiveAction = true
                added.keyEquivalent = "\u{7f}"
                added.keyEquivalentModifierMask = .command
            }
            if index == sheet.cancelIndex && index != 0 { added.keyEquivalent = "\u{1b}" }
        }
        let sheetID = sheet.id
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.sheetShown = false
                let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
                if self.model.fileSheet?.id == sheetID { self.model.answerFileSheet(max(0, index)) }
            }
        }
    }
}
