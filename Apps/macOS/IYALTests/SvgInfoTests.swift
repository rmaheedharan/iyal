// covers: AC-SVG-001
// covers: AC-SVG-002
import XCTest
@testable import IYAL

/// R3-VIS-4: the facts about an SVG: size, viewBox, previewable, scripts removed.
final class SvgInfoTests: XCTestCase {
    private func info(_ svg: String) -> SvgInfo { SvgInfo.read(svg) }

    func testWidthAndHeightInPixelsAreRead() {
        let i = info("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"120\" height=\"80\"><rect width=\"10\" height=\"10\"/></svg>")
        XCTAssertTrue(i.isPreviewable)
        XCTAssertEqual(i.width, 120)
        XCTAssertEqual(i.height, 80)
        XCTAssertEqual(i.size?.width, 120)
        XCTAssertEqual(i.size?.height, 80)
    }

    func testUnitsAreChangedToPixels() {
        XCTAssertEqual(SvgInfo.length("96px"), 96)
        XCTAssertEqual(SvgInfo.length("72pt"), 96)
        XCTAssertEqual(SvgInfo.length("1in"), 96)
        XCTAssertEqual(SvgInfo.length("10"), 10)
        XCTAssertNil(SvgInfo.length("50%"))
        XCTAssertNil(SvgInfo.length("2em"))
        XCTAssertNil(SvgInfo.length("-5"))
        XCTAssertNil(SvgInfo.length("abc"))
    }

    func testAViewBoxWithoutWidthGivesASize() {
        let i = info("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 200 100\"><rect width=\"1\" height=\"1\"/></svg>")
        XCTAssertEqual(i.viewBox, SvgInfo.ViewBox(minX: 0, minY: 0, width: 200, height: 100))
        XCTAssertEqual(i.size?.width, 200)
        XCTAssertEqual(i.size?.height, 100)
    }

    func testOneLengthAndAViewBoxKeepTheShape() {
        let i = info("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" viewBox=\"0 0 200 100\"><rect width=\"1\" height=\"1\"/></svg>")
        XCTAssertEqual(i.size?.width, 100)
        XCTAssertEqual(i.size?.height, 50)
    }

    func testNoSizeAtAllGivesNoSizeButStillPreviews() {
        let i = info("<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"1\" height=\"1\"/></svg>")
        XCTAssertTrue(i.isPreviewable)
        XCTAssertNil(i.size)
    }

    func testBrokenXMLIsNotPreviewableAndDoesNotCrash() {
        for text in ["", "not xml", "<svg", "<svg><g></svg>", "<html></html>"] {
            let i = info(text)
            XCTAssertFalse(i.isPreviewable, text)
            XCTAssertNotNil(i.reason)
            XCTAssertNil(i.size)
        }
    }

    func testScriptsAreReportedAsRemoved() {
        let i = info("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><script>alert(1)</script><rect width=\"1\" height=\"1\"/></svg>")
        XCTAssertTrue(i.isPreviewable)
        XCTAssertTrue(i.scriptsRemoved)
        XCTAssertFalse(info("<svg xmlns=\"http://www.w3.org/2000/svg\"><rect width=\"1\" height=\"1\"/></svg>").scriptsRemoved)
    }

    func testBadViewBoxesAreIgnored() {
        XCTAssertNil(SvgInfo.viewBox("0 0 0 10"))
        XCTAssertNil(SvgInfo.viewBox("0 0 10"))
        XCTAssertNil(SvgInfo.viewBox("a b c d"))
        XCTAssertEqual(SvgInfo.viewBox("0,0,5,6")?.width, 5)
    }

    func testAnOversizedFileIsNotPreviewable() {
        let big = "<svg xmlns=\"http://www.w3.org/2000/svg\">" + String(repeating: "<rect width=\"1\" height=\"1\"/>", count: 80_000) + "</svg>"
        XCTAssertFalse(info(big).isPreviewable)
    }
}
