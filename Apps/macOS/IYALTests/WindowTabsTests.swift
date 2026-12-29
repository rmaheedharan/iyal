// covers: AC-WORK-016
// TABS-1 (UXC-TABS-01-T01): windows of one workspace folder share one tab identity; other folders never do.
import XCTest
@testable import IYAL

@MainActor
final class WindowTabsTests: XCTestCase {
    func testOneFolderGivesOneIdentityWhateverWayItIsWritten() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("tabs-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let folder = base.appendingPathComponent("Notes", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let link = base.appendingPathComponent("Link")
        try fm.createSymbolicLink(at: link, withDestinationURL: folder)
        let a = WindowTabs.identifier(for: folder)
        XCTAssertEqual(a, WindowTabs.identifier(for: URL(fileURLWithPath: folder.path + "/")))
        XCTAssertEqual(a, WindowTabs.identifier(for: link))
        XCTAssertEqual(a, WindowTabs.identifier(for: folder.appendingPathComponent("../Notes")))
    }

    func testDifferentFoldersNeverShareAnIdentity() {
        XCTAssertNotEqual(WindowTabs.identifier(for: URL(fileURLWithPath: "/tmp/a")), WindowTabs.identifier(for: URL(fileURLWithPath: "/tmp/b")))
        XCTAssertNotEqual(WindowTabs.identifier(for: URL(fileURLWithPath: "/tmp/a")), WindowTabs.identifier(for: URL(fileURLWithPath: "/tmp/a2")))
    }
}
