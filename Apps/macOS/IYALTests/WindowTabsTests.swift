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

    /// R01: a new store object (the next start of the app) reads what the last one saved: 3 tabs, order, selected.
    func testThreeTabsComeBackFromTheStoreInOrderAfterARestart() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("tabs-store-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let folder = URL(fileURLWithPath: "/tmp/ws-tabs", isDirectory: true)
        let record = OpenTabsRecord(tabs: ["c.md", "a.md", "sub/b.md"], selected: "a.md")
        OpenTabsStore(directory: dir).save(record, for: folder)
        XCTAssertEqual(OpenTabsStore(directory: dir).record(for: folder), record)
        // Nothing was written into the workspace folder.
        XCTAssertFalse(fm.fileExists(atPath: folder.appendingPathComponent("OpenTabs.json").path))
    }

    /// Yazhini (PR 187): an empty list is never saved over a saved one. The window code saves only a non-empty list.
    func testAnEmptyListNeverReplacesASavedOne() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("tabs-store-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        let folder = URL(fileURLWithPath: "/tmp/ws-tabs", isDirectory: true)
        let record = OpenTabsRecord(tabs: ["a.md"], selected: "a.md")
        OpenTabsStore(directory: dir).save(record, for: folder)
        // At start no window shows a file: there is no list to save, so the saved one stays.
        XCTAssertNil(WindowTabs.snapshot(of: folder))
        XCTAssertEqual(OpenTabsStore(directory: dir).record(for: folder), record)
    }
}
