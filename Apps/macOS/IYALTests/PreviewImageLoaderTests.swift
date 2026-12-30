// covers: AC-DOC-004
// PREVIEW-1-F5: the picture is opened once and checked on the open handle.
import XCTest
@testable import IYAL

final class PreviewImageLoaderTests: XCTestCase {
    private var dirs: [URL] = []
    override func tearDownWithError() throws { for d in dirs { try? FileManager.default.removeItem(at: d) } }

    private func makeDir() throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-img-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        dirs.append(base)
        return base
    }

    func testAnOrdinaryPictureInsideTheFolderIsRead() throws {
        let root = try makeDir()
        let file = root.appendingPathComponent("a.png")
        try Data([1, 2, 3]).write(to: file)
        XCTAssertEqual(PreviewImageLoader.readRegularFile(at: file, insideRoot: root), Data([1, 2, 3]))
    }

    func testALinkInPlaceOfThePictureIsNotFollowed() throws {
        let root = try makeDir(), outside = try makeDir()
        try Data([9]).write(to: outside.appendingPathComponent("secret.png"))
        let link = root.appendingPathComponent("a.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside.appendingPathComponent("secret.png"))
        XCTAssertNil(PreviewImageLoader.readRegularFile(at: link, insideRoot: root))
    }

    func testAFolderLinkThatLeadsOutsideIsRefused() throws {
        let root = try makeDir(), outside = try makeDir()
        try Data([9]).write(to: outside.appendingPathComponent("secret.png"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("pics"), withDestinationURL: outside)
        XCTAssertNil(PreviewImageLoader.readRegularFile(at: root.appendingPathComponent("pics/secret.png"), insideRoot: root))
    }

    func testAFolderAndAMissingFileAreNotRead() throws {
        let root = try makeDir()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("folder.png"), withIntermediateDirectories: true)
        XCTAssertNil(PreviewImageLoader.readRegularFile(at: root.appendingPathComponent("folder.png"), insideRoot: root))
        XCTAssertNil(PreviewImageLoader.readRegularFile(at: root.appendingPathComponent("none.png"), insideRoot: root))
    }

    func testAFileOverTheLimitIsNotRead() throws {
        let root = try makeDir()
        let file = root.appendingPathComponent("big.png")
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: nil))
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: UInt64(PreviewImagePath.maxBytes + 1))  // a sparse file, no real data
        try handle.close()
        XCTAssertNil(PreviewImageLoader.readRegularFile(at: file, insideRoot: root))
    }

    // PREVIEW-1-F6: the folder is decided by identity, not by comparing spellings.
    func testAFileInASiblingFolderWithTheSamePrefixIsRefused() throws {
        let base = try makeDir()
        let root = base.appendingPathComponent("notes"), sibling = base.appendingPathComponent("notes2")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        try Data([1]).write(to: sibling.appendingPathComponent("a.png"))
        XCTAssertNil(PreviewImageLoader.readRegularFile(at: sibling.appendingPathComponent("a.png"), insideRoot: root))
    }

    func testAFolderReachedThroughALinkToTheOpenFolderIsStillInside() throws {
        let base = try makeDir()
        let real = base.appendingPathComponent("real"), alias = base.appendingPathComponent("alias")
        try FileManager.default.createDirectory(at: real.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data([7, 8]).write(to: real.appendingPathComponent("sub/a.png"))
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        XCTAssertEqual(PreviewImageLoader.readRegularFile(at: real.appendingPathComponent("sub/a.png"), insideRoot: alias), Data([7, 8]))
    }
}
