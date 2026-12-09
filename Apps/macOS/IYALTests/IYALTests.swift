// covers: ENG-BOOT-001
import XCTest
@testable import IYAL

final class IYALTests: XCTestCase {
    func testBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "io.github.rmaheedharan.iyal")
    }
}
