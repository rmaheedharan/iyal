// covers: AC-IO-001
// Find in Workspace: finds matches with their file, line and place, ignores case and accents, reads only.
import XCTest
@testable import IYAL

final class WorkspaceSearchTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/tmp/ws", isDirectory: true)
    private func f(_ rel: String) -> WorkspaceFile { WorkspaceFile(relativePath: rel, url: root.appendingPathComponent(rel)) }
    private func run(_ texts: [String: String], _ query: String, _ options: SearchOptions = SearchOptions()) -> SearchOutcome {
        WorkspaceSearch.search(texts.keys.sorted().map(f), query: query, options: options, size: { _ in nil }, read: { file in
            guard let t = texts[file.relativePath] else { throw CocoaError(.fileReadNoSuchFile) }
            return t
        })
    }

    /// FINDWS-F1: a cancelled search stops before it reads another file and says it was cancelled, so an old search never delivers late results.
    func testACancelledSearchStopsAndReadsNoMoreFiles() async {
        let files = (1...50).map { f("n\($0).md") }
        let reads = ReadCounter()
        let task = Task.detached { () -> SearchOutcome in
            while !Task.isCancelled { await Task.yield() }
            return WorkspaceSearch.search(files, query: "plan", size: { _ in nil }, read: { _ in reads.bump(); return "plan" })
        }
        task.cancel()
        let outcome = await task.value
        XCTAssertTrue(outcome.cancelled)
        XCTAssertEqual(reads.count, 0)
        XCTAssertTrue(outcome.hits.isEmpty)
    }

    func testANewSearchAfterACancelledOneDeliversOnlyItsOwnHits() async {
        let files = [f("a.md"), f("b.md")]
        let old = Task.detached { () -> SearchOutcome in
            while !Task.isCancelled { await Task.yield() }
            return WorkspaceSearch.search(files, query: "old", size: { _ in nil }, read: { _ in "old old" })
        }
        old.cancel()
        let fresh = WorkspaceSearch.search(files, query: "new", size: { _ in nil }, read: { _ in "new" })
        let stale = await old.value
        XCTAssertTrue(stale.hits.isEmpty)
        XCTAssertEqual(fresh.hits.count, 2)
        XCTAssertFalse(fresh.cancelled)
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

    // FINDWS-2: Match Case and Whole Word (both off by default), results grouped by file.
    func testMatchCaseSeparatesCapitalAndSmallLetters() {
        let t = ["a.md": "Note note NOTE"]
        XCTAssertEqual(run(t, "note").hits.count, 3)
        XCTAssertEqual(run(t, "note", SearchOptions(matchCase: true)).hits.count, 1)
        XCTAssertEqual(run(t, "Note", SearchOptions(matchCase: true)).hits.map(\.location), [0])
    }

    func testWholeWordSkipsMatchesInsideWords() {
        let t = ["a.md": "cat concat cat_x cats (cat) cat."]
        XCTAssertEqual(run(t, "cat").hits.count, 6)
        XCTAssertEqual(run(t, "cat", SearchOptions(wholeWord: true)).hits.map(\.location), [0, 23, 28])
    }

    func testWholeWordFindsAMatchThatOverlapsARejectedOne() {
        XCTAssertEqual(run(["a.md": "aaa aa"], "aa", SearchOptions(wholeWord: true)).hits.map(\.location), [4])
    }

    func testWholeWordWorksWithTamilLetters() {
        // A Tamil word followed by a vowel sign or a letter is a longer word.
        let word = "\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}"   // tamil with pulli
        let t = ["a.md": word + " " + word + "\u{0BA4}" + " x" + word + " (" + word + ")"]
        XCTAssertEqual(run(t, word, SearchOptions(wholeWord: true)).hits.count, 2)
        let part = "\u{0BA4}\u{0BAE}"
        XCTAssertEqual(run(["a.md": word], part, SearchOptions(wholeWord: true)).hits.count, 0)
    }

    func testWholeWordAndMatchCaseTogetherAndAccentsStillIgnored() {
        let t = ["a.md": "Caf\u{00E9} cafe CAFE"]
        XCTAssertEqual(run(t, "cafe", SearchOptions(matchCase: true, wholeWord: true)).hits.map(\.location), [5])
        XCTAssertEqual(run(t, "cafe", SearchOptions(wholeWord: true)).hits.count, 3)
    }

    func testResultsAreGroupedByFileWithACount() {
        let o = run(["a.md": "x x", "b.md": "no", "c.md": "x\nx\nx"], "x")
        XCTAssertEqual(o.groups.map(\.file.relativePath), ["a.md", "c.md"])
        XCTAssertEqual(o.groups.map(\.hits.count), [2, 3])
        XCTAssertEqual(o.hits.count, 5)
        XCTAssertEqual(o.fileCount, 2)
    }

    // FINDWS-3: Find in Folder limits the search to one folder; a link cannot lead out of it.
    func testScopeKeepsOnlyFilesInsideTheFolder() {
        let files = ["Notes/Ideas/a.md", "Notes/Ideas/deep/b.md", "Notes/Ideas2/c.md", "Notes/d.md", "e.md"].map(f)
        XCTAssertEqual(WorkspaceSearch.scoped(files, toFolder: "Notes/Ideas").map(\.relativePath), ["Notes/Ideas/a.md", "Notes/Ideas/deep/b.md"])
        XCTAssertEqual(WorkspaceSearch.scoped(files, toFolder: nil).count, 5)
        XCTAssertEqual(WorkspaceSearch.scoped(files, toFolder: "").count, 5)
        XCTAssertEqual(WorkspaceSearch.scoped(files, toFolder: "Notes/Ideas/").count, 2)
    }

    func testScopeWithDotsOrAMissingFolderMatchesNothing() {
        let files = ["Notes/a.md"].map(f)
        XCTAssertTrue(WorkspaceSearch.scoped(files, toFolder: "Notes/../Notes").isEmpty)
        XCTAssertTrue(WorkspaceSearch.scoped(files, toFolder: "./Notes").isEmpty)
        XCTAssertTrue(WorkspaceSearch.scoped(files, toFolder: "Other").isEmpty)
    }

    func testScopeWorksWithTamilFolderNames() {
        let dir = "\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}"
        let files = [dir + "/a.md", "x/b.md"].map(f)
        XCTAssertEqual(WorkspaceSearch.scoped(files, toFolder: dir).map(\.relativePath), [dir + "/a.md"])
    }

    func testScopeLeavesOutALinkThatLeadsOutsideTheFolder() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("scope-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: base) }
        let inside = base.appendingPathComponent("Notes/in"), outside = base.appendingPathComponent("Notes/out")
        try fm.createDirectory(at: inside, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try "x".write(to: inside.appendingPathComponent("a.md"), atomically: true, encoding: .utf8)
        try "x".write(to: outside.appendingPathComponent("b.md"), atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: inside.appendingPathComponent("link.md"), withDestinationURL: outside.appendingPathComponent("b.md"))
        try fm.createSymbolicLink(at: inside.appendingPathComponent("dir"), withDestinationURL: outside)
        func file(_ rel: String) -> WorkspaceFile { WorkspaceFile(relativePath: rel, url: base.appendingPathComponent(rel)) }
        let files = ["Notes/in/a.md", "Notes/in/link.md", "Notes/in/dir/b.md"].map(file)
        XCTAssertEqual(WorkspaceSearch.scoped(files, toFolder: "Notes/in").map(\.relativePath), ["Notes/in/a.md"])
    }
}

private final class ReadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func bump() { lock.lock(); value += 1; lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return value }
}
