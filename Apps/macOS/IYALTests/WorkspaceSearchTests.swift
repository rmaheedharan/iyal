// covers: AC-IO-001
// Find in Workspace: finds matches with their file, line and place, ignores case and accents, reads only.
import XCTest
@testable import IYAL

final class WorkspaceSearchTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/tmp/ws", isDirectory: true)
    private func f(_ rel: String) -> WorkspaceFile { WorkspaceFile(relativePath: rel, url: root.appendingPathComponent(rel)) }
    private func run(_ texts: [String: String], _ query: String) -> SearchOutcome {
        WorkspaceSearch.search(texts.keys.sorted().map(f), query: query, read: { file in
            guard let t = texts[file.relativePath] else { throw CocoaError(.fileReadNoSuchFile) }
            return t
        })
    }

    func testHitHasFileLineAndUTF16Location() {
        let o = run(["a.md": "# Plan\nline two has PLAN here\n"], "plan")
        XCTAssertEqual(o.hits.map(\.line), [1, 2])
        XCTAssertEqual(o.hits.map(\.location), [2, 20])
        XCTAssertEqual(o.hits.map(\.file.relativePath), ["a.md", "a.md"])
        XCTAssertEqual(o.hits[1].snippet, "line two has PLAN here")
        XCTAssertEqual(o.hits[1].snippetMatch, NSRange(location: 13, length: 4))
    }

    func testCRLFAndCRCountAsOneLineBreakEach() {
        let o = run(["a.md": "x\r\nplan\rplan\nplan"], "plan")
        XCTAssertEqual(o.hits.map(\.line), [2, 3, 4])
    }

    func testIgnoresCaseAndAccents() {
        XCTAssertEqual(run(["a.md": "Café and CAFE"], "cafe").hits.count, 2)
    }

    func testTamilTextMatches() {
        let o = run(["a.md": "வணக்கம் தமிழ்"], "தமிழ்")
        XCTAssertEqual(o.hits.count, 1)
        XCTAssertEqual(o.hits[0].location, 8)
    }

    func testBlankQueryFindsNothing() {
        XCTAssertTrue(run(["a.md": "text"], "   ").hits.isEmpty)
    }

    func testUnreadableFileIsCountedAndOthersStillSearched() {
        let o = WorkspaceSearch.search([f("bad.md"), f("ok.md")], query: "hi", read: { file in
            if file.relativePath == "bad.md" { throw CocoaError(.fileReadNoSuchFile) }
            return "hi"
        })
        XCTAssertEqual(o.skippedFiles, 1)
        XCTAssertEqual(o.hits.count, 1)
    }

    func testPerFileAndTotalLimitsSetTruncated() {
        let many = String(repeating: "a\n", count: 80)
        let o = run(["a.md": many], "a")
        XCTAssertEqual(o.hits.count, WorkspaceSearch.maxHitsPerFile)
        XCTAssertTrue(o.truncated)
    }

    func testLongLineIsCutAroundTheMatch() {
        let line = String(repeating: "x", count: 300) + "NEEDLE" + String(repeating: "y", count: 300)
        let hit = run(["a.md": line], "needle").hits[0]
        XCTAssertTrue(hit.snippet.hasPrefix("\u{2026}") && hit.snippet.hasSuffix("\u{2026}"))
        XCTAssertEqual((hit.snippet as NSString).substring(with: hit.snippetMatch), "NEEDLE")
        XCTAssertLessThan(hit.snippet.utf16.count, 140)
    }

    func testSearchWritesNothing() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("search-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("a.md")
        try Data("hello plan".utf8).write(to: url)
        let before = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        let o = WorkspaceSearch.search([WorkspaceFile(relativePath: "a.md", url: url)], query: "plan")
        XCTAssertEqual(o.hits.count, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), before)
        XCTAssertEqual(try Data(contentsOf: url), Data("hello plan".utf8))
    }

    func testOpenFileIsSearchedAsTypedNotAsOnDisk() {
        let o = WorkspaceSearch.search([f("a.md")], query: "typed", live: { _ in "unsaved typed words" }, read: { _ in "old text" })
        XCTAssertEqual(o.hits.count, 1)
        let none = WorkspaceSearch.search([f("a.md")], query: "old", live: { _ in "unsaved typed words" }, read: { _ in "old text" })
        XCTAssertTrue(none.hits.isEmpty)
    }

    func testBinaryAndBigFilesAreSkippedAndCounted() {
        let big = String(repeating: "a", count: WorkspaceSearch.maxFileBytes + 1)
        let o = run(["bin.md": "hit\u{0}hit", "big.md": big, "ok.md": "hit"], "hit")
        XCTAssertEqual(o.skippedFiles, 2)
        XCTAssertEqual(o.hits.map(\.file.relativePath), ["ok.md"])
    }

    // FINDWS-F2: a file that the file system reports as too big is skipped without being read.
    func testABigFileIsSkippedBeforeItIsRead() {
        var readNames: [String] = []
        let o = WorkspaceSearch.search([f("big.md"), f("ok.md")], query: "hi",
                                       size: { $0.relativePath == "big.md" ? WorkspaceSearch.maxFileBytes + 1 : 10 },
                                       read: { file in readNames.append(file.relativePath); return "hi there" })
        XCTAssertEqual(readNames, ["ok.md"])
        XCTAssertEqual(o.skippedFiles, 1)
        XCTAssertEqual(o.hits.count, 1)
    }

    func testTheOpenFileIsNotSkippedBySizeBecauseItsTypedTextIsUsed() {
        let o = WorkspaceSearch.search([f("a.md")], query: "typed", live: { _ in "typed words" },
                                       size: { _ in WorkspaceSearch.maxFileBytes + 1 }, read: { _ in XCTFail("not read"); return "" })
        XCTAssertEqual(o.hits.count, 1)
        XCTAssertEqual(o.skippedFiles, 0)
    }
}
