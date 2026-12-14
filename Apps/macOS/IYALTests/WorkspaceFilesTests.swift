// covers: AC-WORK-002
// covers: AC-DOC-006
import XCTest
@testable import IYAL

final class WorkspaceFilesTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // Give back the permission taken away by the unreadable-folder test so the folder can be removed.
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("locked").path)
        try? FileManager.default.removeItem(at: dir)
    }

    private func write(_ rel: String, _ s: String = "x") throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }

    private func allNames() throws -> [String] {
        let e = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        return (e.allObjects as! [URL]).map { $0.lastPathComponent }.sorted()
    }

    func testListSkipsHiddenDirsAndNonMarkdown() throws {
        try write("b.md"); try write("a.markdown"); try write("sub/c.MD"); try write("notes.txt")
        try write(".hidden/d.md"); try write(".e.md"); try write("sub/.git/f.md")
        let names = WorkspaceFiles.listMarkdownFiles(in: dir).map(\.relativePath)
        XCTAssertEqual(names, ["a.markdown", "b.md", "sub/c.MD"])
    }

    func testSaveRoundTripsTamil() throws {
        try write("t.md", "old")
        let url = dir.appendingPathComponent("t.md")
        let text = "இயல்\n# தலைப்பு\n"
        try WorkspaceFiles.save(text, to: url)
        XCTAssertEqual(try WorkspaceFiles.read(url), text)
        XCTAssertEqual(try Data(contentsOf: url), Data(text.utf8))
    }

    func testSaveLeavesNoExtraFiles() throws {
        try write("t.md", "old"); try write("sub/u.md")
        let before = try allNames()
        try WorkspaceFiles.save("new", to: dir.appendingPathComponent("t.md"))
        XCTAssertEqual(try allNames(), before)
    }

    // SHIP-04 folder tree. UXC-SHELL-01 5.1 sort and visibility rules.

    private func names(_ nodes: [WorkspaceNode]) -> [String] { nodes.map(\.name) }

    func testTreeFoldersFirstNaturalSortHidesDotNames() throws {
        try write("10.md"); try write("2.md"); try write("B.md"); try write("a.txt")
        try write("zeta/x.md"); try write("Alpha/y.md"); try write("folder 10/z.md"); try write("folder 2/z.md")
        try write(".git/config"); try write(".hidden.md"); try write("Alpha/.secret/s.md")
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertFalse(tree.rootUnreadable)
        XCTAssertEqual(names(tree.nodes), ["Alpha", "folder 2", "folder 10", "zeta", "2.md", "10.md", "a.txt", "B.md"])
        let alpha = try XCTUnwrap(tree.nodes.first)
        XCTAssertEqual(alpha.kind, .folder)
        XCTAssertEqual(names(try XCTUnwrap(alpha.children)), ["y.md"])
        XCTAssertEqual(alpha.children?.first?.relativePath, "Alpha/y.md")
        XCTAssertNil(tree.nodes.last?.children, "files have no disclosure triangle")
    }

    func testTreeShowsNestedFoldersAndNonMarkdownFiles() throws {
        try write("a/b/c/deep.md"); try write("a/image.png"); try write("a/b/empty-sibling.txt")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("empty"), withIntermediateDirectories: true)
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(names(tree.nodes), ["a", "empty"])
        XCTAssertEqual(tree.nodes[1].children, [])
        let a = try XCTUnwrap(tree.nodes[0].children)
        XCTAssertEqual(names(a), ["b", "image.png"])
        let b = try XCTUnwrap(a[0].children)
        XCTAssertEqual(names(b), ["c", "empty-sibling.txt"])
        XCTAssertEqual(b[0].children?.map(\.relativePath), ["a/b/c/deep.md"])
        XCTAssertEqual(tree.allFiles.filter(\.isMarkdown).map(\.relativePath), ["a/b/c/deep.md"])
    }

    func testTreeKeepsTamilAndEmojiNames() throws {
        try write("தமிழ்/குறிப்பு.md"); try write("🌱 ideas.md")
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(tree.nodes.count, 2)
        XCTAssertEqual(tree.nodes[0].kind, .folder)
        XCTAssertEqual(tree.nodes[0].name.precomposedStringWithCanonicalMapping, "தமிழ்".precomposedStringWithCanonicalMapping)
        XCTAssertEqual(tree.nodes[0].children?.first?.name.precomposedStringWithCanonicalMapping,
                       "குறிப்பு.md".precomposedStringWithCanonicalMapping)
        XCTAssertEqual(tree.nodes[1].name.precomposedStringWithCanonicalMapping, "🌱 ideas.md")
    }

    func testUnreadableFolderIsMarkedAndSiblingsStillLoad() throws {
        try write("locked/secret.md"); try write("open/ok.md"); try write("top.md")
        let locked = dir.appendingPathComponent("locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(names(tree.nodes), ["locked", "open", "top.md"])
        let node = tree.nodes[0]
        XCTAssertTrue(node.isUnreadable)
        XCTAssertEqual(node.children?.map(\.kind), [.accessNeeded])
        XCTAssertNotEqual(node.children?.first?.id, node.id)
        XCTAssertEqual(tree.nodes[1].children?.map(\.name), ["ok.md"])
    }

    func testUnreadableRootIsReported() throws {
        let missing = dir.appendingPathComponent("does-not-exist")
        let tree = WorkspaceFiles.listTree(in: missing)
        XCTAssertTrue(tree.rootUnreadable)
        XCTAssertEqual(tree.nodes, [])
    }

    func testListingWritesNothing() throws {
        try write("a.md", "# A\n"); try write("sub/b.md", "B"); try write("sub/pic.png", "png")
        let before = try snapshot()
        _ = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(try snapshot(), before)
    }

    private func snapshot() throws -> [String: Data] {
        var out: [String: Data] = [:]
        let e = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        for case let u as URL in e {
            out[u.path] = (try? Data(contentsOf: u)) ?? Data()
        }
        return out
    }
}
