// covers: AC-SVG-001
import XCTest
@testable import IYAL

/// R5-17: reading and checking a `.svg` file picked in the sidebar.
final class SvgFileLoaderTests: XCTestCase {
    func testAPlainSvgGivesAPicture() {
        let data = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"><rect width=\"5\" height=\"5\"/></svg>".utf8)
        guard case .picture(let safe, _) = SvgFileLoader.check(data) else { return XCTFail("expected a picture") }
        XCTAssertTrue(safe.contains("<rect"))
    }

    func testAScriptIsLeftOutAndTheCaptionSaysSo() {
        let data = Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><script>x()</script><rect width=\"5\" height=\"5\"/></svg>".utf8)
        guard case .picture(let safe, let caption) = SvgFileLoader.check(data) else { return XCTFail("expected a picture") }
        XCTAssertFalse(safe.contains("script"))
        XCTAssertNotNil(caption)
    }

    func testTextThatIsNotSvgGivesANote() {
        XCTAssertEqual(SvgFileLoader.check(Data("hello".utf8)), .note(SvgSanitizer.refusalText(.notSVG)))
    }

    func testBytesThatAreNotUtf8GiveANote() {
        XCTAssertEqual(SvgFileLoader.check(Data([0xFF, 0xFE, 0x00, 0xD8])), .note("This SVG can\u{2019}t be read."))
    }

    func testABigFileGivesATooBigNoteWithoutBeingParsed() {
        let data = Data(count: SvgFileLoader.maxFileBytes + 1)
        XCTAssertEqual(SvgFileLoader.check(data), .note("This SVG is too big to show."))
    }

    private func makeFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("svgfile-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static let unreadable = SvgFileLoader.Outcome.note("This SVG can\u{2019}t be read.")

    func testLoadReadsAFileAndMissingFilesGiveANote() throws {
        let dir = try makeFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.svg")
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><circle r=\"2\"/></svg>".utf8).write(to: file)
        guard case .picture = SvgFileLoader.load(file, insideRoot: dir) else { return XCTFail("expected a picture") }
        XCTAssertEqual(SvgFileLoader.load(dir.appendingPathComponent("none.svg"), insideRoot: dir), Self.unreadable)
        XCTAssertEqual(SvgFileLoader.load(file, insideRoot: nil), Self.unreadable)
    }

    func testALinkNamedSvgIsNotFollowedEvenToAFileOutsideTheFolder() throws {
        let dir = try makeFolder(), outside = try makeFolder()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: outside) }
        let target = outside.appendingPathComponent("secret.svg")
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><circle r=\"2\"/></svg>".utf8).write(to: target)
        let link = dir.appendingPathComponent("x.svg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertEqual(SvgFileLoader.load(link, insideRoot: dir), Self.unreadable)
    }

    func testAFileInsideALinkedFolderThatLeavesTheOpenFolderIsRefused() throws {
        let dir = try makeFolder(), outside = try makeFolder()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: outside) }
        try Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><circle r=\"2\"/></svg>".utf8).write(to: outside.appendingPathComponent("a.svg"))
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("sub"), withDestinationURL: outside)
        XCTAssertEqual(SvgFileLoader.load(dir.appendingPathComponent("sub/a.svg"), insideRoot: dir), Self.unreadable)
    }

    func testANamedPipeCalledSvgReturnsAtOnceInsteadOfHanging() throws {
        let dir = try makeFolder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let pipe = dir.appendingPathComponent("x.svg")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        let done = expectation(description: "returns")
        nonisolated(unsafe) var outcome: SvgFileLoader.Outcome?
        DispatchQueue.global().async { outcome = SvgFileLoader.load(pipe, insideRoot: dir); done.fulfill() }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(outcome, Self.unreadable)
    }

    func testOnlySvgNamesAreTaken() {
        XCTAssertTrue(SvgFileLoader.isSvg(URL(fileURLWithPath: "/a/B.SVG")))
        XCTAssertFalse(SvgFileLoader.isSvg(URL(fileURLWithPath: "/a/b.png")))
        XCTAssertFalse(SvgFileLoader.isSvg(URL(fileURLWithPath: "/a/svg")))
    }
}
