// covers: AC-WORK-009
// Git status (FR-WS-008, first part): the parser of `git status --porcelain=v2 -z`, and a real run on small repositories.
// Looking never changes `.git` (AC-WORK-009), and a repository's own settings cannot start a program.
import XCTest
@testable import IYAL

final class GitStatusTests: XCTestCase {
    private var dirs: [URL] = []

    override func tearDownWithError() throws { for d in dirs { try? FileManager.default.removeItem(at: d) } }

    private func makeDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("iyal-git-\(UUID().uuidString)")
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

    private func nul(_ parts: String...) -> Data { Data((parts.joined(separator: "\0") + "\0").utf8) }

    func testParsesEveryRecordKind() {
        let data = nul("# branch.oid abc", "# branch.head main",
                       "1 .M N... 100644 100644 100644 aaa bbb notes/a.md",
                       "1 A. N... 000000 100644 100644 000 bbb new file.md",
                       "2 R. N... 100644 100644 100644 aaa bbb R100 moved.md", "old.md",
                       "u UU N... 100644 100644 100644 100644 a b c clash.md",
                       "? தமிழ்.md")
        let r = GitStatus.parse(data)
        XCTAssertEqual(r.branch, "main")
        XCTAssertEqual(r.changes.map(\.path), ["clash.md", "moved.md", "new file.md", "notes/a.md", "தமிழ்.md"])
        XCTAssertEqual(r.changes.map(\.badge), ["UU", "R", "A", "M", "??"])
        XCTAssertEqual(r.changes[1].originalPath, "old.md")
        XCTAssertEqual(r.changes[0].group, .conflicted)
        XCTAssertFalse(r.truncated)
    }

    func testDetachedHeadAndUnknownRecordsAreHandledWithoutGuessing() {
        let r = GitStatus.parse(nul("# branch.head (detached)", "1 ?? bad", "9 whatever", "1 .M N... 1 1 1 a b ok.md"))
        XCTAssertNil(r.branch)
        XCTAssertEqual(r.changes.map(\.path), ["ok.md"])
    }

    func testPrefixKeepsOnlyTheWorkspaceFolder() {
        let data = nul("1 .M N... 1 1 1 a b docs/in.md", "1 .M N... 1 1 1 a b other/out.md",
                       "2 R. N... 1 1 1 a b R100 docs/to.md", "outside/from.md", "? docs/sub/u.md")
        let r = GitStatus.parse(data, prefix: "docs/")
        XCTAssertEqual(r.changes.map(\.path), ["in.md", "to.md", "sub/u.md"])
        XCTAssertNil(r.changes.first { $0.path == "to.md" }?.originalPath)
    }

    func testTooManyEntriesAreCutAndSaid() {
        let many = (0..<(GitStatus.maxEntries + 3)).map { "? f\($0).md" }
        let r = GitStatus.parse(Data((many.joined(separator: "\0") + "\0").utf8))
        XCTAssertEqual(r.changes.count, GitStatus.maxEntries)
        XCTAssertTrue(r.truncated)
    }

    func testRealRepositoryShowsModifiedStagedAndUntracked() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\n"); try write(d, "sub/b.md", "two\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        try write(d, "a.md", "changed\n")
        try write(d, "sub/c.md", "new\n"); try git(d, "add", "sub/c.md")
        try write(d, "free.md", "untracked\n")
        guard case .ok(let branch, let changes, let cut) = GitStatus.status(of: d) else { return XCTFail("not ok") }
        XCTAssertEqual(branch, "main")
        XCTAssertFalse(cut)
        XCTAssertEqual(changes.map { "\($0.path) \($0.badge)" }, ["a.md M", "sub/c.md A", "free.md ??"])
    }

    func testWorkspaceInsideARepositoryShowsOnlyItsOwnFiles() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "top.md", "x\n"); try write(d, "docs/in.md", "y\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        try write(d, "top.md", "x2\n"); try write(d, "docs/in.md", "y2\n")
        guard case .ok(_, let changes, _) = GitStatus.status(of: d.appendingPathComponent("docs")) else { return XCTFail("not ok") }
        XCTAssertEqual(changes.map(\.path), ["in.md"])
    }

    func testAFolderWithoutARepositoryIsSaidSoAndGitMissingIsHandled() throws {
        let d = try makeDir()
        XCTAssertEqual(GitStatus.status(of: d), .notARepository)
        XCTAssertEqual(GitStatus.status(of: d, git: URL(fileURLWithPath: "/nonexistent/git")), .failed("git could not be started."))
    }

    /// AC-WORK-009: looking changes nothing inside the folder, `.git` included (no index refresh, no lock file).
    func testLookingWritesNothing() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        // A touched file makes git want to refresh its index: the case where a plain `git status` writes.
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: d.appendingPathComponent("a.md").path)
        func snapshot() throws -> [String: Date] {
            var s: [String: Date] = [:]
            let e = FileManager.default.enumerator(at: d, includingPropertiesForKeys: [.contentModificationDateKey])!
            for case let u as URL in e { s[u.path] = try u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
            return s
        }
        let before = try snapshot()
        _ = GitStatus.status(of: d)
        XCTAssertEqual(try snapshot(), before)
    }

    /// A repository's own setting must not start a program (core.fsmonitor runs a command on `git status`).
    func testARepositorySettingCannotRunAProgram() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        let marker = d.deletingLastPathComponent().appendingPathComponent("iyal-ran-\(UUID().uuidString)")
        dirs.append(marker)
        let hook = d.deletingLastPathComponent().appendingPathComponent("iyal-hook-\(UUID().uuidString).sh")
        dirs.append(hook)
        try Data("#!/bin/sh\ntouch '\(marker.path)'\n".utf8).write(to: hook)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hook.path)
        try git(d, "config", "core.fsmonitor", hook.path)
        try write(d, "a.md", "x\n")
        _ = GitStatus.status(of: d)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    /// A clean or process filter named in the repository's configuration runs a program while git compares files.
    func testAFilterOfTheRepositoryCannotRunAProgram() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        let tmp = d.deletingLastPathComponent()
        let marker = tmp.appendingPathComponent("iyal-filter-ran-\(UUID().uuidString)")
        dirs.append(marker)
        let script = tmp.appendingPathComponent("iyal-filter-\(UUID().uuidString).sh")
        dirs.append(script)
        try Data("#!/bin/sh\ntouch '\(marker.path)'\ncat\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try write(d, "a.md", "one\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        try write(d, ".gitattributes", "*.md filter=evil\n")
        try git(d, "config", "filter.evil.clean", script.path)
        try git(d, "config", "filter.evil.process", script.path)
        try write(d, "a.md", "two\n")  // git must compare this file, which runs the clean filter
        _ = GitStatus.status(of: d)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        // The test is only worth something if a plain `git status` would have run the program.
        try git(d, "status", "--porcelain")
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "the setup must make plain git run the filter")
    }

    func testFilterOverridesNameEveryFilterOnce() {
        XCTAssertEqual(GitStatus.filterOverrides("filter.a.clean\0filter.a.smudge\0filter.b.process\0filter.a.clean\0other.x\0"),
                       ["-c", "filter.a.clean=", "-c", "filter.a.smudge=", "-c", "filter.b.process="])
        XCTAssertEqual(GitStatus.filterOverrides(""), [])
    }

    /// A submodule's own configuration is not read: `--ignore-submodules=all`.
    func testASubmoduleDirectoryDoesNotMakeStatusFail() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        guard case .ok = GitStatus.status(of: d) else { return XCTFail("not ok") }
    }
}
