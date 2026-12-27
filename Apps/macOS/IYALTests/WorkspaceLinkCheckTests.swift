// covers: AC-WORK-007
// Check Links (FR-DOC-008): the run over a real folder finds broken links, counts unsaved text of the open file, writes nothing.
import MarkdownParser
import XCTest
@testable import IYAL

final class WorkspaceLinkCheckTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("iyal-links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func write(_ rel: String, _ text: String) throws {
        try Data(text.utf8).write(to: dir.appendingPathComponent(rel))
    }

    private func listing() throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: dir.path).sorted()
    }

    func testFindsBrokenLinksAndAnchorsAcrossFolders() throws {
        try write("a.md", "# Top\n[ok](sub/b.md#x) [bad](nope.md)\n![pic](sub/p.png)\n")
        try write("sub/b.md", "# X\n[up](../a.md#top) [h](#zz)\n")
        try write("sub/p.png", "png")
        let o = WorkspaceLinkCheck.run(root: dir)
        XCTAssertEqual(o.result.diagnostics.map { "\($0.document):\($0.line):\($0.destination):\($0.problem.rawValue)" },
                       ["a.md:2:nope.md:missingTarget", "sub/b.md:2:#zz:missingAnchor"])
        XCTAssertEqual(o.result.checkedLinks, 5)
        XCTAssertTrue(o.complete)
        XCTAssertEqual(WorkspaceLinkCheck.status(o), "2 broken links of 5.")
    }

    func testTheOpenFileIsCheckedAsTypedNotAsOnDisk() throws {
        try write("a.md", "[fine](b.md)\n")
        try write("b.md", "# B\n")
        let o = WorkspaceLinkCheck.run(root: dir, live: { $0 == "a.md" ? "[typed](missing.md)\n" : nil })
        XCTAssertEqual(o.result.diagnostics.map(\.destination), ["missing.md"])
    }

    func testRunWritesNothingAndATimeLimitSaysIncomplete() throws {
        try write("a.md", "[x](b.md)\n")
        let before = try listing()
        let stopped = WorkspaceLinkCheck.run(root: dir, timeLimit: -1)
        XCTAssertFalse(stopped.complete)
        XCTAssertTrue(WorkspaceLinkCheck.status(stopped).contains("could not check every document"))
        XCTAssertEqual(try listing(), before)
    }

    func testLineOffsetsCountUTF16AndStopAtTheEnd() {
        XCTAssertEqual(WorkspaceLinkCheck.offset(ofLine: 1, in: "ab\ncd"), 0)
        XCTAssertEqual(WorkspaceLinkCheck.offset(ofLine: 2, in: "தமிழ்\ncd"), 6)
        XCTAssertEqual(WorkspaceLinkCheck.offset(ofLine: 9, in: "ab\ncd"), 5)
    }

    /// A link into a hidden folder or into a folder reached through a symbolic link is not called broken: IYAL did not list it.
    func testHiddenFoldersAndLinkedFoldersAreNotJudged() throws {
        let other = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("iyal-links-out-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("linked"), withDestinationURL: other)
        try write("a.md", "[h](.github/x.md) [l](linked/deep/f.md) [m](missing.md)\n")
        let o = WorkspaceLinkCheck.run(root: dir)
        XCTAssertEqual(o.result.diagnostics.map(\.destination), ["missing.md"])
    }

    func testLinkedFromListsLinksToAFileIncludingUnsavedText() throws {
        try write("target.md", "# T\n")
        try write("a.md", "[t](target.md)\n")
        try write("sub/b.md", "x\n[t](../target.md#t)\n")
        let o = WorkspaceLinkCheck.backlinks(root: dir, to: "target.md", live: { $0 == "a.md" ? "no link now\n" : nil })
        XCTAssertEqual(o.links.map { "\($0.document):\($0.line)" }, ["sub/b.md:2"])
        XCTAssertTrue(o.complete)
        XCTAssertEqual(o.status, "1 link from 1 document.")
        XCTAssertEqual(WorkspaceLinkCheck.backlinks(root: dir, to: "a.md").status, "No document links to this file.")
    }

    func testCompatibilityOffsetsAreInUTF16() {
        let text = "தமிழ் [[x]]"
        let note = CompatibilityScanner.scan(Array(text.utf8))[0]
        XCTAssertEqual(CompatibilityView.utf16Offset(ofByte: note.offset, in: Array(text.utf8)), 6)
    }
}
