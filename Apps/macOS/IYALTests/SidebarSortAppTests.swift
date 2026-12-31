// covers: AC-WORK-008
// Sort By in the sidebar (R5-12, FR-WS-002): the rows follow the chosen order, folders stay first, the listing carries the
// modified date, and the folder is not changed.
import MarkdownParser
import XCTest
@testable import IYAL

final class SidebarSortAppTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func makeTree() throws -> (URL, WorkspaceTree) {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-sort-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("docs"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("archive"), withIntermediateDirectories: true)
        dirs.append(dir)
        let files: [(String, Int)] = [("b.md", 3), ("a.md", 1), ("c.txt", 2), ("docs/y.md", 6), ("docs/x.md", 9)]
        for (rel, age) in files {
            let url = dir.appendingPathComponent(rel)
            try Data("x".utf8).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(age) * 100_000)],
                                                  ofItemAtPath: url.path)
        }
        return (dir, WorkspaceFiles.listTree(in: dir))
    }

    private func names(_ nodes: [WorkspaceNode]) -> [String] { nodes.map(\.name) }

    func testTheListingCarriesTheModifiedDate() throws {
        let (_, tree) = try makeTree()
        let a = try XCTUnwrap(tree.nodes.first { $0.name == "a.md" })
        XCTAssertEqual(a.modified, Date(timeIntervalSince1970: 100_000))
    }

    func testNameOrderIsTheListingOrder() throws {
        let (_, tree) = try makeTree()
        XCTAssertEqual(names(tree.nodes.sortedForSidebar(.name)), names(tree.nodes))
        XCTAssertEqual(names(tree.nodes.sortedForSidebar(.name)), ["archive", "docs", "a.md", "b.md", "c.txt"])
    }

    func testDateOrderIsNewestFirstWithFoldersFirstAndInsideFolders() throws {
        let (_, tree) = try makeTree()
        let sorted = tree.nodes.sortedForSidebar(.dateModified)
        XCTAssertEqual(sorted.prefix(2).filter { $0.kind == .folder }.count, 2)
        XCTAssertEqual(names(Array(sorted.dropFirst(2))), ["b.md", "c.txt", "a.md"])
        let docs = try XCTUnwrap(sorted.first { $0.name == "docs" })
        XCTAssertEqual(names(try XCTUnwrap(docs.children)), ["x.md", "y.md"])
    }

    func testKindOrderPutsMarkdownFirst() throws {
        let (_, tree) = try makeTree()
        XCTAssertEqual(names(Array(tree.nodes.sortedForSidebar(.kind).dropFirst(2))), ["a.md", "b.md", "c.txt"])
    }

    func testSortingChangesNothingInTheFolder() throws {
        let (dir, tree) = try makeTree()
        _ = tree.nodes.sortedForSidebar(.dateModified)
        let names = try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
        XCTAssertEqual(names, ["a.md", "archive", "b.md", "c.txt", "docs", "docs/x.md", "docs/y.md"])
    }
}

extension SidebarSortAppTests {
    /// A save of the open file changes only its date: the rows are still the same rows (no sidebar redraw).
    func testADateChangeAloneIsTheSameTreeButIsSeenByTheDateCheck() throws {
        let (dir, tree) = try makeTree()
        let file = dir.appendingPathComponent("a.md")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 9_999_999)], ofItemAtPath: file.path)
        let again = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(tree, again)
        XCTAssertTrue(tree.datesDiffer(from: again))
        XCTAssertFalse(tree.datesDiffer(from: tree))
    }
}

extension SidebarSortAppTests {
    /// Switching to Date Modified takes the dates again: the tree held old dates while another sort was in use.
    @MainActor
    func testSwitchingToDateModifiedListsTheFolderAgainWithNewDates() async throws {
        let (dir, _) = try makeTree()
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        let file = dir.appendingPathComponent("a.md")
        let before = model.tree
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 9_999_999)], ofItemAtPath: file.path)
        model.sidebarSortChanged(to: .name)  // other sorts change nothing
        await model.loadTask?.value
        XCTAssertFalse(model.tree.datesDiffer(from: before))
        model.sidebarSortChanged(to: .dateModified)
        await model.loadTask?.value
        XCTAssertTrue(model.tree.datesDiffer(from: before))
    }
}

