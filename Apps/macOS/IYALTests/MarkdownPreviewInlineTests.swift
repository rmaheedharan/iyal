// covers: AC-DOC-003
// PREVIEW-1: unsafe links lose their link in the preview.
import XCTest
@testable import IYAL

final class MarkdownPreviewInlineTests: XCTestCase {
    func testLinksOnlyKeepSafeSchemes() {
        func links(_ md: String) -> [URL] { PreviewInline.attributed(md).runs.compactMap(\.link) }
        XCTAssertEqual(links("[a](https://example.com) [b](mailto:x@y.z)").count, 2)
        XCTAssertTrue(links("[a](file:///etc/passwd) [b](javascript:alert(1)) [c](custom://x)").isEmpty)
        XCTAssertEqual(String(PreviewInline.attributed("**bold** text").characters), "bold text")
    }
}

extension MarkdownPreviewInlineTests {
    func testRelativeLinksToFilesInTheFolderBecomeFileLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("docs"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let context = try XCTUnwrap(PreviewLinkContext(documentURL: root.appendingPathComponent("docs/a.md"), workspaceRoot: root))
        let text = PreviewInline.attributed("[one](b.md) [two](../c.md) [out](../../x.md) [web](https://example.com) [anchor](#top) [bad](file:///etc/passwd)",
                                            links: context)
        // `#top` is a section link of the preview pane (PREVIEW-6), the other kinds are files and web.
        let urls = text.runs.compactMap(\.link).filter { PreviewAnchorURL.slug(of: $0) == nil }
        XCTAssertEqual(text.runs.compactMap(\.link).count, 4)
        XCTAssertEqual(urls.count, 3)
        XCTAssertTrue(urls[0].isFileURL)
        XCTAssertTrue(urls[0].path.hasSuffix("/docs/b.md"))
        XCTAssertTrue(urls[1].path.hasSuffix("/c.md"))
        XCTAssertEqual(urls[2].absoluteString, "https://example.com")
        // Without a context only web links stay (as before).
        XCTAssertEqual(PreviewInline.attributed("[one](b.md) [web](https://example.com)").runs.compactMap(\.link).count, 1)
    }
}

extension MarkdownPreviewInlineTests {
    func testSectionLinksCarryTheirSlug() throws {
        let url = try XCTUnwrap(PreviewAnchorURL.make("தமிழ்-தலைப்பு"))
        XCTAssertEqual(PreviewAnchorURL.slug(of: url), "தமிழ்-தலைப்பு")
        XCTAssertEqual(PreviewAnchorURL.slug(of: try XCTUnwrap(PreviewAnchorURL.make("a-b_c"))), "a-b_c")
        XCTAssertNil(PreviewAnchorURL.slug(of: URL(string: "https://example.com/x")!))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anchors-\(UUID().uuidString)")
        let context = try XCTUnwrap(PreviewLinkContext(documentURL: root.appendingPathComponent("a.md"), workspaceRoot: root))
        let links = PreviewInline.attributed("[go](#my-section)", links: context).runs.compactMap(\.link)
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(PreviewAnchorURL.slug(of: links[0]), "my-section")
    }
}

extension MarkdownPreviewInlineTests {
    func testSectionLinksMatchTheHeadingAnchors() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("anchors2-\(UUID().uuidString)")
        let context = try XCTUnwrap(PreviewLinkContext(documentURL: root.appendingPathComponent("a.md"), workspaceRoot: root))
        let doc = MarkdownPreviewModel.document(from: "# தமிழ் தலைப்பு\n\n## My Section\n\n[tamil](#தமிழ்-தலைப்பு) [upper](#My-Section) [coded](#My%20Section)\n")
        let index = PreviewAnchors.index(of: doc.blocks)
        guard case .paragraph(let text) = doc.blocks.last else { return XCTFail("no paragraph") }
        let slugs = PreviewInline.attributed(text, links: context).runs.compactMap(\.link).compactMap(PreviewAnchorURL.slug(of:))
        XCTAssertEqual(slugs.count, 3)
        for slug in slugs { XCTAssertNotNil(index[slug], slug) }
    }
}
