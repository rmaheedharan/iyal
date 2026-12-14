// covers: AC-DOC-006
import XCTest
@testable import IYAL

@MainActor
final class WorkspaceModelTests: XCTestCase {
    func testOpenFolderRefusedWhileEdited() throws {
        let fm = FileManager.default
        let a = fm.temporaryDirectory.appendingPathComponent("iyal-m-\(UUID().uuidString)")
        let b = fm.temporaryDirectory.appendingPathComponent("iyal-m-\(UUID().uuidString)")
        try fm.createDirectory(at: a, withIntermediateDirectories: true)
        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: a); try? fm.removeItem(at: b) }
        try Data("one".utf8).write(to: a.appendingPathComponent("n.md"))

        let model = WorkspaceModel()
        model.open(folder: a)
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
}
