// covers: AC-WORK-009
// Git diff of one file (GIT-1): real runs on small repositories. Reading changes nothing in `.git` and a repository's own
// settings cannot start a program.
import XCTest
import MarkdownParser
@testable import IYAL

final class GitDiffTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDownWithError() throws { for d in dirs { try? FileManager.default.removeItem(at: d) } }

    private func makeDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("iyal-gitdiff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        dirs.append(d)
        return d
    }

    @discardableResult
    private func git(_ dir: URL, _ args: String...) throws -> String {
        let p = Process()
        p.executableURL = GitStatus.findGit()
        p.arguments = ["-C", dir.path, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "init.defaultBranch=main",
                       "-c", "commit.gpgsign=false"] + args
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": dir.path, "GIT_CONFIG_NOSYSTEM": "1"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private func write(_ dir: URL, _ rel: String, _ text: String) throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
    }

    private func change(_ path: String, from: String? = nil, group: GitChange.Group = .changed) -> GitChange {
        GitChange(path: path, originalPath: from, index: .none, workingTree: .modified, group: group)
    }

    private func repo() throws -> URL {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\ntwo\nதமிழ்\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        return d
    }

    func testAChangedFileShowsAddedAndRemovedLines() throws {
        let d = try repo()
        try write(d, "a.md", "one\nTWO\nதமிழ்\n")
        guard case .ok(let diff) = GitDiff.diff(of: change("a.md"), in: d) else { return XCTFail("not ok") }
        XCTAssertEqual(diff.lines.map(\.kind), [.hunk, .context, .removed, .added, .context])
        XCTAssertEqual(diff.lines[3].text, "TWO")
    }

    func testAWorkspaceBelowTheTopShowsItsFileByRelativePath() throws {
        let d = try repo()
        try write(d, "docs/in.md", "y\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "second")
        try write(d, "docs/in.md", "y2\n")
        guard case .ok(let diff) = GitDiff.diff(of: change("in.md"), in: d.appendingPathComponent("docs")) else { return XCTFail("not ok") }
        XCTAssertEqual(diff.added, 1)
    }

    func testARenameIsPairedAndAFileNamedLikeAPatternIsTakenLiterally() throws {
        let d = try repo()
        try write(d, "[x]*.md", "star\n"); try write(d, "other.md", "other\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "second")
        try write(d, "[x]*.md", "star changed\n"); try write(d, "other.md", "other changed\n")
        guard case .ok(let diff) = GitDiff.diff(of: change("[x]*.md"), in: d) else { return XCTFail("not ok") }
        XCTAssertEqual(diff.lines.filter { $0.kind == .added }.map(\.text), ["star changed"])
        try git(d, "mv", "a.md", "b.md")
        guard case .ok(let renamed) = GitDiff.diff(of: change("b.md", from: "a.md"), in: d) else { return XCTFail("not ok") }
        XCTAssertTrue(renamed.lines.contains { $0.kind == .note && $0.text.hasPrefix("rename to") })
    }

    func testAnUntrackedFileIsShownAsAddedLinesAndALinkOrBinaryOrEmptyFileIsNot() throws {
        let d = try repo()
        try write(d, "new.md", "hello\nவணக்கம்")
        guard case .ok(let diff) = GitDiff.diff(of: change("new.md", group: .untracked), in: d) else { return XCTFail("not ok") }
        XCTAssertEqual(diff.lines.filter { $0.kind == .added }.map(\.text), ["hello", "வணக்கம்"])
        XCTAssertTrue(diff.lines.contains { $0.kind == .noNewline })
        try Data([0x61, 0, 0x62]).write(to: d.appendingPathComponent("bin.dat"))
        XCTAssertEqual(GitDiff.diff(of: change("bin.dat", group: .untracked), in: d), .note("Binary file: no text to show."))
        try write(d, "empty.md", "")
        XCTAssertEqual(GitDiff.diff(of: change("empty.md", group: .untracked), in: d), .note("This new file is empty."))
        let outside = try makeDir()
        try write(outside, "secret.txt", "secret\n")
        try FileManager.default.createSymbolicLink(at: d.appendingPathComponent("link.md"), withDestinationURL: outside.appendingPathComponent("secret.txt"))
        XCTAssertEqual(GitDiff.diff(of: change("link.md", group: .untracked), in: d), .note("This is a link. Its target is not shown."))
        XCTAssertEqual(GitDiff.diff(of: change("../x.md", group: .untracked), in: d), .note("This file is outside the folder."))
        XCTAssertEqual(GitDiff.diff(of: change("/etc/passwd", group: .untracked), in: d), .note("This file is outside the folder."))
    }

    func testABigNewFileIsCut() throws {
        let d = try repo()
        try write(d, "big.md", String(repeating: "line\n", count: GitDiff.maxUntrackedBytes / 5 + 100))
        guard case .ok(let diff) = GitDiff.diff(of: change("big.md", group: .untracked), in: d) else { return XCTFail("not ok") }
        XCTAssertTrue(diff.truncated)
    }

    func testAConflictIsSaidNotShown() throws {
        let d = try repo()
        guard case .note = GitDiff.diff(of: change("a.md", group: .conflicted), in: d) else { return XCTFail("not a note") }
    }

    func testAFolderWithoutARepositoryIsSaid() throws {
        let d = try makeDir()
        try write(d, "a.md", "x\n")
        XCTAssertEqual(GitDiff.diff(of: change("a.md"), in: d, home: d.deletingLastPathComponent().path), .notARepository)
    }

    func testARepositorySettingCannotRunAProgramWhileReadingTheDiff() throws {
        let d = try repo()
        let marker = d.deletingLastPathComponent().appendingPathComponent("ran-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: marker) }
        try write(d, ".gitattributes", "*.md diff=evil\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "attrs")
        try git(d, "config", "diff.evil.textconv", "touch \(marker.path); cat")
        try git(d, "config", "diff.external", "touch \(marker.path); true")
        try git(d, "config", "filter.evil.clean", "touch \(marker.path); cat")
        try write(d, ".gitattributes", "*.md diff=evil filter=evil\n")
        try write(d, "a.md", "changed\n")
        _ = GitDiff.diff(of: change("a.md"), in: d)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testReadingTheDiffWritesNothingInGit() throws {
        let d = try repo()
        try write(d, "a.md", "changed\n")
        func snapshot() -> [String: Date] {
            var result: [String: Date] = [:]
            let base = d.appendingPathComponent(".git")
            for case let u as URL in FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.contentModificationDateKey])! {
                result[u.path] = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            }
            return result
        }
        let before = snapshot()
        _ = GitDiff.diff(of: change("a.md"), in: d)
        XCTAssertEqual(snapshot(), before)
    }

    // GIT-1-F2: a repository without a commit has no HEAD.
    func testARepositoryWithoutACommitShowsTheStagedFile() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\n")
        try git(d, "add", "a.md")
        guard case .ok(let diff) = GitDiff.diff(of: GitChange(path: "a.md", originalPath: nil, index: .added, workingTree: .none, group: .changed), in: d) else {
            return XCTFail("not ok")
        }
        XCTAssertEqual(diff.lines.filter { $0.kind == .added }.map(\.text), ["one"])
    }

    func testTheLineChangeMapOfAChangedAndOfAnUnchangedFile() throws {
        let d = try repo()
        XCTAssertNil(GitDiff.lineChanges(ofPath: "a.md", in: d), "unchanged: nothing to mark")
        try write(d, "a.md", "one\nTWO\nதமிழ்\nlast\n")
        let map = try XCTUnwrap(GitDiff.lineChanges(ofPath: "a.md", in: d))
        XCTAssertEqual(map.marks, [2: .changed, 4: .added])
        XCTAssertTrue(map.removedBefore.isEmpty)
        try write(d, "new.md", "x\ny\n")
        let fresh = try XCTUnwrap(GitDiff.lineChanges(ofPath: "new.md", untracked: true, in: d))
        XCTAssertEqual(fresh.marks, [1: .added, 2: .added])
        let outside = try makeDir()
        XCTAssertNil(GitDiff.lineChanges(ofPath: "a.md", in: outside), "not a repository")
    }

    // GIT-1-F4: a staged file edited again, in a repository without a commit, shows the working text.
    func testAStagedFileEditedAgainInARepositoryWithoutACommitShowsTheNewText() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\n")
        try git(d, "add", "a.md")
        try write(d, "a.md", "one\ntwo\n")
        guard case .ok(let diff) = GitDiff.diff(of: GitChange(path: "a.md", originalPath: nil, index: .added, workingTree: .modified, group: .changed), in: d) else {
            return XCTFail("not ok")
        }
        XCTAssertEqual(diff.lines.filter { $0.kind == .added }.map(\.text), ["one", "two"])
    }
}
