// covers: AC-SVG-001
// covers: AC-SVG-002
import XCTest
@testable import IYAL

final class SvgSanitizerTests: XCTestCase {
    private func clean(_ source: String) -> SvgSanitizer.Result { SvgSanitizer.sanitize(source) }

    func testPlainShapesAndTextPass() throws {
        let source = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><rect x=\"1\" y=\"1\" width=\"4\" height=\"4\" fill=\"#f00\"/><text x=\"1\" y=\"9\">Hi &amp; bye</text></svg>"
        let result = clean(source)
        XCTAssertEqual(result.svg, "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 10 10\"><rect x=\"1\" y=\"1\" width=\"4\" height=\"4\" fill=\"#f00\"/><text x=\"1\" y=\"9\">Hi &amp; bye</text></svg>")
        XCTAssertEqual(result.removedCount, 0)
    }

    func testScriptsAndEventHandlersAreLeftOut() throws {
        let result = clean("<svg onload=\"alert(1)\"><script>alert(1)</script><circle r=\"3\" onclick=\"x()\"/></svg>")
        let svg = try XCTUnwrap(result.svg)
        XCTAssertFalse(svg.contains("script"))
        XCTAssertFalse(svg.contains("alert"))
        XCTAssertFalse(svg.contains("onclick"))
        XCTAssertFalse(svg.contains("onload"))
        XCTAssertTrue(svg.contains("<circle r=\"3\"/>"))
        XCTAssertTrue(result.removed.contains("<script>"))
    }

    func testLinksPicturesStylesheetsAndForeignContentAreLeftOutWithTheirChildren() throws {
        let source = "<svg><a href=\"https://x.test\"><rect width=\"1\" height=\"1\"/></a><image href=\"https://x.test/a.png\"/><style>@import 'x';</style><foreignObject><div><script>1</script></div></foreignObject><use href=\"#a\"/><path d=\"M0 0\"/></svg>"
        let svg = try XCTUnwrap(clean(source).svg)
        XCTAssertEqual(svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><path d=\"M0 0\"/></svg>")
    }

    func testAttributesWithOtherPlacesAreDropped() throws {
        let source = "<svg><rect fill=\"url(https://x.test/a.svg#p)\" stroke=\"url(#ok)\" width=\"javascript:1\" x=\"1\" xlink:href=\"//evil\"/></svg>"
        let svg = try XCTUnwrap(clean(source).svg)
        XCTAssertEqual(svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect stroke=\"url(#ok)\" x=\"1\"/></svg>")
    }

    func testEscapedTricksAreSeenAsTheyAre() throws {
        let source = "<svg><rect fill=\"&#117;rl(http://evil.test/x)\" stroke=\"&#106;avascript:alert(1)\" x=\"2\"/></svg>"
        XCTAssertEqual(clean(source).svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect x=\"2\"/></svg>")
    }

    func testStyleAttributeKeepsOnlyTheShortListOfLooks() throws {
        let source = "<svg><rect style=\"fill:#00f; background:url(http://evil.test/a); stroke-width:2; behavior:url(x.htc)\"/></svg>"
        let result = clean(source)
        XCTAssertEqual(result.svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><rect style=\"fill:#00f;stroke-width:2\"/></svg>")
        XCTAssertTrue(result.removed.contains("style="))
    }

    func testDoctypeAndEntityDeclarationsAreNeverRead() throws {
        let source = "<?xml version=\"1.0\"?><!DOCTYPE svg [<!ENTITY a \"aaaaaaaa\"><!ENTITY b \"&a;&a;&a;&a;\">]><svg><text>&b;</text></svg>"
        let result = clean(source)
        XCTAssertEqual(result.svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><text></text></svg>")
    }

    func testNotAnSVGOrBrokenTextShowsNothing() {
        XCTAssertEqual(clean("<html><body/></html>").refusal, .notSVG)
        XCTAssertEqual(clean("hello").refusal, .notSVG)
        XCTAssertEqual(clean("<svg><g></svg>").refusal, .notSVG)
        XCTAssertEqual(clean("<svg><rect").refusal, .notSVG)
        XCTAssertNil(clean("<svg><rect").svg)
    }

    func testLimits() {
        XCTAssertEqual(clean("<svg>" + String(repeating: "<g>", count: 70) + String(repeating: "</g>", count: 70) + "</svg>").refusal, .tooDeep)
        XCTAssertEqual(clean("<svg>" + String(repeating: "<g/>", count: 20_001) + "</svg>").refusal, .tooManyParts)
        XCTAssertEqual(clean("<svg>" + String(repeating: " ", count: 2_100_000) + "</svg>").refusal, .tooBig)
    }

    func testTamilTextAndCDATAAreKept() throws {
        let source = "<svg><text x=\"1\">தமிழ் <![CDATA[a < b]]></text></svg>"
        XCTAssertEqual(clean(source).svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><text x=\"1\">தமிழ் a &lt; b</text></svg>")
    }

    func testGradientsAreKeptWithLocalReferencesOnly() throws {
        let source = "<svg><defs><linearGradient id=\"g\"><stop offset=\"0\" stop-color=\"red\"/></linearGradient></defs><rect fill=\"url(#g)\" width=\"5\" height=\"5\"/></svg>"
        let result = clean(source)
        XCTAssertEqual(result.svg, "<svg xmlns=\"http://www.w3.org/2000/svg\"><defs><linearGradient id=\"g\"><stop offset=\"0\" stop-color=\"red\"/></linearGradient></defs><rect fill=\"url(#g)\" width=\"5\" height=\"5\"/></svg>")
        XCTAssertEqual(result.removedCount, 0)
    }

    func testReportCapsTheNames() {
        let parts = (0..<50).map { "<bad\($0)/>" }.joined()
        let result = clean("<svg>\(parts)</svg>")
        XCTAssertEqual(result.removedCount, 50)
        XCTAssertEqual(result.removed.count, SvgSanitizer.maxReported)
    }

    func testCaptionOnlyWhenSomethingWasLeftOut() {
        XCTAssertNil(SvgSanitizer.caption(for: clean("<svg><rect/></svg>")))
        XCTAssertNotNil(SvgSanitizer.caption(for: clean("<svg><script/></svg>")))
        XCTAssertNil(SvgSanitizer.caption(for: clean("nope")))
        XCTAssertEqual(SvgSanitizer.refusalText(.tooBig), "This SVG is too big to show.")
    }
}
