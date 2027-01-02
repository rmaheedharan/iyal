// covers: AC-SVG-004
import XCTest
@testable import IYAL

/// R3-VIS-5: the list of elements, each marked editable or kept.
final class SvgInventoryTests: XCTestCase {
    func testTheKnownShapesAreEditableAndTheRestAreKept() {
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"><g><rect/><circle/><ellipse/><line/><path/><text>a</text></g><polygon/><image/><filter/></svg>"
        let inv = SvgInventory.read(svg)
        XCTAssertEqual(inv.items.map(\.name), ["svg", "g", "rect", "circle", "ellipse", "line", "path", "text", "polygon", "image", "filter"])
        XCTAssertEqual(inv.editableCount, 7)
        XCTAssertEqual(inv.keptCount, 4)
        XCTAssertTrue(inv.items.first { $0.name == "polygon" }?.isEditable == false)
    }

    func testNamespacedAndUnknownElementsAreKept() {
        let svg = "<svg xmlns:inkscape=\"http://www.inkscape.org\"><inkscape:foo a=\"1\"/><svg:rect/><sodipodi:namedview/><custom-thing/></svg>"
        let inv = SvgInventory.read(svg)
        XCTAssertEqual(inv.items.dropFirst().map(\.isEditable), [false, false, false, false])
        XCTAssertEqual(inv.items.dropFirst().map(\.name), ["inkscape:foo", "svg:rect", "sodipodi:namedview", "custom-thing"])
    }

    func testCountsAreStableAndSorted() {
        let svg = "<svg><rect/><circle/><rect/><path/><rect/></svg>"
        let a = SvgInventory.read(svg).counts
        let b = SvgInventory.read(svg).counts
        XCTAssertEqual(a.map(\.name), ["circle", "path", "rect", "svg"])
        XCTAssertEqual(a.map(\.count), [1, 1, 3, 1])
        XCTAssertEqual(a.map(\.name), b.map(\.name))
    }

    func testCommentsCDATAProcessingAndClosingTagsAreNotElements() {
        let svg = "<?xml version=\"1.0\"?><!DOCTYPE svg><svg><!-- <rect/> --><![CDATA[ <circle/> ]]><g></g></svg>"
        XCTAssertEqual(SvgInventory.read(svg).items.map(\.name), ["svg", "g"])
    }

    func testAGreaterThanSignInAQuotedValueDoesNotEndTheTag() {
        let svg = "<svg><rect data-x=\"a > b\" width=\"1\"/><circle/></svg>"
        XCTAssertEqual(SvgInventory.read(svg).items.map(\.name), ["svg", "rect", "circle"])
    }

    func testScriptAndStyleTextIsNotMarkup() {
        let svg = "<svg><script>var a = '<rect/>';</script><style>.a > b { }</style><rect/></svg>"
        let inv = SvgInventory.read(svg)
        XCTAssertEqual(inv.items.map(\.name), ["svg", "script", "style", "rect"])
        XCTAssertFalse(inv.items[1].isEditable)
    }

    func testBrokenTextNeverCrashes() {
        for text in ["", "<", "<svg", "<svg a=\"", "<<<>>>", "<!--", "<![CDATA[", "plain text", "<svg><g"] {
            _ = SvgInventory.read(text)
        }
        XCTAssertEqual(SvgInventory.read("plain text").items.count, 0)
    }

    func testTheInputIsNeverChangedAndTamilTextIsFine() {
        let svg = "<svg><text>இயல்</text><rect/></svg>"
        let copy = svg
        let inv = SvgInventory.read(svg)
        XCTAssertEqual(svg, copy)
        XCTAssertEqual(inv.items.map(\.name), ["svg", "text", "rect"])
    }

    func testAHugeListStopsAtTheLimit() {
        let svg = "<svg>" + String(repeating: "<rect/>", count: SvgInventory.maxElements + 5) + "</svg>"
        let inv = SvgInventory.read(svg)
        XCTAssertTrue(inv.isTruncated)
        XCTAssertEqual(inv.items.count, SvgInventory.maxElements)
    }

    func testAHugeCommentIsSkippedQuickly() {
        let svg = "<svg><!--" + String(repeating: "x", count: 2_000_000) + "--><rect/></svg>"
        let start = Date()
        let inv = SvgInventory.read(svg)
        XCTAssertEqual(inv.items.map(\.name), ["svg", "rect"])
        XCTAssertLessThan(Date().timeIntervalSince(start), 5.0)
    }
}
