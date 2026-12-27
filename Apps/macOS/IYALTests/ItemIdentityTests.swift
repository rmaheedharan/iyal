// covers: AC-WORK-007
// Which item it is, not only where (SHIP-12-F10): the device and inode check that undo and redo of a file action use.
import XCTest
@testable import IYAL

final class ItemIdentityTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-identity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func make(_ name: String, _ text: String = "x") throws -> URL {
        let url = dir.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testTheSameItemKeepsItsIdentityWhenRenamedOrMoved() throws {
        let a = try make("a.md")
        let id = try XCTUnwrap(ItemIdentity.of(a))
        let b = dir.appendingPathComponent("b.md")
        try FileManager.default.moveItem(at: a, to: b)
        XCTAssertTrue(ItemIdentity.holds(id, at: b))
        XCTAssertFalse(ItemIdentity.holds(id, at: a), "nothing is at the old place")
    }

    func testAnotherItemWithTheOldNameIsNotTheRecordedOne() throws {
        let a = try make("a.md", "first")
        let id = try XCTUnwrap(ItemIdentity.of(a))
        let kept = dir.appendingPathComponent("kept.md")
        try FileManager.default.moveItem(at: a, to: kept)  // the first item stays alive, so its number cannot be reused
        _ = try make("a.md", "second")
        XCTAssertFalse(ItemIdentity.holds(id, at: a))
        XCTAssertTrue(ItemIdentity.holds(id, at: kept))
    }

    func testAFolderAndAFileHaveTheirOwnIdentities() throws {
        let f = try make("f.md")
        let folder = dir.appendingPathComponent("folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        XCTAssertNotEqual(ItemIdentity.of(f), ItemIdentity.of(folder))
        XCTAssertNotNil(ItemIdentity.of(folder))
    }

    func testALinkIsIdentifiedAsItselfNotAsItsTarget() throws {
        let target = try make("t.md")
        let link = dir.appendingPathComponent("l.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertNotEqual(ItemIdentity.of(link), ItemIdentity.of(target))
    }

    /// Yazhini: when the identity could not be read, undo fails closed, also when something is at the place.
    func testNothingRecordedIsAnAnswerOfNo() throws {
        let a = try make("a.md")
        XCTAssertFalse(ItemIdentity.holds(nil, at: a))
        XCTAssertFalse(ItemIdentity.holds(nil, at: dir.appendingPathComponent("missing.md")))
        XCTAssertNil(ItemIdentity.of(dir.appendingPathComponent("missing.md")))
    }
}
