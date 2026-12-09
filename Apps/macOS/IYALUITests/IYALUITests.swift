// covers: ENG-BOOT-001
import XCTest

final class IYALUITests: XCTestCase {
    @MainActor
    func testLaunchShowsWindow() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 20), "No window appeared")
        XCTAssertEqual(window.title, "IYAL")
    }
}
