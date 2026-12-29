// covers: AC-WORK-017
// Pinned documents (FR-WS-006): the store keeps the lists in the app's own storage, never in the workspace, and never
// writes over a file it cannot read.
import XCTest
import MarkdownParser
@testable import IYAL

@MainActor
final class PinnedStoreTests: XCTestCase {
    private func temp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("iyal-pins-\(UUID().uuidString)") }

    func testSaveAndReload() throws {
        let d = temp()
        defer { try? FileManager.default.removeItem(at: d) }
        let folder = URL(fileURLWithPath: "/tmp/iyal-ws-x", isDirectory: true)
        let store = PinnedStore(directory: d)
        var list = PinnedDocuments()
        try list.pin("a.md")
        XCTAssertTrue(store.save(list, for: folder))
        XCTAssertEqual(PinnedStore(directory: d).pins(for: folder).paths, ["a.md"])
    }

    func testADamagedFileIsNeverWrittenOver() throws {
        let d = temp()
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        let file = d.appendingPathComponent(PinnedStore.fileName)
        try Data("{\"version\":9}".utf8).write(to: file)
        var list = PinnedDocuments()
        try list.pin("a.md")
        XCTAssertFalse(PinnedStore(directory: d).save(list, for: URL(fileURLWithPath: "/tmp/iyal-ws-y")))
        XCTAssertEqual(try Data(contentsOf: file), Data("{\"version\":9}".utf8))
    }

    func testNothingIsWrittenInsideTheWorkspace() throws {
        let d = temp(), ws = temp()
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d); try? FileManager.default.removeItem(at: ws) }
        var list = PinnedDocuments()
        try list.pin("a.md")
        _ = PinnedStore(directory: d).save(list, for: ws)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: ws.path), [])
    }
}
