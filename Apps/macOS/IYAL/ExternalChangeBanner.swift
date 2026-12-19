// "Changed on disk" banner (SHIP-10): AC-WORK-006; UXC-SHELL-01-X05, X06, X13, X15; decision P-1 / D9(b).
// Shown above the document. It is not modal and never takes focus (X06); the model asks VoiceOver to announce
// it politely. Every choice keeps the user's text unless the user confirms a reload.
// M1-06 (SHIP-10-F9): a file that cannot be read gets a way out: why, how to fix it, Try Again, Keep My Text, Close.
import AppKit
import SwiftUI

struct ExternalChangeBanner: View {
    let model: WorkspaceModel
    let change: ExternalChange
    let name: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            // A21/A32: never colour alone; the symbol goes with text.
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            buttons
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("external-change-banner")
    }

    private var symbol: String {
        switch change {
        case .deleted: return "questionmark.folder"
        case .unreadable(noPermission: true): return "lock"
        case .unreadable, .changed: return "exclamationmark.triangle"
        }
    }

    var message: String { Self.message(for: change, name: name, edited: model.isEdited) }

    /// Banner text. Kept here, in one place, so tests and reviewers can read every variant.
    static func message(for change: ExternalChange, name: String, edited: Bool) -> String {
        let quoted = "\u{201C}\(name)\u{201D}"
        switch change {
        case .deleted:
            if edited {
                return "\(quoted) was moved or deleted. Your text and your unsaved changes are still here. "
                    + "Choose File > Save to save them where the file was."
            }
            return "\(quoted) was moved or deleted. This is a copy of what was last on disk."
        case .unreadable(let noPermission):
            let kept = edited
                ? "Your unsaved changes are kept, but IYAL can\u{2019}t save until it can read the file."
                : "This is a copy of what was last on disk."
            if noPermission {
                return "IYAL doesn\u{2019}t have permission to read \(quoted) now. \(kept) To fix this, select the "
                    + "file in Finder, choose File > Get Info, and under Sharing & Permissions give yourself "
                    + "Read & Write access. Then choose Try Again."
            }
            return "IYAL can\u{2019}t read \(quoted) now. \(kept) The disk may be busy or disconnected, or the "
                + "file may be a link to a place outside the folder. Check the file in Finder, then choose Try Again."
        case .changed(nil, _):
            return "\(quoted) changed on disk and the new version is not text IYAL can show. Your text is kept."
        case .changed:
            if edited {
                return "\(quoted) changed on disk. Your unsaved changes are kept; nothing is saved over the new "
                    + "version unless you choose Keep My Version."
            }
            return "\(quoted) changed on disk. Reloading clears the undo history; "
                + "Edit > Undo Reload from Disk brings this text back."
        }
    }

    @ViewBuilder private var buttons: some View {
        switch change {
        case .deleted:
            Button("Close") { model.requestCloseDocument() }
        case .unreadable:
            Button("Try Again") { model.tryReadAgain() }
            Button("Keep My Text") { model.keepMyText() }
            Button("Close") { model.requestCloseDocument() }
        case .changed(let diskText, _):
            if diskText != nil {
                Button("Reload") { reload() }
            }
            Button("Keep My Version") { model.keepMyVersion() }
        }
    }

    /// With unsaved edits, Reload asks first; Cancel is the default button, as for every action that drops
    /// edits (N1-SAVE). The dropped text is still reachable with Edit > Undo Reload from Disk.
    private func reload() {
        let window: NSWindow
        switch Self.reloadStep(isEdited: model.isEdited, hasKeyWindow: NSApp.keyWindow != nil,
                               hasMainWindow: NSApp.mainWindow != nil) {
        case .reloadNow:
            model.reloadFromDisk()
            return
        case .doNothing:
            return
        case .confirmOnKeyWindow:
            guard let key = NSApp.keyWindow else { return }
            window = key
        case .confirmOnMainWindow:
            guard let main = NSApp.mainWindow else { return }
            window = main
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Discard your changes and reload \u{201C}\(name)\u{201D} from disk?"
        alert.informativeText = "Edit > Undo Reload from Disk brings your text back until you edit again."
        alert.addButton(withTitle: "Cancel")
        let discard = alert.addButton(withTitle: "Discard and Reload")
        discard.hasDestructiveAction = true
        alert.beginSheetModal(for: window) { response in
            MainActor.assumeIsolated {
                if response == .alertSecondButtonReturn { model.reloadFromDisk() }
            }
        }
    }
}

/// What Reload does (Vignesh B1, EXTCHG-DIRTY-001). Unsaved edits are only dropped after the question; with no
/// window to ask on, nothing happens (fail closed).
enum ReloadStep: Equatable {
    case reloadNow
    case confirmOnKeyWindow
    case confirmOnMainWindow
    case doNothing
}

extension ExternalChangeBanner {
    static func reloadStep(isEdited: Bool, hasKeyWindow: Bool, hasMainWindow: Bool) -> ReloadStep {
        guard isEdited else { return .reloadNow }
        if hasKeyWindow { return .confirmOnKeyWindow }
        if hasMainWindow { return .confirmOnMainWindow }
        return .doNothing
    }
}

/// Posts a polite VoiceOver announcement (X01, X06). It never moves focus.
@MainActor
func postAnnouncement(_ text: String) {
    let element: NSResponder = NSApp.mainWindow ?? NSApplication.shared
    NSAccessibility.post(
        element: element,
        notification: .announcementRequested,
        userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
}
