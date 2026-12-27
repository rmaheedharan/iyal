// covers: AC-DOC-004
// NEXT-06: the importer copies files into the assets folder without overwriting, without following links and without
// leaving the workspace. Uses a temporary folder only.
import XCTest
@testable import IYAL

final class AssetImporterTests: XCTestCase {
    private var base: URL!
    private var root: URL!
    private var outside: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-asset-\(UUID().uuidString)")
        root = base.appendingPathComponent("ws")
        outside = base.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: base) }

    private func make(_ name: String, _ text: String = "data", in folder: URL? = nil) throws -> URL {
        let url = (folder ?? outside).appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testCopiesWithTheSameBytesAndGivesMarkdown() throws {
        let a = try make("My Photo.PNG", "pixels")
        let b = try make("இயல்.txt", "tamil")
        let r = AssetImporter.importFiles([a, b], workspaceRoot: root, documentFolder: "notes")
        XCTAssertEqual(r.copied.count, 2)
        XCTAssertTrue(r.failed.isEmpty)
        XCTAssertEqual(r.copied[0].markdown, "![My Photo](../assets/My-Photo.png)")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("assets/My-Photo.png"), encoding: .utf8), "pixels")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("assets/இயல்.txt"), encoding: .utf8), "tamil")
        // The sources are untouched.
        XCTAssertEqual(try String(contentsOf: a, encoding: .utf8), "pixels")
    }

    func testNeverOverwritesAnExistingFile() throws {
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        _ = try make("a.png", "old", in: assets)
        _ = try make("A-2.png", "old2", in: assets)
        let src = try make("a.png", "new")
        let r = AssetImporter.importFiles([src, src], workspaceRoot: root)
        XCTAssertEqual(r.copied.map { $0.destination.lastPathComponent }, ["a-3.png", "a-4.png"])
        XCTAssertEqual(try String(contentsOf: assets.appendingPathComponent("a.png"), encoding: .utf8), "old")
        XCTAssertEqual(try String(contentsOf: assets.appendingPathComponent("A-2.png"), encoding: .utf8), "old2")
    }

    func testLinksAreNeverFollowed() throws {
        let secret = try make("secret.txt", "secret")
        // A source that is a link is refused.
        let link = outside.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secret)
        let r = AssetImporter.importFiles([link], workspaceRoot: root)
        XCTAssertTrue(r.copied.isEmpty)
        XCTAssertEqual(r.failed.count, 1)
        // A link as the assets folder that points outside is refused, and nothing is written outside.
        try? FileManager.default.removeItem(at: root.appendingPathComponent("assets"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("assets"), withDestinationURL: outside)
        let ok = try make("fine.png")
        try FileManager.default.moveItem(at: ok, to: base.appendingPathComponent("fine.png"))
        let okMoved = base.appendingPathComponent("fine.png")
        let r2 = AssetImporter.importFiles([okMoved], workspaceRoot: root)
        XCTAssertTrue(r2.copied.isEmpty)
        XCTAssertEqual(r2.failed.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path).sorted(), ["link.txt", "secret.txt"])
    }

    func testLinkedFileInsideAssetsIsNotFollowed() throws {
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let victim = try make("victim.txt", "keep")
        try FileManager.default.createSymbolicLink(at: assets.appendingPathComponent("x.png"), withDestinationURL: victim)
        let src = try make("x.png", "new")
        let r = AssetImporter.importFiles([src], workspaceRoot: root)
        XCTAssertEqual(r.copied.map { $0.destination.lastPathComponent }, ["x-2.png"])
        XCTAssertEqual(try String(contentsOf: victim, encoding: .utf8), "keep")
    }

    func testFoldersBadSettingsAndMissingFilesAreRefused() throws {
        let dir = outside.appendingPathComponent("dir")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let r = AssetImporter.importFiles([dir, outside.appendingPathComponent("missing.png")], workspaceRoot: root)
        XCTAssertEqual(r.refused, [0])
        XCTAssertEqual(r.failed.map(\.sourceIndex), [1])
        let bad = AssetImporter.importFiles([try make("z.png")], workspaceRoot: root, assetsFolder: "../escape")
        XCTAssertEqual(bad.refused, [0])
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.appendingPathComponent("escape").path))
        let nested = AssetImporter.importFiles([try make("n.png")], workspaceRoot: root, assetsFolder: "media/pics")
        XCTAssertEqual(nested.copied.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("media/pics/n.png").path))
    }

    func testAPipeIsRefusedAndNeverRead() throws {
        let fifo = outside.appendingPathComponent("pipe.png")
        XCTAssertEqual(mkfifo(fifo.path, 0o644), 0)
        let r = AssetImporter.importFiles([fifo], workspaceRoot: root)
        XCTAssertTrue(r.copied.isEmpty)
        XCTAssertEqual(r.failed.first?.reason, "This is not a normal file.")
    }

    func testNoTemporaryFileStaysAndTheFolderNameIsReported() throws {
        let r = AssetImporter.importFiles([try make("a.png"), try make("b.png")], workspaceRoot: root, assetsFolder: "media/pics")
        XCTAssertEqual(r.folderName, "media/pics")
        XCTAssertEqual(r.copied.count, 2)
        XCTAssertEqual(r.copied[0].markdown, "![a](media/pics/a.png)")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("media/pics").path).sorted()
        XCTAssertEqual(names, ["a.png", "b.png"])
        XCTAssertEqual(r.copied[0].destination.lastPathComponent, "a.png")
        var st = stat()
        XCTAssertEqual(stat(r.copied[0].destination.path, &st), 0)
        XCTAssertEqual(st.st_mode & 0o777 & ~0o644, 0)
    }

    func testReasonsAreShown() throws {
        let r = AssetImporter.importFiles([outside.appendingPathComponent("missing.png")], workspaceRoot: root)
        XCTAssertEqual(r.failed.first?.reason, "The file could not be opened.")
    }

    func testADiskWithoutHardLinksStillGetsTheFileAndNeverOverwrites() throws {
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let noLinks: @Sendable (Int32, String, String) -> Int32 = { _, _, _ in errno = EPERM; return -1 }
        let r = AssetImporter.importFiles([try make("a.png", "bytes")], workspaceRoot: root, linker: noLinks)
        XCTAssertEqual(r.copied.count, 1)
        XCTAssertEqual(try String(contentsOf: assets.appendingPathComponent("a.png"), encoding: .utf8), "bytes")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: assets.path), ["a.png"])
        // The name appears just before the copy (the final name is taken): the existing file stays and the next name is used.
        let racing: @Sendable (Int32, String, String) -> Int32 = { _, _, final in
            if final == "b.png" { _ = FileManager.default.createFile(atPath: assets.appendingPathComponent(final).path, contents: Data("other".utf8)) }
            errno = EPERM; return -1
        }
        let b = AssetImporter.importFiles([try make("b.png", "mine")], workspaceRoot: root, linker: racing)
        XCTAssertEqual(try String(contentsOf: assets.appendingPathComponent("b.png"), encoding: .utf8), "other")
        XCTAssertEqual(b.copied.map { $0.destination.lastPathComponent }, ["b-2.png"])
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: assets.path)), ["a.png", "b.png", "b-2.png"])
    }

    /// After the link, the final name must be the file that was just written; another file there is never reported as ours.
    func testAFinalNameThatIsNotTheCopiedFileIsNotReportedAsSaved() throws {
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let fake: @Sendable (Int32, String, String) -> Int32 = { _, _, final in
            _ = FileManager.default.createFile(atPath: assets.appendingPathComponent(final).path, contents: Data("other".utf8))
            return 0
        }
        let r = AssetImporter.importFiles([try make("c.png", "mine")], workspaceRoot: root, linker: fake)
        XCTAssertTrue(r.copied.isEmpty)
        XCTAssertEqual(r.failed.first?.reason, "The copy could not be checked after it was saved.")
        XCTAssertEqual(try String(contentsOf: assets.appendingPathComponent("c.png"), encoding: .utf8), "other")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: assets.path), ["c.png"])   // no temporary file left
    }

    /// The folder is opened once and used by handle: swapping it for a link after the checks sends nothing outside.
    func testAFolderSwappedForALinkAfterTheChecksCannotSendFilesOutside() throws {
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let moved = root.appendingPathComponent("assets-moved")
        let source = try make("pic.png", "bytes")
        let target: URL = outside
        let r = AssetImporter.importFiles([source], workspaceRoot: root, afterFolderOpened: {
            try? FileManager.default.moveItem(at: assets, to: moved)
            try? FileManager.default.createSymbolicLink(at: assets, withDestinationURL: target)
        })
        XCTAssertEqual(r.copied.count, 1)
        XCTAssertEqual(try String(contentsOf: moved.appendingPathComponent("pic.png"), encoding: .utf8), "bytes")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path), ["pic.png"])   // only the source itself
    }

    func testOldTemporaryFilesAreRemovedByExactNameOnly() throws {
        let assets = root.appendingPathComponent("assets")
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let old = ".iyal-import-\(UUID().uuidString).tmp"
        let young = ".iyal-import-\(UUID().uuidString).tmp"
        for name in [old, young, ".iyal-import-notauuid.tmp", "keep.png", ".iyal-import-\(UUID().uuidString).tmp.png"] {
            try Data("x".utf8).write(to: assets.appendingPathComponent(name))
        }
        let twoDaysAgo = Date().addingTimeInterval(-2 * 24 * 3600)
        try FileManager.default.setAttributes([.modificationDate: twoDaysAgo], ofItemAtPath: assets.appendingPathComponent(old).path)
        XCTAssertTrue(AssetImporter.isTemporaryName(old))
        XCTAssertFalse(AssetImporter.isTemporaryName(".iyal-import-notauuid.tmp"))
        AssetImporter.removeOldTemporaryFiles(in: assets)
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: assets.path))
        XCTAssertFalse(left.contains(old))
        XCTAssertTrue(left.contains(young))
        XCTAssertTrue(left.contains(".iyal-import-notauuid.tmp"))
        XCTAssertTrue(left.contains("keep.png"))
        XCTAssertEqual(left.count, 4)
    }
}
