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
        // The document and the workspace the user chose the files for: the Markdown is typed only if they are still open.
        let chosenDocument = selection?.url
        let chosenRoot = root
        let documentFolder = (relative as NSString).deletingLastPathComponent
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                AssetImporter.importFiles(urls, workspaceRoot: root, documentFolder: documentFolder)
            }.value
            guard let self else { return }
            let same = self.selection?.url == chosenDocument && self.root == chosenRoot
            if !result.copied.isEmpty {
                if same {
                    tools.insertTyped(result.copied.map(\.markdown).joined(separator: "\n"))
                } else {
                    showNotice("The document changed, so the links were not typed. The files are in the \u{201C}\(result.folderName)\u{201D} folder.")
                    return
                }
            }
            let missed = result.failed.count + result.refused.count
            if missed > 0 {
                let why = result.failed.first?.reason ?? "A folder cannot be added."
                showNotice(missed == 1 ? "One file was not added. \(why)" : "\(missed) files were not added. \(why)")
            }
        }
    }
}
