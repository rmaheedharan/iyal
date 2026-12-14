// covers: AC-DOC-006
// covers: AC-WORK-002
import XCTest
@testable import IYAL

@MainActor
final class WorkspaceModelTests: XCTestCase {
    private func makeDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-m-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func write(_ dir: URL, _ rel: String, _ s: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }

    func testOpenFolderRefusedWhileEdited() async throws {
        let fm = FileManager.default
        let a = fm.temporaryDirectory.appendingPathComponent("iyal-m-\(UUID().uuidString)")
        let b = fm.temporaryDirectory.appendingPathComponent("iyal-m-\(UUID().uuidString)")
        try fm.createDirectory(at: a, withIntermediateDirectories: true)
        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: a); try? fm.removeItem(at: b) }
        try Data("one".utf8).write(to: a.appendingPathComponent("n.md"))

        let model = WorkspaceModel()
        model.open(folder: a)
        await model.loadTask?.value
        model.select(try XCTUnwrap(model.files.first))
        model.text = "one edited"
        XCTAssertTrue(model.isEdited)

        model.open(folder: b)
        XCTAssertEqual(model.root, a)
        XCTAssertEqual(model.text, "one edited")
        XCTAssertNotNil(model.errorMessage)

        model.save()
        XCTAssertFalse(model.isEdited)
        model.open(folder: b)
        XCTAssertEqual(model.root, b)
    }

    /// AC-WORK-002 (PR #6 item 7): opening an existing folder shows its documents and assets, in a tree,
    /// and changes no byte or modification date. Listing is asynchronous (PR #6 item 5).
    func testOpenShowsTreeWithoutRewritingContents() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "README.md", "# Hello\r\n")
        try write(dir, "notes/2.md", "two")
        try write(dir, "notes/10.md", "ten")
        try write(dir, "assets/logo.svg", "<svg/>")
        let urls = ["README.md", "notes/2.md", "notes/10.md", "assets/logo.svg"].map { dir.appendingPathComponent($0) }
        let before = try urls.map { (try Data(contentsOf: $0),
                                     try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }

        let model = WorkspaceModel()
        model.open(folder: dir)
        XCTAssertTrue(model.isLoading)
        await model.loadTask?.value
        XCTAssertFalse(model.isLoading)

        XCTAssertEqual(model.tree.nodes.map(\.name), ["assets", "notes", "README.md"])
        XCTAssertEqual(model.tree.nodes[0].children?.map(\.name), ["logo.svg"])
        XCTAssertEqual(model.tree.nodes[1].children?.map(\.name), ["2.md", "10.md"])
        XCTAssertEqual(model.files.map(\.relativePath), ["notes/2.md", "notes/10.md", "README.md"])

        model.selectRow("notes/10.md")
        XCTAssertEqual(model.selection?.relativePath, "notes/10.md")
        XCTAssertEqual(model.text, "ten")

        let after = try urls.map { (try Data(contentsOf: $0),
                                    try FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date) }
        XCTAssertEqual(after.map(\.0), before.map(\.0))
        XCTAssertEqual(after.map(\.1), before.map(\.1))
    }

    /// UXC-SHELL-01-S22: selecting a folder selects the row only; the open document stays.
    func testSelectingFolderKeepsDocument() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "a.md", "A")
        try write(dir, "sub/b.md", "B")
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("a.md")
        model.selectRow("sub")
        XCTAssertEqual(model.sidebarSelection, "sub")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertEqual(model.text, "A")
    }

    /// UXC-SHELL-01-S06: other file types select to a placeholder and are never read or saved.
    func testNonMarkdownFileSelectsToPlaceholder() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "pic.png", "not really a png")
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("pic.png")
        XCTAssertEqual(model.selection?.relativePath, "pic.png")
        XCTAssertFalse(model.selectionIsMarkdown)
        XCTAssertFalse(model.isEdited)
        model.save()
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent("pic.png")), Data("not really a png".utf8))
    }

    /// A file switch is refused while edited, and the sidebar keeps the edited file selected.
    func testSwitchRefusedWhileEditedKeepsSidebarSelection() async throws {
        let dir = try makeDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(dir, "a.md", "A")
        try write(dir, "b.md", "B")
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("a.md")
        model.text = "A edited"
        model.selectRow("b.md")
        XCTAssertEqual(model.sidebarSelection, "a.md")
        XCTAssertEqual(model.selection?.relativePath, "a.md")
        XCTAssertNotNil(model.errorMessage)
    }
}
