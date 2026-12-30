// covers: AC-WORK-006
// covers: AC-WORK-010
// Reopen a file where you were (DOC-STATE-1, FR-WS-006): the place is kept in app storage, offered once, dropped when
// the file changed, clamped to the text, and nothing is written in the workspace.
import AppKit
import MarkdownParser
import XCTest
@testable import IYAL

@MainActor
final class WorkspaceViewStateTests: XCTestCase {
    private func makeDir(_ name: String) throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-vs-\(name)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: u) }
        return u
    }

    private struct Fixture { let model: WorkspaceModel; let workspace: URL; let storage: URL }

    private func make() async throws -> Fixture {
        let workspace = try makeDir("ws"), storage = try makeDir("app")
        try Data("first file".utf8).write(to: workspace.appendingPathComponent("a.md"))
        try Data("second file".utf8).write(to: workspace.appendingPathComponent("b.md"))
        let model = WorkspaceModel()
        model.viewStateStore = DocumentViewStateStore(directory: storage)
        model.open(folder: workspace)
        await model.loadTask?.value
        return Fixture(model: model, workspace: workspace, storage: storage)
    }

    private func file(_ f: Fixture, _ rel: String) throws -> WorkspaceFile {
        try XCTUnwrap(f.model.files.first { $0.relativePath == rel })
    }

    func testReopeningAFileOffersTheLastPlaceOnce() async throws {
        let f = try await make()
        f.model.select(try file(f, "a.md"))
        f.model.readViewPlace = { DocumentViewState(caret: 4, scrollY: 120) }
        f.model.select(try file(f, "b.md"))
        f.model.select(try file(f, "a.md"))
        XCTAssertEqual(f.model.takeViewPlace(), DocumentViewState(caret: 4, scrollY: 120))
        XCTAssertNil(f.model.takeViewPlace(), "the place is given once")
    }

    func testAFileThatChangedOnDiskOffersNoPlace() async throws {
        let f = try await make()
        f.model.select(try file(f, "a.md"))
        f.model.readViewPlace = { DocumentViewState(caret: 4, scrollY: 120) }
        f.model.select(try file(f, "b.md"))
        try Data("first file, now longer".utf8).write(to: f.workspace.appendingPathComponent("a.md"))
        f.model.select(try file(f, "a.md"))
        XCTAssertNil(f.model.takeViewPlace())
    }

    func testClosingTheDocumentKeepsItsPlace() async throws {
        let f = try await make()
        f.model.select(try file(f, "a.md"))
        f.model.readViewPlace = { DocumentViewState(caret: 7, scrollY: 0) }
        f.model.closeDocument()
        f.model.select(try file(f, "a.md"))
        XCTAssertEqual(f.model.takeViewPlace()?.caret, 7)
    }

    func testNothingIsWrittenInTheWorkspace() async throws {
        let f = try await make()
        let before = try FileManager.default.contentsOfDirectory(atPath: f.workspace.path).sorted()
        f.model.select(try file(f, "a.md"))
        f.model.readViewPlace = { DocumentViewState(caret: 1, scrollY: 5) }
        f.model.select(try file(f, "b.md"))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.workspace.path).sorted(), before)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: f.storage.path).isEmpty, "kept in app storage")
    }

    func testShowClampsTheCaretAndTheScroll() {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 2000))
        textView.string = "short"
        scroll.documentView = textView
        EditorTextView.show(DocumentViewState(caret: 500, scrollY: -30), in: textView, of: scroll)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 5, length: 0))
        XCTAssertEqual(scroll.contentView.bounds.origin.y, 0)
    }
}
