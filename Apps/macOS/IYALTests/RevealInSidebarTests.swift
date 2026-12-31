// covers: AC-WORK-002
// Reveal in Sidebar (R5-09, FR-WS-002): the folders above the open document open, its row is selected, and
// the sidebar is asked to scroll to it. Nothing in the folder changes.
import XCTest
@testable import IYAL

@MainActor
final class RevealInSidebarTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() async throws {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func openModel(_ files: [String: String]) async throws -> WorkspaceModel {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-reveal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        for (rel, text) in files {
            let url = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        return model
    }

    func testFoldersAboveTheOpenFileOpenAndItsRowIsSelected() async throws {
        let model = try await openModel(["a/b/c.md": "# C\n", "a/other.md": "# O\n", "top.md": "# T\n"])
        let file = try XCTUnwrap(model.files.first { $0.relativePath == "a/b/c.md" })
        model.select(file)
        model.expandedFolders = []
        model.sidebarSelection = nil
        let before = model.revealRequest
        XCTAssertTrue(model.canRevealInSidebar)
        model.revealInSidebar()
        XCTAssertEqual(model.expandedFolders, ["a", "a/b"])
        XCTAssertEqual(model.sidebarSelection, "a/b/c.md")
        XCTAssertEqual(model.revealRequest, before + 1)
    }

    func testAFileAtTheTopOpensNoFolder() async throws {
        let model = try await openModel(["a/x.md": "x\n", "top.md": "# T\n"])
        model.select(try XCTUnwrap(model.files.first { $0.relativePath == "top.md" }))
        model.expandedFolders = []
        model.revealInSidebar()
        XCTAssertEqual(model.expandedFolders, [])
        XCTAssertEqual(model.sidebarSelection, "top.md")
    }

    func testOtherOpenFoldersStayOpenAndNothingIsWritten() async throws {
        let model = try await openModel(["a/b/c.md": "# C\n", "z/y.md": "# Y\n"])
        model.select(try XCTUnwrap(model.files.first { $0.relativePath == "a/b/c.md" }))
        model.expandedFolders = ["z"]
        model.revealInSidebar()
        XCTAssertEqual(model.expandedFolders, ["z", "a", "a/b"])
        let root = try XCTUnwrap(model.root)
        let names = try FileManager.default.subpathsOfDirectory(atPath: root.path).sorted()
        XCTAssertEqual(names, ["a", "a/b", "a/b/c.md", "z", "z/y.md"])
    }

    func testWithoutAnOpenFileNothingHappens() async throws {
        let model = try await openModel(["a/x.md": "x\n"])
        model.select(nil)
        XCTAssertFalse(model.canRevealInSidebar)
        let before = model.revealRequest
        model.revealInSidebar()
        XCTAssertEqual(model.revealRequest, before)
        XCTAssertEqual(model.expandedFolders, [])
    }
}
