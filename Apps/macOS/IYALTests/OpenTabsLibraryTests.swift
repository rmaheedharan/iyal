// covers: AC-WORK-006
// TABS-1 (UXC-TABS-01-R01): the file of open tabs. Pure format; nothing is written into a workspace.
import XCTest
@testable import IYAL

final class OpenTabsLibraryTests: XCTestCase {
    func testARecordRoundTripsInOrder() throws {
        var lib = OpenTabsLibrary()
        lib.set(OpenTabsRecord(tabs: ["b.md", "a.md", "\u{0BA4}/c.md"], selected: "a.md"), for: "/ws")
        let back = OpenTabsLibrary.decoded(from: try lib.encoded())
        XCTAssertEqual(back.record(for: "/ws"), OpenTabsRecord(tabs: ["b.md", "a.md", "\u{0BA4}/c.md"], selected: "a.md"))
        XCTAssertNil(back.record(for: "/other"))
    }

    func testAnEmptyRecordForgetsTheFolder() {
        var lib = OpenTabsLibrary()
        lib.set(OpenTabsRecord(tabs: ["a.md"], selected: "a.md"), for: "/ws")
        lib.set(OpenTabsRecord(tabs: [], selected: nil), for: "/ws")
        XCTAssertNil(lib.record(for: "/ws"))
        XCTAssertTrue(lib.order.isEmpty)
    }

    func testTheOldestFolderIsDroppedPastTheLimit() {
        var lib = OpenTabsLibrary()
        for i in 0...OpenTabsLibrary.maxFolders { lib.set(OpenTabsRecord(tabs: ["a.md"], selected: nil), for: "/w\(i)") }
        XCTAssertEqual(lib.folders.count, OpenTabsLibrary.maxFolders)
        XCTAssertNil(lib.record(for: "/w0"))
        XCTAssertNotNil(lib.record(for: "/w\(OpenTabsLibrary.maxFolders)"))
    }

    func testANewerOrDamagedFileIsNotUsedAndNotWrittenOver() {
        let newer = Data(#"{"version":99,"folders":{},"order":[]}"#.utf8)
        XCTAssertFalse(OpenTabsLibrary.isReadable(newer))
        XCTAssertTrue(OpenTabsLibrary.decoded(from: newer).folders.isEmpty)
        XCTAssertFalse(OpenTabsLibrary.isReadable(Data("nope".utf8)))
    }
}
