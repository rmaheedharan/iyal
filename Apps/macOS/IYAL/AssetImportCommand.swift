// NEXT-06 (FR-DOC-007, AC-DOC-004): Edit > Insert Image or File... (Mac only part; the plan and the copy have Linux tests).
//
// Asks for files, copies them into the workspace's `assets` folder with `AssetImporter` (no overwrite, no links
// followed, inside the workspace only), then types the Markdown at the caret like the user typing, so Undo takes the
// text back. The copied files stay (they are ordinary files). Remote data is never involved.
import AppKit

extension WorkspaceModel {
    func insertAssets(using tools: EditorTools) {
        guard selectionIsMarkdown, let root, let relative = selection?.relativePath else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Choose pictures or files to add to this document. Copies go into the \u{201C}assets\u{201D} folder."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        let documentFolder = (relative as NSString).deletingLastPathComponent
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                AssetImporter.importFiles(urls, workspaceRoot: root, documentFolder: documentFolder)
            }.value
            guard let self else { return }
            if !result.copied.isEmpty {
                tools.insertTyped(result.copied.map(\.markdown).joined(separator: "\n"))
            }
            let missed = result.failed.count + result.refused.count
            if missed > 0 {
                showNotice(missed == 1 ? "One file was not added." : "\(missed) files were not added.")
            }
        }
    }
}
