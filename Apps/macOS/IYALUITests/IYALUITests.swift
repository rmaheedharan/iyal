// covers: ENG-BOOT-001
import XCTest

final class IYALUITests: XCTestCase {
    @MainActor
    func testLaunchShowsWindow() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        // A fresh window, not the folder a person last opened on this Mac (SHIP-07 reopens it at launch).
        app.launchArguments += ["-IYALRestoreLastFolder", "NO"]
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 20), "No window appeared")
        XCTAssertEqual(window.title, "IYAL")
    }
}
