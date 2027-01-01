// DOCX-F1 (FR-EXP-004, TD018-DOCX-001): File > Export as Word Document... (Mac only part; the file itself is made by
// `DocxExport` in the document engine, which has Linux tests).
//
// Reads the text of the open document (also unsaved edits) and local pictures inside the open folder; asks where to save
// and writes one .docx file there. Nothing else is written and the document is not changed. Web pictures are never
// fetched. If some parts could only be shown in a simpler way, one message lists them.
import AppKit
import MarkdownParser
import UniformTypeIdentifiers

extension WorkspaceModel {
    /// The default name of the Word file: the document name with `.docx`.
    var wordExportName: String {
        guard let url = selection?.url else { return "Document.docx" }
        return ExportFileName.suggested(for: url.lastPathComponent, format: .docx)
    }

    func exportAsWordDocument() {
        guard selectionIsMarkdown, let file = selection else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        panel.nameFieldStringValue = wordExportName
        panel.canCreateDirectories = true
        panel.message = "Export \u{201C}\(file.url.lastPathComponent)\u{201D} as a Word document"
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let source = Array(text.utf8)
        let documentURL = file.url
        let workspaceRoot = root
        // The pictures are read inside the open folder only (the same rules as the preview) and the work runs off the
        // main thread, so a big document does not freeze the window.
        Task { [weak self] in
            let outcome: Result<DocxExport.Result, Error> = await Task.detached(priority: .userInitiated) {
                Result {
                    try DocxExport.export(markdown: source) { destinationText in
                        switch PreviewImageLoader.read(source: destinationText, documentURL: documentURL, workspaceRoot: workspaceRoot) {
                        case .data(let data): return [UInt8](data)
                        case .note: return nil
                        }
                    }
                }
            }.value
            guard let self else { return }
            switch outcome {
            case .failure(let error):
                if let known = error as? DocxExport.ExportError, known == .tooBig {
                    self.showExportError("The document is too big to export as a Word document.", title: "Export as Word Document")
                } else {
                    self.showExportError("IYAL could not make the Word document. \(error.localizedDescription)", title: "Export as Word Document")
                }
            case .success(let result):
                do {
                    try Data(result.bytes).write(to: destination, options: .atomic)
                } catch {
                    self.showExportError("IYAL could not save the Word document. \(error.localizedDescription)", title: "Export as Word Document")
                    return
                }
                let lines = result.report.lines
                if !lines.isEmpty {
                    self.showExportError("The Word document was saved. Some parts are shown in a simpler way:\n\n"
                                         + lines.map { "\u{2022} " + $0 }.joined(separator: "\n"),
                                         title: "Export as Word Document")
                }
            }
        }
    }
}
