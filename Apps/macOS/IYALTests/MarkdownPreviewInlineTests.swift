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
