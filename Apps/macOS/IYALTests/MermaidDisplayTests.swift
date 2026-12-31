// covers: AC-DIAG-003
// covers: AC-SVG-002
import XCTest
@testable import IYAL

/// MMD-DRAW-1 follow-up: one shared drawing view, script-free picture views, a small memory of pictures.
final class MermaidDisplayTests: XCTestCase {
    private func picture(_ name: String) -> MermaidPicture {
        MermaidPicture(svg: "<svg id=\"\(name)\"></svg>", width: 100, height: 50)
    }

    func testThePictureMemoryKeepsTheNewestAndDropsTheOldest() {
        var cache = MermaidPictureCache(limit: 2)
        let a = MermaidPictureCache.Key(source: "a", dark: false)
        let b = MermaidPictureCache.Key(source: "b", dark: false)
        let c = MermaidPictureCache.Key(source: "c", dark: false)
        cache.store(picture("a"), for: a)
        cache.store(picture("b"), for: b)
        XCTAssertNotNil(cache.picture(for: a))  // a is used again, so b is now the oldest
        cache.store(picture("c"), for: c)
        XCTAssertEqual(cache.count, 2)
        XCTAssertNotNil(cache.picture(for: a))
        XCTAssertNil(cache.picture(for: b))
        XCTAssertNotNil(cache.picture(for: c))
    }

    func testTheLookIsPartOfTheKey() {
        var cache = MermaidPictureCache()
        cache.store(picture("light"), for: .init(source: "graph TD; A-->B", dark: false))
        XCTAssertNil(cache.picture(for: .init(source: "graph TD; A-->B", dark: true)))
    }

    func testAHugePictureIsNotKept() {
        var cache = MermaidPictureCache()
        let huge = MermaidPicture(svg: String(repeating: "x", count: MermaidPictureCache.maxSvgLength + 1), width: 10, height: 10)
        cache.store(huge, for: .init(source: "a", dark: false))
        XCTAssertEqual(cache.count, 0)
    }

    func testThePicturePageHasNoScriptAndLoadsNothing() {
        let page = MermaidDisplay.page(for: picture("p"))
        XCTAssertTrue(page.contains("script-src 'none'"))
        XCTAssertTrue(page.contains("default-src 'none'"))
        XCTAssertFalse(page.contains("<script"))
        XCTAssertFalse(page.contains("http://"))
        XCTAssertFalse(page.contains("https://"))
        XCTAssertTrue(page.contains("<svg id=\"p\"></svg>"))
        XCTAssertTrue(page.contains("width:100px;height:50px"))
    }

    func testTheDrawingAnswerCarriesThePicture() {
        XCTAssertTrue(MermaidSandbox.bootstrapScript.contains("svg: markup"))
        XCTAssertTrue(MermaidSandbox.bootstrapScript.contains("securityLevel: 'strict'"))
    }
}
