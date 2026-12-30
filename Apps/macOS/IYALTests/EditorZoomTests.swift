// covers: AC-UX-004
// covers: AC-UX-006
// ZOOM-1: steps, limits, rounding and the saved value of the editor zoom.
import XCTest
@testable import IYAL

final class EditorZoomTests: XCTestCase {
    func testZoomInAndOutMoveOneStepFromActualSize() {
        XCTAssertEqual(EditorZoom.zoomedIn(from: 1.0), 1.1)
        XCTAssertEqual(EditorZoom.zoomedOut(from: 1.0), 0.9)
    }

    func testLimitsAreFiftyAndThreeHundredPercent() {
        XCTAssertEqual(EditorZoom.zoomedIn(from: 3.0), 3.0)
        XCTAssertEqual(EditorZoom.zoomedOut(from: 0.5), 0.5)
        XCTAssertEqual(EditorZoom.clamped(10), 3.0)
        XCTAssertEqual(EditorZoom.clamped(0.1), 0.5)
    }

    func testAValueBetweenStopsMovesToTheNextStop() {
        XCTAssertEqual(EditorZoom.zoomedIn(from: 1.05), 1.1)
        XCTAssertEqual(EditorZoom.zoomedOut(from: 1.05), 1.0)
    }

    func testPercentIsRoundedToWholeNumbers() {
        XCTAssertEqual(EditorZoom.percent(0.67), 67)
        XCTAssertEqual(EditorZoom.percent(1.0), 100)
        XCTAssertEqual(EditorZoom.percent(2.999), 300)
    }

    func testEveryStopIsInRangeAndInOrder() {
        XCTAssertEqual(EditorZoom.steps, EditorZoom.steps.sorted())
        XCTAssertEqual(EditorZoom.steps.first, EditorZoom.minimum)
        XCTAssertEqual(EditorZoom.steps.last, EditorZoom.maximum)
        XCTAssertTrue(EditorZoom.steps.contains(EditorZoom.actualSize))
    }

    func testSavedValueRoundTripsAndBadValuesFallBackToActualSize() {
        let name = "EditorZoomTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(EditorZoom.saved(in: defaults), 1.0)
        EditorZoom.save(1.5, in: defaults)
        XCTAssertEqual(EditorZoom.saved(in: defaults), 1.5)
        defaults.set(9.0, forKey: EditorZoom.key)
        XCTAssertEqual(EditorZoom.saved(in: defaults), 1.0)
        defaults.set(0.0, forKey: EditorZoom.key)
        XCTAssertEqual(EditorZoom.saved(in: defaults), 1.0)
        defaults.set(Double.nan, forKey: EditorZoom.key)
        XCTAssertEqual(EditorZoom.saved(in: defaults), 1.0)
        defaults.set("big", forKey: EditorZoom.key)
        XCTAssertEqual(EditorZoom.saved(in: defaults), 1.0)
    }

    func testNotANumberIsActualSize() {
        XCTAssertEqual(EditorZoom.clamped(.nan), 1.0)
        XCTAssertEqual(EditorZoom.zoomedIn(from: .nan), 1.1)
    }
}
