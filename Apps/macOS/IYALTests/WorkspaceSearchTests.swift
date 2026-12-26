// covers: AC-IO-001
// FR-WS-007: search finds matching lines with line numbers and UTF-16 offsets, ignores case, and never writes.
import XCTest
@testable import IYAL

final class WorkspaceSearchTests: XCTestCase {
    private func lines(_ text: String, _ q: String, limit: Int = 100) -> [Int] {
        WorkspaceSearch.matches(in: text, query: q, limit: limit).map(\.line)
    }

    func testFindsLinesIgnoringCaseWithOffsets() {
        let found = WorkspaceSearch.matches(in: "alpha\nBeta here\ngamma beta\n", query: "beta", limit: 10)
        XCTAssertEqual(found.map(\.line), [2, 3])
        XCTAssertEqual(found.map(\.location), [6, 22])
        XCTAssertEqual(found.map(\.snippet), ["Beta here", "gamma beta"])
    }

    func testOneHitPerLineAtTheFirstMatch() {
        let found = WorkspaceSearch.matches(in: "x x x\nx\n", query: "x", limit: 10)
        XCTAssertEqual(found.map(\.line), [1, 2])
        XCTAssertEqual(found.map(\.location), [0, 6])
    }

    func testEmptyQueryAndNoMatch() {
        XCTAssertEqual(lines("abc", ""), [])
        XCTAssertEqual(lines("abc", "z"), [])
        XCTAssertEqual(lines("", "a"), [])
    }

    func testLineBreakStylesAndTamilOffsetsInUTF16() {
        let text = "one\r\n\u{1F600} two\r\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD} two"
        let found = WorkspaceSearch.matches(in: text, query: "two", limit: 10)
        XCTAssertEqual(found.map(\.line), [2, 3])
        XCTAssertEqual(found.map(\.location), [8, 18])   // the emoji is 2 UTF-16 units
        XCTAssertEqual((text as NSString).substring(with: NSRange(location: found[1].location, length: 3)), "two")
    }

    func testLimitStopsTheScan() {
        let text = String(repeating: "hit\n", count: 1_000)
        XCTAssertEqual(lines(text, "hit", limit: 5), [1, 2, 3, 4, 5])
    }

    func testLongLineIsCutAroundTheMatchWithoutSplittingACharacter() {
        let long = String(repeating: "\u{1F600}", count: 100) + "needle" + String(repeating: "\u{1F600}", count: 200)
        let snippet = WorkspaceSearch.matches(in: long, query: "needle", limit: 1)[0].snippet
        XCTAssertTrue(snippet.hasPrefix("\u{2026}") && snippet.hasSuffix("\u{2026}"))
        XCTAssertTrue(snippet.contains("needle"))
        XCTAssertLessThan(snippet.utf16.count, 220)
        XCTAssertFalse(snippet.unicodeScalars.contains("\u{FFFD}"))
    }

    func testHugeTextGivesNoCrash() {
        let big = String(repeating: "some text here\n", count: 200_000)
        XCTAssertEqual(WorkspaceSearch.matches(in: big, query: "text", limit: 500).count, 500)
    }

    func testSearchReadsFilesSkipsBadOnesAndNeverWrites() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let base = root.resolvingSymlinksInPath()
        try Data("# One\nfind me\n".utf8).write(to: base.appendingPathComponent("a.md"))
        try Data("nothing\n".utf8).write(to: base.appendingPathComponent("b.md"))
        try Data([0x66, 0x69, 0x6E, 0x64, 0x00, 0x0A]).write(to: base.appendingPathComponent("bin.md"))   // has a NUL
        try Data([0xFF, 0xFE, 0x66]).write(to: base.appendingPathComponent("bad.md"))                     // not UTF-8
        let names = ["a.md", "b.md", "bin.md", "bad.md"]
        let files = names.map { WorkspaceFile(relativePath: $0, url: base.appendingPathComponent($0)) }
        let before = try names.map { try Data(contentsOf: base.appendingPathComponent($0)) }

        let result = WorkspaceSearch.search(files: files, query: "FIND")
        XCTAssertEqual(result.hits.map(\.file.relativePath), ["a.md"])
        XCTAssertEqual(result.hits.first?.line, 2)
        XCTAssertEqual(result.skippedFiles, 2)
        XCTAssertFalse(result.truncated)

        let after = try names.map { try Data(contentsOf: base.appendingPathComponent($0)) }
        XCTAssertEqual(before, after)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: base.path).sorted(), names.sorted())
    }

    func testLiveTextOfTheOpenFileIsSearchedInsteadOfTheDisk() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let base = root.resolvingSymlinksInPath()
        try Data("old\n".utf8).write(to: base.appendingPathComponent("a.md"))
        let file = WorkspaceFile(relativePath: "a.md", url: base.appendingPathComponent("a.md"))
        let result = WorkspaceSearch.search(files: [file], query: "typed", liveText: (file: file, text: "typed now\n"))
        XCTAssertEqual(result.hits.count, 1)
    }

    func testTooManyHitsAreCutAndMarked() {
        let file = WorkspaceFile(relativePath: "a.md", url: URL(fileURLWithPath: "/x/a.md"))
        let text = String(repeating: "m\n", count: 30)
        let result = WorkspaceSearch.search(files: [file], query: "m", liveText: (file: file, text: text), maxHits: 10)
        XCTAssertEqual(result.hits.count, 10)
        XCTAssertTrue(result.truncated)
    }
}
