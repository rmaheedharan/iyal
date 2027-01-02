// covers: AC-DOC-003
// covers: AC-DOC-004
// EXPORT-2 (FR-EXP-003, EXPORT-IMG-001): the HTML export writes local pictures into the page as data, within limits.
// No remote picture is fetched, SVG goes through the allow-list first, and the page rule only widens when needed.
import XCTest
@testable import IYAL

final class HTMLPictureEmbedderTests: XCTestCase {
    private let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0])
    private let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0])
    private let gif = Data("GIF89a".utf8) + Data([0, 0])
    private let webp = Data("RIFF".utf8) + Data([0, 0, 0, 0]) + Data("WEBP".utf8)
    private let svg = Data("<?xml version=\"1.0\"?>\n<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\" fill=\"red\"/></svg>".utf8)

    private func page(_ markdown: String, files: [String: Data], limits: HTMLPictureEmbedder.Limits = .init()) -> (html: String, embedder: HTMLPictureEmbedder) {
        let embedder = HTMLPictureEmbedder(limits: limits) { files[$0] }
        let html = PreviewHTML.page(for: MarkdownPreviewModel.document(from: markdown), title: "a.md", pictures: embedder)
        return (html, embedder)
    }

    func testAPngIsWrittenAsDataAndThePageRuleWidensOnlyForImages() {
        let r = page("![Logo](logo.png)", files: ["logo.png": png])
        XCTAssertTrue(r.html.contains("<img src=\"data:image/png;base64,\(png.base64EncodedString())\" alt=\"Logo\">"))
        XCTAssertTrue(r.html.contains("default-src 'none'; style-src 'unsafe-inline'; img-src data:"))
        XCTAssertEqual(r.embedder.embedded, 1)
        XCTAssertFalse(r.html.contains("<script"))
    }

    func testWithoutAnEmbedderOrWithoutPicturesThePageRuleIsUnchanged() {
        let plain = PreviewHTML.page(for: MarkdownPreviewModel.document(from: "![x](logo.png)"), title: "a.md")
        XCTAssertTrue(plain.contains("[Picture: x]"))
        XCTAssertFalse(plain.contains("img-src"))
        XCTAssertFalse(plain.contains("<img"))
        let none = page("Just text", files: [:])
        XCTAssertFalse(none.html.contains("img-src"))
    }

    func testTheKindIsDecidedByTheBytesNotTheName() {
        XCTAssertEqual(HTMLPictureEmbedder.kind(of: png), .png)
        XCTAssertEqual(HTMLPictureEmbedder.kind(of: jpeg), .jpeg)
        XCTAssertEqual(HTMLPictureEmbedder.kind(of: gif), .gif)
        XCTAssertEqual(HTMLPictureEmbedder.kind(of: webp), .webp)
        XCTAssertEqual(HTMLPictureEmbedder.kind(of: svg), .svg)
        XCTAssertNil(HTMLPictureEmbedder.kind(of: Data("<html><body>hi</body></html>".utf8)))
        XCTAssertNil(HTMLPictureEmbedder.kind(of: Data("not a picture".utf8)))
        // A web page called photo.png is not a picture.
        let r = page("![x](photo.png)", files: ["photo.png": Data("<html><script>alert(1)</script></html>".utf8)])
        XCTAssertTrue(r.html.contains("[Picture: x]"))
        XCTAssertFalse(r.html.contains("img-src"))
    }

    func testRemoteDataAndFileSourcesAreNeverReadOrWritten() {
        var asked: [String] = []
        let embedder = HTMLPictureEmbedder { asked.append($0); return self.png }
        for source in ["https://example.com/a.png", "//example.com/a.png", "data:image/png;base64,AAAA", "file:///etc/passwd", "javascript:alert(1)", "http://x/y.png"] {
            XCTAssertEqual(embedder.dataURI(for: source), .failure(.notLocal), source)
        }
        XCTAssertTrue(asked.isEmpty)
        XCTAssertNil(embedder.summaryNote, "web pictures staying as text is the normal case, not a problem to report")
    }

    func testSVGGoesThroughTheAllowListFirst() {
        let evil = Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><script>alert(1)</script><rect onload=\"x()\" width=\"5\" height=\"5\"/><image href=\"https://evil.example/a.png\"/></svg>".utf8)
        let r = page("![d](d.svg)", files: ["d.svg": evil])
        XCTAssertEqual(r.embedder.embedded, 1)
        let base64 = r.html.components(separatedBy: "data:image/svg+xml;base64,").last?.components(separatedBy: "\"").first ?? ""
        let decoded = String(decoding: Data(base64Encoded: base64) ?? Data(), as: UTF8.self)
        XCTAssertFalse(decoded.contains("script"))
        XCTAssertFalse(decoded.contains("onload"))
        XCTAssertFalse(decoded.contains("evil.example"))
        XCTAssertTrue(decoded.contains("<rect"))
    }

    func testAnSVGTheSanitizerRefusesStaysAsText() {
        var deep = "<svg>"
        for _ in 0..<(SvgSanitizer.maxDepth + 5) { deep += "<g>" }
        let r = page("![d](d.svg)", files: ["d.svg": Data(deep.utf8)])
        XCTAssertEqual(r.embedder.embedded, 0)
        XCTAssertTrue(r.html.contains("[Picture: d]"))
        XCTAssertNotNil(r.embedder.summaryNote)
    }

    func testOnePictureOverTheLimitStaysAsTextAndTheOthersAreKept() {
        let big = png + Data(repeating: 1, count: 2_000)
        var limits = HTMLPictureEmbedder.Limits()
        limits.maxPictureBytes = 1_000
        let r = page("![a](big.png)\n\n![b](small.png)", files: ["big.png": big, "small.png": png], limits: limits)
        XCTAssertEqual(r.embedder.embedded, 1)
        XCTAssertTrue(r.html.contains("[Picture: a]"))
        XCTAssertTrue(r.html.contains("alt=\"b\""))
        XCTAssertTrue(r.html.contains("One picture is shown as text"))
    }

    func testTheTotalSizeAndTheCountAreLimited() {
        var limits = HTMLPictureEmbedder.Limits()
        limits.maxTotalBytes = png.count * 2
        let r = page("![a](1.png)\n\n![b](2.png)\n\n![c](3.png)", files: ["1.png": png, "2.png": png, "3.png": png], limits: limits)
        XCTAssertEqual(r.embedder.embedded, 2)
        XCTAssertEqual(r.embedder.skipped, [.pageFull])
        limits = HTMLPictureEmbedder.Limits()
        limits.maxPictures = 1
        let r2 = page("![a](1.png)\n\n![b](2.png)", files: ["1.png": png, "2.png": png], limits: limits)
        XCTAssertEqual(r2.embedder.embedded, 1)
        XCTAssertTrue(r2.html.contains("One picture is shown as text"))
    }

    func testAMissingPictureStaysAsText() {
        let r = page("![gone](nothing.png)", files: [:])
        XCTAssertTrue(r.html.contains("[Picture: gone]"))
        XCTAssertEqual(r.embedder.skipped, [.unreadable])
        XCTAssertFalse(r.html.contains("img-src"))
    }

    func testAltAndTitleAreEscapedAndTamilIsKept() {
        let r = page("![\"><script>x</script> தமிழ்](a.png \"t\")", files: ["a.png": png])
        XCTAssertFalse(r.html.contains("<script"))
        XCTAssertTrue(r.html.contains("தமிழ்"))
    }

    func testPicturesInsideQuotesAndCalloutsAreEmbedded() {
        let r = page("> ![q](a.png)\n\n> [!NOTE]\n> ![n](a.png)", files: ["a.png": png])
        XCTAssertGreaterThanOrEqual(r.embedder.embedded, 1)
    }

    func testABigPageOfPicturesStaysInTheTimeBudget() {
        var md = ""
        for i in 0..<200 { md += "![p\(i)](a.png)\n\n" }
        let start = ProcessInfo.processInfo.systemUptime
        let r = page(md, files: ["a.png": png])
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 5.0)
        XCTAssertEqual(r.embedder.embedded, 50)
    }
}
