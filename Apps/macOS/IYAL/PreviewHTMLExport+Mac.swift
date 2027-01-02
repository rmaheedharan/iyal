// PREVIEW-9: File > Export as HTML... (Mac only part; the page itself is made by `PreviewHTML`, which has Linux tests).
import AppKit
import UniformTypeIdentifiers

extension WorkspaceModel {
    /// Asks where to save, then writes the HTML page there. Nothing else is written; the document is not changed.
    func exportPreviewAsHTML() {
        guard selectionIsMarkdown, let file = selection else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = ExportFileName.suggested(for: file.url.lastPathComponent, format: .html)
        panel.canCreateDirectories = true
        panel.message = "Export \u{201C}\(file.url.lastPathComponent)\u{201D} as an HTML page"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        // EXPORT-2: local pictures inside the open folder are written into the page as data, within size limits.
        let documentURL = file.url, root = file.root
        let pictures = HTMLPictureEmbedder { source in
            var path = source
            if let cut = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = String(path[..<cut]) }
            path = path.removingPercentEncoding ?? path
            guard !path.isEmpty, !path.contains("\0"),
                  let url = PreviewImagePath.insideWorkspace(path, documentFolder: documentURL.deletingLastPathComponent(), workspaceRoot: root)
            else { return nil }
            return PreviewImageLoader.readRegularFile(at: url, insideRoot: root)
        }
        let page = PreviewHTML.page(for: MarkdownPreviewModel.document(from: text), title: file.url.lastPathComponent, pictures: pictures)
        do {
            try Data(page.utf8).write(to: destination, options: .atomic)
        } catch {
            showExportError("IYAL could not save the HTML page. \(error.localizedDescription)", title: "Export as HTML")
        }
    }
}
