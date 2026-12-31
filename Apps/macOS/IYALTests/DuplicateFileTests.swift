// covers: AC-WORK-007
// covers: AC-WORK-008
// Duplicate file (R5-08, FR-WS-003): the copy is a new file next to the original, never replaces anything, never follows a
// link, and leaves nothing else in the folder. The sidebar action opens the copy and can be undone.
import XCTest
@testable import IYAL

@MainActor
final class DuplicateFileTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDown() async throws {
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func makeDir(_ files: [String: String] = [:]) throws -> URL {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-dup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        for (rel, text) in files {
            let url = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        return dir
    }

    private func names(_ dir: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
    }

    func testTheCopyHasTheSameBytesAndTheOriginalIsUntouched() throws {
        let dir = try makeDir(["note.md": "# Note\n\u{0B95}\n"])
        let copy = try WorkspaceFileOperations().duplicate(dir.appendingPathComponent("note.md"), inside: dir)
        XCTAssertEqual(copy.lastPathComponent, "note copy.md")
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "# Note\n\u{0B95}\n")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("note.md"), encoding: .utf8), "# Note\n\u{0B95}\n")
        XCTAssertEqual(try names(dir), ["note copy.md", "note.md"])
    }

    func testNextCopiesAreNumberedAndNothingIsReplaced() throws {
        let dir = try makeDir(["note.md": "A", "note copy.md": "keep me"])
        let ops = WorkspaceFileOperations()
        XCTAssertEqual(try ops.duplicate(dir.appendingPathComponent("note.md"), inside: dir).lastPathComponent, "note copy 2.md")
        XCTAssertEqual(try ops.duplicate(dir.appendingPathComponent("note.md"), inside: dir).lastPathComponent, "note copy 3.md")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("note copy.md"), encoding: .utf8), "keep me")
    }

    func testAnotherAppTakingTheNameFirstMakesTheNextNumberBeUsed() throws {
        let dir = try makeDir(["note.md": "A"])
        let ops = WorkspaceFileOperations(beforeCreate: { folder, name in
            if name == "note copy.md" { try Data("other".utf8).write(to: folder.appendingPathComponent(name)) }
        })
        let copy = try ops.duplicate(dir.appendingPathComponent("note.md"), inside: dir)
        XCTAssertEqual(copy.lastPathComponent, "note copy 2.md")
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("note copy.md"), encoding: .utf8), "other")
    }

    func testALinkIsNotFollowedAndAFolderIsRefused() throws {
        let dir = try makeDir(["real.md": "R", "sub/x.md": "x"])
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("link.md"),
                                                   withDestinationURL: dir.appendingPathComponent("real.md"))
        let before = try names(dir)
        XCTAssertThrowsError(try WorkspaceFileOperations().duplicate(dir.appendingPathComponent("link.md"), inside: dir))
        XCTAssertThrowsError(try WorkspaceFileOperations().duplicate(dir.appendingPathComponent("sub"), inside: dir))
        XCTAssertEqual(try names(dir), before)
    }

    /// A named pipe must be refused at once, not waited for (it would hang the app until a writer appears).
    func testANamedPipeIsRefusedAndDoesNotHang() throws {
        let dir = try makeDir(["a.md": "a"])
        let pipe = dir.appendingPathComponent("pipe.md")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        XCTAssertThrowsError(try WorkspaceFileOperations().duplicate(pipe, inside: dir))
        XCTAssertEqual(try names(dir), ["a.md", "pipe.md"])
    }

    func testAPrivateFileStaysPrivate() throws {
        let dir = try makeDir(["secret.md": "s"])
        let original = dir.appendingPathComponent("secret.md")
        XCTAssertEqual(chmod(original.path, 0o600), 0)
        let copy = try WorkspaceFileOperations().duplicate(original, inside: dir)
        let mode = try FileManager.default.attributesOfItem(atPath: copy.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)
    }

    func testAMissingFileThrowsAndLeavesNothing() throws {
        let dir = try makeDir(["a.md": "a"])
        XCTAssertThrowsError(try WorkspaceFileOperations().duplicate(dir.appendingPathComponent("gone.md"), inside: dir))
        XCTAssertEqual(try names(dir), ["a.md"])
    }

    func testTheSidebarActionOpensTheCopyAndAllowsOneUndo() async throws {
        let dir = try makeDir(["docs/note.md": "# Note\n"])
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        model.expandedFolders = ["docs"]
        model.select(try XCTUnwrap(model.files.first { $0.relativePath == "docs/note.md" }))
        model.sidebarSelection = "docs/note.md"
        XCTAssertTrue(model.canDuplicate)
        model.duplicateRow("docs/note.md")
        await model.fileTask?.value
        await model.loadTask?.value
        XCTAssertEqual(model.selection?.relativePath, "docs/note copy.md")
        XCTAssertTrue(model.canUndoFileAction)
        XCTAssertEqual(try names(dir), ["docs", "docs/note copy.md", "docs/note.md"])
    }

    func testAFolderRowCannotBeDuplicated() async throws {
        let dir = try makeDir(["docs/note.md": "# Note\n"])
        let model = WorkspaceModel()
        model.open(folder: dir)
        await model.loadTask?.value
        await model.availabilityTask?.value
        model.sidebarSelection = "docs"
        XCTAssertFalse(model.canDuplicate)
    }
}
