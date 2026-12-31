// R5-10 Back and Forward between documents (FR-WS-004, AC-WORK-016). The list is `NavigationHistory` (pure, in memory only).
// A file that was deleted or moved is skipped, with one quiet note. If the open document has unsaved edits, the usual
// Save / Don't Save / Cancel question comes first, and Cancel leaves the list where it was.
import Foundation
import MarkdownParser

extension WorkspaceModel {
    func goBack() { navigate { $0.goBack(isAvailable: $1) } }
    func goForward() { navigate { $0.goForward(isAvailable: $1) } }

    private func navigate(_ move: (inout NavigationHistory, (String) -> Bool) -> NavigationHistory.Step?) {
        guard !isChangingFiles else { return }
        let saved = navigationHistory
        let listed = Dictionary(files.map { ($0.relativePath, $0) }, uniquingKeysWith: { first, _ in first })
        guard let step = move(&navigationHistory, { listed[$0] != nil }), let file = listed[step.path] else {
            navigationHistory = saved
            return
        }
        select(file)
        guard selection == file else {
            navigationHistory = saved  // an unsaved-edits question is open, or the file could not open
            return
        }
        if step.skipped > 0 {
            announceNow(step.skipped == 1 ? "Skipped 1 file that is no longer there."
                                          : "Skipped \(step.skipped) files that are no longer there.")
        }
    }
}
