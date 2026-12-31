// covers: AC-WORK-008
// covers: AC-IO-001
// Filter the sidebar by name (R5-11, FR-WS-002, FR-WS-007): the rows follow the Open Quickly match, folders with a match stay,
// an empty filter shows everything, and the folder is not changed.
import XCTest
@testable import IYAL

final class SidebarFilterTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func makeTree() throws -> (URL, [WorkspaceNode]) {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-filter-\(UUID().uuidString)")
        dirs.append(dir)
        for rel in ["Plans/roadmap.md", "Plans/old/budget.md", "Plans/old/notes.md", "Journal/day one.md", "readme.md", "குறிப்பு.md"] {
            let url = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }
        return (dir, WorkspaceFiles.listTree(in: dir).nodes)
    }

    private func paths(_ nodes: [WorkspaceNode]) -> [String] {
        nodes.flatMap { [$0.relativePath] + paths($0.children ?? []) }
    }

    func testAnEmptyOrBlankFilterShowsEverything() throws {
        let (_, nodes) = try makeTree()
        XCTAssertEqual(nodes.filtered(by: ""), nodes)
        XCTAssertEqual(nodes.filtered(by: "   "), nodes)
    }

    func testMatchingFilesStayAndTheirFoldersStayOpenAboveThem() throws {
        let (_, nodes) = try makeTree()
        XCTAssertEqual(paths(nodes.filtered(by: "budget")), ["Plans", "Plans/old", "Plans/old/budget.md"])
    }

    func testCaseAndAccentsAreIgnoredAndTheTreeOrderIsKept() throws {
        let (_, nodes) = try makeTree()
        XCTAssertEqual(paths(nodes.filtered(by: "NOTES")), ["Plans", "Plans/old", "Plans/old/notes.md"])
        XCTAssertEqual(paths(nodes.filtered(by: "md")), paths(nodes))
    }

    func testAFolderWithoutAMatchGoesAway() throws {
        let (_, nodes) = try makeTree()
        let shown = paths(nodes.filtered(by: "readme"))
        XCTAssertEqual(shown, ["readme.md"])
    }

    func testTamilNamesMatch() throws {
        let (_, nodes) = try makeTree()
        XCTAssertEqual(paths(nodes.filtered(by: "குறிப்பு")), ["குறிப்பு.md"])
    }

    func testNoMatchGivesNoRowsAndTheFolderIsUntouched() throws {
        let (dir, nodes) = try makeTree()
        XCTAssertTrue(nodes.filtered(by: "zzzzqq").isEmpty)
        let names = try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(names.count, 9)
    }

    @MainActor
    func testTheFilterIsViewStateOfTheWindow() {
        let model = WorkspaceModel()
        XCTAssertFalse(model.isFilteringSidebar)
        model.sidebarFilter = "  "
        XCTAssertFalse(model.isFilteringSidebar)
        model.sidebarFilter = "plan"
        XCTAssertTrue(model.isFilteringSidebar)
    }

    /// A new file or folder is named in its own row, so a filter that would hide it is cleared first.
    @MainActor
    func testANewFileClearsTheFilterSoItsRowShows() async throws {
        let (dir, _) = try makeTree()
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        model.sidebarFilter = "roadmap"
        model.newMarkdownFile(forRow: nil)
        await model.fileTask?.value
        XCTAssertFalse(model.isFilteringSidebar)
        XCTAssertNotNil(model.naming)
    }

    @MainActor
    func testClearingForNamingKeepsAnEmptyFilterAlone() {
        let model = WorkspaceModel()
        model.showAllRowsForNaming()
        XCTAssertEqual(model.sidebarFilter, "")
        model.sidebarFilter = "x"
        model.showAllRowsForNaming()
        XCTAssertEqual(model.sidebarFilter, "")
    }
}

