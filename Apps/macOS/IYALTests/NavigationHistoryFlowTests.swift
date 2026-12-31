// covers: AC-WORK-016
// Back and Forward in a window (R5-10, FR-WS-004): opening files fills the list, Back and Forward open the files, a deleted
// file is skipped, and nothing is written in the folder.
import XCTest
@testable import IYAL

@MainActor
final class NavigationHistoryFlowTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() async throws {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func openModel(_ names: [String]) async throws -> (WorkspaceModel, URL) {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-nav-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        for name in names { try Data("# \(name)\n".utf8).write(to: dir.appendingPathComponent(name)) }
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        return (model, dir)
    }

    private func open(_ model: WorkspaceModel, _ path: String) throws {
        model.select(try XCTUnwrap(model.files.first { $0.relativePath == path }))
    }

    func testBackAndForwardOpenTheEarlierAndLaterFiles() async throws {
        let (model, _) = try await openModel(["a.md", "b.md", "c.md"])
        try open(model, "a.md"); try open(model, "b.md"); try open(model, "c.md")
        XCTAssertTrue(model.navigationHistory.canGoBack)
        model.goBack()
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertEqual(model.sidebarSelection, "b.md")
        model.goBack()
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertFalse(model.navigationHistory.canGoBack)
        model.goForward()
        XCTAssertEqual(model.selection?.relativePath, "b.md")
        XCTAssertEqual(model.navigationHistory.paths, ["a.md", "b.md", "c.md"])
    }

    func testOpeningAFileAfterBackDropsTheForwardFiles() async throws {
        let (model, _) = try await openModel(["a.md", "b.md", "c.md"])
        try open(model, "a.md"); try open(model, "b.md")
        model.goBack()
        try open(model, "c.md")
        XCTAssertEqual(model.navigationHistory.paths, ["a.md", "c.md"])
        XCTAssertFalse(model.navigationHistory.canGoForward)
    }

    func testADeletedFileIsSkipped() async throws {
        let (model, dir) = try await openModel(["a.md", "b.md", "c.md"])
        try open(model, "a.md"); try open(model, "b.md"); try open(model, "c.md")
        try FileManager.default.removeItem(at: dir.appendingPathComponent("b.md"))
        model.refresh()
        await model.loadTask?.value
        model.goBack()
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertEqual(model.navigationHistory.paths, ["a.md", "c.md"])
    }

    func testANewFolderStartsANewList() async throws {
        let (model, _) = try await openModel(["a.md", "b.md"])
        try open(model, "a.md"); try open(model, "b.md")
        let (other, otherDir) = try await openModel(["x.md"])
        model.open(folder: otherDir)
        await model.loadTask?.value
        XCTAssertEqual(model.navigationHistory.paths, [])
        XCTAssertNotNil(other)
    }

    func testNothingIsWrittenInTheFolder() async throws {
        let (model, dir) = try await openModel(["a.md", "b.md"])
        try open(model, "a.md"); try open(model, "b.md")
        model.goBack(); model.goForward()
        let names = try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(names, ["a.md", "b.md"])
    }
}
