// covers: AC-DOC-003
// PREVIEW-2: Export as PDF makes a real PDF with real text, more pages for long documents, and the page maths is right.
import PDFKit
import XCTest
@testable import IYAL

@MainActor
final class PreviewPDFExporterTests: XCTestCase {
    private let letter = CGSize(width: 612, height: 792)

    func testPageCount() {
        XCTAssertEqual(PreviewPDFExporter.pageCount(contentHeight: 0, pageContentHeight: 684), 1)
        XCTAssertEqual(PreviewPDFExporter.pageCount(contentHeight: 100, pageContentHeight: 684), 1)
        XCTAssertEqual(PreviewPDFExporter.pageCount(contentHeight: 684, pageContentHeight: 684), 1)
        XCTAssertEqual(PreviewPDFExporter.pageCount(contentHeight: 684.5, pageContentHeight: 684), 2)
        XCTAssertEqual(PreviewPDFExporter.pageCount(contentHeight: 1400, pageContentHeight: 684), 3)
        XCTAssertEqual(PreviewPDFExporter.pageCount(contentHeight: .infinity, pageContentHeight: 684), 1)
    }

    func testShortDocumentGivesOnePageWithItsText() throws {
        let text = "# Report Title\n\nHello world.\n\n| a | b |\n|--|--|\n| cellone | celltwo |\n"
        let data = try XCTUnwrap(PreviewPDFExporter.pdfData(text: text, documentURL: nil, workspaceRoot: nil, paperSize: letter))
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(pdf.pageCount, 1)
        let all = pdf.string ?? ""
        XCTAssertTrue(all.contains("Report Title"), all)
        XCTAssertTrue(all.contains("Hello world"), all)
        XCTAssertTrue(all.contains("cellone"), all)
        let box = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox)
        XCTAssertEqual(box.size.width, 612, accuracy: 0.5)
        XCTAssertEqual(box.size.height, 792, accuracy: 0.5)
    }

    func testLongDocumentGivesSeveralPages() throws {
        let text = (1...120).map { "Paragraph number \($0) with some words to fill a line of text." }.joined(separator: "\n\n")
        let data = try XCTUnwrap(PreviewPDFExporter.pdfData(text: text, documentURL: nil, workspaceRoot: nil, paperSize: letter))
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertGreaterThan(pdf.pageCount, 1)
    }

    func testTooLargeDocumentGivesNoPDF() {
        let big = String(repeating: "x", count: MarkdownPreviewModel.maxUnits + 1)
        XCTAssertNil(PreviewPDFExporter.pdfData(text: big, documentURL: nil, workspaceRoot: nil, paperSize: letter))
    }
}
