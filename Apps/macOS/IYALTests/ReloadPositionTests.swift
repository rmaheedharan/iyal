// covers: AC-WORK-006
import XCTest
@testable import IYAL

final class ReloadPositionTests: XCTestCase {
    func testCommonPrefixCountsTheSameStart() {
        XCTAssertEqual(ReloadPosition.commonPrefixLength("abc def", "abc xyz"), 4)
        XCTAssertEqual(ReloadPosition.commonPrefixLength("same", "same"), 4)
        XCTAssertEqual(ReloadPosition.commonPrefixLength("", "abc"), 0)
    }

    func testTamilTextIsCountedInUTF16Units() {
        XCTAssertEqual(ReloadPosition.commonPrefixLength("இயல் ஒன்று", "இயல் இரண்டு"), 5)
    }

    func testScrollIsKeptWhenTheChangeIsBelowTheVisibleTop() {
        let old = String(repeating: "line\n", count: 100) + "old end"
        let new = String(repeating: "line\n", count: 100) + "new end, longer"
        XCTAssertTrue(ReloadPosition.keepsScroll(old: old, new: new, topOffset: 200))
    }

    func testScrollIsNotKeptWhenTheChangeIsAboveTheVisibleTop() {
        XCTAssertFalse(ReloadPosition.keepsScroll(old: "# Old title\nbody", new: "# New title\nbody", topOffset: 12))
    }

    func testAnotherFileNeverKeepsTheScroll() {
        XCTAssertFalse(ReloadPosition.keepsScroll(old: "first file text", new: "other file text", topOffset: 5))
        XCTAssertFalse(ReloadPosition.keepsScroll(old: "", new: "text", topOffset: 0))
    }
}
