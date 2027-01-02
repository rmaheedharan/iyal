// PREVIEW-2 (FR-EXP-003 PDF export, first part): File > Export as PDF... draws the formatted preview into a PDF.
//
// It reads the document text (and local images inside the open folder, like the preview) and writes one PDF file to
// the place the user picks in the save panel. It never changes the document. Text stays real text in the PDF.
// Known limit of this first part: a page break can fall in the middle of a line of text.
import AppKit
import SwiftUI

@MainActor
enum PreviewPDFExporter {
    /// Page margin in points (0.75 inch).
    static let margin: CGFloat = 54

    /// The PDF bytes of `text`, or nil when the document is too large to build or the PDF cannot be made.
    static func pdfData(text: String, documentURL: URL?, workspaceRoot: URL?, paperSize: CGSize) -> Data? {
        let document = MarkdownPreviewModel.document(from: text)
        if document.truncated && document.blocks.isEmpty { return nil }
        let contentWidth = paperSize.width - 2 * margin
        let pageContentHeight = paperSize.height - 2 * margin
        guard contentWidth > 50, pageContentHeight > 50 else { return nil }

        let content = VStack(alignment: .leading, spacing: 12) {
            PreviewBlocks(blocks: document.blocks, documentURL: documentURL, workspaceRoot: workspaceRoot)
        }
        .environment(\.previewExporting, true)
        .environment(\.colorScheme, .light)
        .frame(width: contentWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)

        let renderer = ImageRenderer(content: content)
        renderer.proposedSize = ProposedViewSize(width: contentWidth, height: nil)

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var mediaBox = CGRect(origin: .zero, size: paperSize)
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else { return nil }

        var drawn = false
        renderer.render { size, draw in
            let pages = pageCount(contentHeight: size.height, pageContentHeight: pageContentHeight)
            for page in 0..<pages {
                context.beginPDFPage(nil)
                context.saveGState()
                context.clip(to: CGRect(x: margin, y: margin, width: contentWidth, height: pageContentHeight))
                // The drawing has its origin at the bottom left and the top of the content at `size.height`.
                // Page `page` shows the slice that starts `page * pageContentHeight` below the top.
                context.translateBy(x: margin,
                                    y: margin - size.height + CGFloat(page + 1) * pageContentHeight)
                draw(context)
                context.restoreGState()
                context.endPDFPage()
            }
            context.closePDF()
            drawn = true
        }
        return drawn ? data as Data : nil
    }

    /// How many pages hold `contentHeight` points (at least one).
    static func pageCount(contentHeight: CGFloat, pageContentHeight: CGFloat) -> Int {
        guard pageContentHeight > 0, contentHeight.isFinite, contentHeight > 0 else { return 1 }
        // A hair of slack so a content height that is a whole number of pages plus rounding noise adds no empty page.
        return max(1, Int(((contentHeight - 0.01) / pageContentHeight).rounded(.up)))
    }
}

extension WorkspaceModel {
    /// The default name of the PDF: the document name with `.pdf`.
    var pdfExportName: String {
        guard let url = selection?.url else { return "Document.pdf" }
        return ExportFileName.suggested(for: url.lastPathComponent, format: .pdf)
    }

    /// File > Export as PDF... Asks where to save, then writes the PDF there. Nothing else is written.
    func exportPreviewAsPDF() {
        guard selectionIsMarkdown, let file = selection else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = pdfExportName
        panel.canCreateDirectories = true
        panel.message = "Export \u{201C}\(file.url.lastPathComponent)\u{201D} as a PDF"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        let paper = NSPrintInfo.shared.paperSize
        guard let data = PreviewPDFExporter.pdfData(text: text, documentURL: file.url, workspaceRoot: root,
                                                    paperSize: paper) else {
            showExportError("IYAL could not make a PDF of this document.")
            return
        }
        do {
            try data.write(to: destination, options: .atomic)
        } catch {
            showExportError("IYAL could not save the PDF. \(error.localizedDescription)")
        }
    }

    func showExportError(_ message: String, title: String = "Export as PDF") {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}
