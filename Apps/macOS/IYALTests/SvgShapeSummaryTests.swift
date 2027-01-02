// covers: AC-SVG-001
import XCTest
@testable import IYAL

/// R6-17: the rows of simple shapes for the SVG inspector.
final class SvgShapeSummaryTests: XCTestCase {
    private func texts(_ svg: String) -> [String] { SvgShapeSummary.rows(from: svg).map(\.text) }

    func testShapesAreListedInFileOrder() {
        let svg = "<svg><rect x=\"10\" y=\"10\" width=\"40\" height=\"20\"/><circle cx=\"5\" cy=\"6\" r=\"3\"/><ellipse cx=\"1\" cy=\"2\" rx=\"4\" ry=\"2\"/><line x1=\"0\" y1=\"0\" x2=\"9\" y2=\"9\"/><text x=\"7\" y=\"8\">hi</text></svg>"
        XCTAssertEqual(texts(svg), [
            "Rectangle 40 x 20 at 10, 10", "Circle radius 3 at 5, 6", "Ellipse 4 x 2 at 1, 2",
            "Line from 0, 0 to 9, 9", "Text at 7, 8",
        ])
    }

    func testARectWithRxIsDescribed() {
        XCTAssertEqual(texts("<svg><rect width=\"40\" height=\"20\" rx=\"4\"/></svg>"), ["Rectangle 40 x 20 at 0, 0, rounded corners"])
    }

    func testAPathIsListedAsNotEditableAndOtherElementsAreLeftOut() {
        let rows = SvgShapeSummary.rows(from: "<svg><g><path d=\"M0 0\"/><polygon points=\"0,0\"/></g></svg>")
        XCTAssertEqual(rows.map(\.text), ["Path (not editable)"])
        XCTAssertEqual(rows.map(\.isEditable), [false])
    }

    func testPxIsReadAndOtherUnitsStayAsWritten() {
        XCTAssertEqual(texts("<svg><rect width=\"40px\" height=\"50%\" x=\"2mm\" y=\"1em\"/></svg>"), ["Rectangle 40 x 50% at 2mm, 1em"])
        XCTAssertEqual(SvgShapeSummary.show("12px", missing: "?"), "12")
        XCTAssertEqual(SvgShapeSummary.show(nil, missing: "?"), "?")
        XCTAssertEqual(SvgShapeSummary.show("  ", missing: "?"), "?")
    }

    func testMissingSizesAreShownAsQuestionMarks() {
        XCTAssertEqual(texts("<svg><rect/><circle/></svg>"), ["Rectangle ? x ? at 0, 0", "Circle radius ? at 0, 0"])
    }

    func testSingleQuotesAndAGreaterThanInAValueAreRead() {
        XCTAssertEqual(texts("<svg><rect width='40' height=\"2\" data-x=\"a>b\" x=\"3\" y=\"4\"/></svg>"), ["Rectangle 40 x 2 at 3, 4"])
    }

    func testTheIndexIsThePlaceAmongAllElements() {
        let rows = SvgShapeSummary.rows(from: "<svg><g/><rect width=\"1\" height=\"1\"/></svg>")
        XCTAssertEqual(rows.first?.index, 2)
    }

    func testBrokenTextNeverCrashes() {
        for text in ["", "<rect", "<rect width=", "<rect width=\"", "<<>>", "<svg><rect width=\"1\" height"] { _ = SvgShapeSummary.rows(from: text) }
    }
}
