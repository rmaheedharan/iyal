import XCTest

final class IYALUITests: XCTestCase {
    @MainActor
    func testLaunchShowsWindow() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 20), "No window appeared")
        // Recorded as evidence of window-title readability (SPK-TOOL-01).
        print("SPK-TOOL-01 window title: \(window.title)")
        XCTAssertEqual(window.title, "IYAL Spike")
    }
}
