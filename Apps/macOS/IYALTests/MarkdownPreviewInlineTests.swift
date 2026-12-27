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
        let urls = text.runs.compactMap(\.link)
        XCTAssertEqual(urls.count, 3)
        XCTAssertTrue(urls[0].isFileURL)
        XCTAssertTrue(urls[0].path.hasSuffix("/docs/b.md"))
        XCTAssertTrue(urls[1].path.hasSuffix("/c.md"))
        XCTAssertEqual(urls[2].absoluteString, "https://example.com")
        // Without a context only web links stay (as before).
        XCTAssertEqual(PreviewInline.attributed("[one](b.md) [web](https://example.com)").runs.compactMap(\.link).count, 1)
    }
}
