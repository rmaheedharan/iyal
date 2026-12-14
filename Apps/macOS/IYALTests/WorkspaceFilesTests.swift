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
}
