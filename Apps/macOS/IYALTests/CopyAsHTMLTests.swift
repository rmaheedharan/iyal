// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class CopyAsHTMLTests: XCTestCase {
    func testBoldBecomesStrong() {
        let html = CopyAsHTML.fragment(from: "**a**") ?? ""
        XCTAssertTrue(html.contains("<strong>a</strong>"), html)
        XCTAssertTrue(html.hasPrefix("<p>"), html)
    }

    func testRawScriptIsEscapedAndNeverPassedOn() {
        for text in ["<script>alert(1)</script>", "hello <script>alert(1)</script> there", "<img src=x onerror=alert(1)>"] {
            let html = CopyAsHTML.fragment(from: text) ?? ""
            XCTAssertFalse(html.lowercased().contains("<script"), html)
            XCTAssertFalse(html.contains("<img"), html)
            XCTAssertTrue(html.contains("&lt;"), html)
        }
    }

    func testOnlySafeAddressesBecomeLinks() {
        let html = CopyAsHTML.fragment(from: "[ok](https://a.b) [bad](javascript:alert(1))") ?? ""
        XCTAssertTrue(html.contains("href=\"https://a.b\""), html)
        XCTAssertFalse(html.lowercased().contains("javascript:"), html)
    }

    func testEmptyOrBlankSelectionGivesNothing() {
        XCTAssertNil(CopyAsHTML.fragment(from: ""))
        XCTAssertNil(CopyAsHTML.fragment(from: " \n\t "))
    }

    func testItIsAFragmentNotAPage() {
        let html = CopyAsHTML.fragment(from: "# Title\n\ntext") ?? ""
        for forbidden in ["<html", "<head", "<style", "<body", "<script", "<!DOCTYPE"] {
            XCTAssertFalse(html.contains(forbidden), "\(forbidden) in \(html)")
        }
        XCTAssertTrue(html.contains("<h1"), html)
    }

    func testTamilTextIsKeptAsItIs() {
        let html = CopyAsHTML.fragment(from: "தமிழ் **குறிப்பு**") ?? ""
        XCTAssertTrue(html.contains("தமிழ் <strong>குறிப்பு</strong>"), html)
    }

    func testAVeryLongSelectionIsNotConverted() {
        XCTAssertNil(CopyAsHTML.fragment(from: String(repeating: "a", count: CopyAsHTML.maxUTF16 + 1)))
    }
}
