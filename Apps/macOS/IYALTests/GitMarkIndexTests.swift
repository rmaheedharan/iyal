// covers: AC-WORK-009
// GITMARK-1: the pure index behind the sidebar's Git marks (path to mark, folder roll-up).
import XCTest
@testable import IYAL

final class GitMarkIndexTests: XCTestCase {
    private func change(_ path: String, _ x: GitChangeKind = .none, _ y: GitChangeKind = .none, group: GitChange.Group = .changed, from: String? = nil) -> GitChange {
        GitChange(path: path, originalPath: from, index: x, workingTree: y, group: group)
    }

    func testEachKindOfChangeHasItsMark() {
        let index = GitMarkIndex(changes: [
            change("a.md", .none, .modified), change("b.md", .added, .none), change("c.md", group: .untracked),
            change("d.md", .none, .deleted), change("e.md", .renamed, .none, from: "old.md"),
            change("f.md", .unmerged, .unmerged, group: .conflicted),
        ])
        XCTAssertEqual(index.mark(forFile: "a.md"), .modified)
        XCTAssertEqual(index.mark(forFile: "b.md"), .added)
        XCTAssertEqual(index.mark(forFile: "c.md"), .untracked)
        XCTAssertEqual(index.mark(forFile: "d.md"), .deleted)
        XCTAssertEqual(index.mark(forFile: "e.md"), .renamed)
        XCTAssertEqual(index.mark(forFile: "f.md"), .conflicted)
        XCTAssertNil(index.mark(forFile: "old.md"))
        XCTAssertNil(index.mark(forFile: "clean.md"))
    }

    func testFoldersGetADotForChangesAtAnyDepthButFilesDoNot() {
        let index = GitMarkIndex(changes: [change("notes/2026/day.md", .none, .modified)])
        XCTAssertTrue(index.folderHasChanges("notes"))
        XCTAssertTrue(index.folderHasChanges("notes/2026"))
        XCTAssertFalse(index.folderHasChanges("other"))
        XCTAssertFalse(index.folderHasChanges("notes/2026/day.md"))
        XCTAssertNil(index.mark(forFile: "notes"))
    }

    func testNoRepositoryMeansNoMarks() {
        let index = GitMarkIndex.empty
        XCTAssertTrue(index.isEmpty)
        XCTAssertNil(index.mark(forFile: "a.md"))
        XCTAssertFalse(index.folderHasChanges("notes"))
    }

    func testTheStrongerMarkWinsForOnePath() {
        let index = GitMarkIndex(changes: [change("a.md", .added, .modified), change("a.md", .none, .modified)])
        XCTAssertEqual(index.mark(forFile: "a.md"), .modified)
        let conflict = GitMarkIndex(changes: [change("b.md", .none, .modified), change("b.md", .unmerged, .unmerged, group: .conflicted)])
        XCTAssertEqual(conflict.mark(forFile: "b.md"), .conflicted)
    }

    func testTamilNamesMatchInEitherSpelling() {
        let composed = "குறிப்புகள்/கொ.md"
        let decomposed = "குறிப்புகள்/\u{0B95}\u{0BCA}.md"  // கொ as consonant + vowel sign O
        let other = "குறிப்புகள்/\u{0B95}\u{0BCA}.md"
        let index = GitMarkIndex(changes: [change(decomposed, .none, .modified)])
        XCTAssertEqual(index.mark(forFile: composed.precomposedStringWithCanonicalMapping), .modified)
        XCTAssertEqual(index.mark(forFile: other), .modified)
        XCTAssertTrue(index.folderHasChanges("குறிப்புகள்"))
    }

    func testCaseOnlyDifferencesInSpellingStillMatch() {
        let index = GitMarkIndex(changes: [change("Notes/ReadMe.md", .none, .modified)])
        XCTAssertEqual(index.mark(forFile: "notes/readme.md"), .modified)
        XCTAssertTrue(index.folderHasChanges("NOTES"))
    }

    func testOnlyTheFirstFiveThousandEntriesAreKept() {
        let all = (0..<(GitMarkIndex.maxEntries + 10)).map { change("f\($0).md", .none, .modified) }
        let index = GitMarkIndex(changes: all)
        XCTAssertEqual(index.mark(forFile: "f0.md"), .modified)
        XCTAssertEqual(index.mark(forFile: "f\(GitMarkIndex.maxEntries - 1).md"), .modified)
        XCTAssertNil(index.mark(forFile: "f\(GitMarkIndex.maxEntries).md"))
    }

    func testRenameShowsTheMarkOnTheNewNameOnly() {
        let index = GitMarkIndex(changes: [change("docs/new.md", .renamed, .none, from: "docs/old.md")])
        XCTAssertEqual(index.mark(forFile: "docs/new.md"), .renamed)
        XCTAssertNil(index.mark(forFile: "docs/old.md"))
        XCTAssertTrue(index.folderHasChanges("docs"))
    }

    func testMarkHelpTextIsPlainWords() {
        XCTAssertEqual(GitMarkIndex.Mark.untracked.help, "New, not yet in Git")
        XCTAssertEqual(GitMarkIndex.Mark.modified.rawValue, "M")
    }

    // Vignesh (PR 204): on a case-sensitive disk, two files that differ only by letter case keep their own marks.
    func testOnACaseSensitiveDiskNamesThatDifferByCaseAreDifferentFiles() {
        let index = GitMarkIndex(changes: [change("Readme.md", .none, .modified)], caseSensitive: true)
        XCTAssertEqual(index.mark(forFile: "Readme.md"), .modified)
        XCTAssertNil(index.mark(forFile: "readme.md"))
        let folders = GitMarkIndex(changes: [change("Notes/a.md", .none, .modified)], caseSensitive: true)
        XCTAssertTrue(folders.folderHasChanges("Notes"))
        XCTAssertFalse(folders.folderHasChanges("notes"))
    }

    func testTamilNamesStillMatchInEitherSpellingOnACaseSensitiveDisk() {
        let index = GitMarkIndex(changes: [change("\u{0B95}\u{0BCA}.md", .none, .modified)], caseSensitive: true)
        XCTAssertEqual(index.mark(forFile: "\u{0B95}\u{0BC6}\u{0BBE}.md"), .modified)
    }
}

