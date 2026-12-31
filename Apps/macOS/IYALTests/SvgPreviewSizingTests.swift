// covers: AC-SVG-001
import XCTest
@testable import IYAL

/// R4-VIS-2: the size of an SVG in the preview.
final class SvgPreviewSizingTests: XCTestCase {
    private func fit(_ w: Double?, _ h: Double?, _ available: Double, max: Double = 480) -> (Double, Double) {
        let natural: (width: Double, height: Double)? = (w != nil && h != nil) ? (w!, h!) : nil
        let r = SvgPreviewSizing.fit(natural: natural, availableWidth: available, maxHeight: max)
        return (r.width, r.height)
    }

    func testABigPictureIsMadeToFitTheWidthAndKeepsItsShape() {
        let r = fit(2000, 1000, 500)
        XCTAssertEqual(r.0, 500, accuracy: 0.001)
        XCTAssertEqual(r.1, 250, accuracy: 0.001)
    }

    func testASmallPictureIsNeverMadeBigger() {
        let r = fit(100, 50, 500)
        XCTAssertEqual(r.0, 100)
        XCTAssertEqual(r.1, 50)
    }

    func testAMissingOrZeroSizeUsesTheDefault() {
        for r in [fit(nil, nil, 1000), fit(0, 100, 1000), fit(100, 0, 1000), fit(-5, 10, 1000), fit(.nan, 10, 1000)] {
            XCTAssertEqual(r.0, SvgPreviewSizing.defaultSize.width)
            XCTAssertEqual(r.1, SvgPreviewSizing.defaultSize.height)
        }
    }

    func testATallPictureObeysTheMaximumHeight() {
        let r = fit(400, 2000, 1000, max: 480)
        XCTAssertEqual(r.1, 480, accuracy: 0.001)
        XCTAssertEqual(r.0, 96, accuracy: 0.001)
    }

    func testAnUnusableAvailableWidthKeepsTheNaturalWidthWithinTheHeightLimit() {
        let r = fit(200, 100, 0)
        XCTAssertEqual(r.0, 200)
        XCTAssertEqual(r.1, 100)
        let s = fit(200, 100, .infinity)
        XCTAssertEqual(s.0, 200)
    }

    func testAnAbsurdSizeIsCappedAndThenFitted() {
        let r = fit(1e12, 1e12, 600)
        XCTAssertLessThanOrEqual(r.0, 600)
        XCTAssertLessThanOrEqual(r.1, 480)
        XCTAssertEqual(r.0 / r.1, 1, accuracy: 0.001)
    }

    func testTheWidthOfTheColumnIsNeverPassed() {
        for w in stride(from: 10.0, through: 5000.0, by: 370) {
            let r = fit(w, w / 2, 640)
            XCTAssertLessThanOrEqual(r.0, 640.0001)
            XCTAssertLessThanOrEqual(r.1, 480.0001)
        }
    }
}
