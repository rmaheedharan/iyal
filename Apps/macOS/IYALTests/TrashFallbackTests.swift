// covers: AC-WORK-007
// SHIP-13-F4: when macOS does not say where an item went in the Trash, Move to Trash says so instead of pretending the
// item is still where it was. The system call is replaced by the test seam.
import XCTest
@testable import IYAL

final class TrashFallbackTests: XCTestCase {
    private func makeFolder() throws -> (root: URL, file: URL) {
        let root = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-trash-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.md")
        try Data("a".utf8).write(to: file)
        return (root, file)
    }

    func testNoPlaceInTheTrashIsAnErrorNotTheOldPath() throws {
        let (root, file) = try makeFolder()
        let ops = WorkspaceFileOperations(trashItem: { _ in nil })
        XCTAssertThrowsError(try ops.trash(file, inside: root)) { error in
            guard case FileOperationError.cannotTrash(let item, _) = error else { return XCTFail("wrong error \(error)") }
            XCTAssertEqual(item, "a.md")
        }
    }

    func testThePlaceTheSystemGivesIsReturned() throws {
        let (root, file) = try makeFolder()
        let there = root.appendingPathComponent("elsewhere/a.md")
        let ops = WorkspaceFileOperations(trashItem: { _ in there })
        XCTAssertEqual(try ops.trash(file, inside: root), there)
    }

    func testASystemFailureStillMapsToCannotTrash() throws {
        let (root, file) = try makeFolder()
        let ops = WorkspaceFileOperations(trashItem: { _ in throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError) })
        XCTAssertThrowsError(try ops.trash(file, inside: root)) { error in
            guard case FileOperationError.cannotTrash = error else { return XCTFail("wrong error \(error)") }
        }
    }
}
