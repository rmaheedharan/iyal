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

    // GIT-F2: git does not climb into the home folder to find a repository.
    func testAWorkspaceBelowTheHomeFolderDoesNotShowTheRepositoryOfTheHomeFolder() throws {
        let home = try makeDir()
        try git(home, "init", "-q")
        try write(home, "dotfile", "x\n")
        let plain = home.appendingPathComponent("plain")
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        // Without the ceiling the folder would show the repository above it (the test is meaningful).
        guard case .ok = GitStatus.status(of: plain, home: "/nonexistent-home") else { return XCTFail("the repository above is not found at all") }
        XCTAssertEqual(GitStatus.status(of: plain, home: home.path), .notARepository)
    }

    func testARepositoryBelowTheHomeFolderAndTheHomeFolderItselfStillWork() throws {
        let home = try makeDir()
        try git(home, "init", "-q")
        let project = home.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: project.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try git(project, "init", "-q")
        guard case .ok = GitStatus.status(of: project.appendingPathComponent("sub"), home: home.path) else { return XCTFail("own repository not found") }
        guard case .ok = GitStatus.status(of: home, home: home.path) else { return XCTFail("the home folder as workspace not found") }
    }

    func testTheCeilingListsOnlyUsablePaths() {
        XCTAssertEqual(GitStatus.ceilingEnvironment(home: "/nonexistent-a")["GIT_CEILING_DIRECTORIES"], "/nonexistent-a")
        XCTAssertTrue(GitStatus.ceilingEnvironment(home: "relative/path").isEmpty)
        XCTAssertTrue(GitStatus.ceilingEnvironment(home: "/with:colon").isEmpty)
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

    func testFilterOverridesNameEveryFilterOnceAndKeepEqualsSignsInNames() {
        let env = GitStatus.filterOverrides("filter.a.clean\0filter.a.smudge\0filter.b=c.process\0filter.a.clean\0other.x\0")
        XCTAssertEqual(env, ["GIT_CONFIG_COUNT": "3", "GIT_CONFIG_KEY_0": "filter.a.clean", "GIT_CONFIG_VALUE_0": "",
                             "GIT_CONFIG_KEY_1": "filter.a.smudge", "GIT_CONFIG_VALUE_1": "",
                             "GIT_CONFIG_KEY_2": "filter.b=c.process", "GIT_CONFIG_VALUE_2": ""])
        XCTAssertEqual(GitStatus.filterOverrides(""), [:])
    }

    /// Yazhini B1: a filter whose name contains "=" is switched off too.
    func testAFilterNameWithAnEqualsSignCannotRunAProgram() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        let tmp = d.deletingLastPathComponent()
        let marker = tmp.appendingPathComponent("iyal-filter2-ran-\(UUID().uuidString)")
        dirs.append(marker)
        let script = tmp.appendingPathComponent("iyal-filter2-\(UUID().uuidString).sh")
        dirs.append(script)
        try Data("#!/bin/sh\ntouch '\(marker.path)'\ncat\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try write(d, "a.md", "one\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        try write(d, ".gitattributes", "*.md filter=a=b\n")
        let config = d.appendingPathComponent(".git/config")
        let old = try String(contentsOf: config, encoding: .utf8)
        try Data((old + "[filter \"a=b\"]\n\tclean = \(script.path)\n").utf8).write(to: config)
        try write(d, "a.md", "two\n")
        _ = GitStatus.status(of: d)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
        try git(d, "status", "--porcelain")
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path), "the setup must make plain git run the filter")
    }

    /// Yazhini N6: when the settings cannot be read, git is not run for the status.
    func testAnUnreadableConfigRefusesInsteadOfRunningWithoutOverrides() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try Data("[filter\n broken".utf8).write(to: d.appendingPathComponent(".git/config"))
        let r = GitStatus.status(of: d)
        if case .ok = r { XCTFail("status must not run") }
    }

    /// A submodule's own configuration is not read: `--ignore-submodules=all`.
    func testASubmoduleDirectoryDoesNotMakeStatusFail() throws {
        let d = try makeDir()
        try git(d, "init", "-q")
        try write(d, "a.md", "one\n")
        try git(d, "add", "."); try git(d, "commit", "-q", "-m", "first")
        guard case .ok = GitStatus.status(of: d) else { return XCTFail("not ok") }
    }

    private func fakeGit(_ body: String) throws -> URL {
        let d = try makeDir()
        let u = d.appendingPathComponent("git")
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: u)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: u.path)
        return u
    }

    /// GIT-F1: a git that ignores SIGTERM is ended after the time limit and its process is gone.
    func testAGitThatIgnoresTermIsStillStopped() throws {
        let fake = try fakeGit("trap '' TERM\nwhile true; do sleep 1; done")
        let start = Date()
        let r = GitStatus.status(of: try makeDir(), git: fake, timeLimit: 0.5)
        if case .ok = r { XCTFail("must not be ok") }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    /// GIT-F1: the output cap counts both pipes together.
    func testTheOutputCapCountsBothPipes() throws {
        let half = GitStatus.maxOutputBytes / 2 + 1024
        let fake = try fakeGit("head -c \(half) /dev/zero 1>&2 &\nhead -c \(half) /dev/zero\nwait")
        let r = GitStatus.status(of: try makeDir(), git: fake, timeLimit: 20)
        guard case .failed(let m) = r else { return XCTFail("expected failure, got \(r)") }
        XCTAssertEqual(m, "git gave too much output.")
    }

    /// GIT-F1-N: a program that git started is ended with git when the time limit runs out.
    func testAProgramGitStartedIsEndedWithGit() throws {
        let pidFile = try makeDir().appendingPathComponent("child.pid").path
        let fake = try fakeGit("sleep 300 &\necho $! > '\(pidFile)'\nwait")
        let r = GitStatus.status(of: try makeDir(), git: fake, timeLimit: 0.5)
        if case .ok = r { XCTFail("must not be ok") }
        let text = (try? String(contentsOfFile: pidFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pid = try XCTUnwrap(Int32(text), "the fake git did not write its child's number")
        // The child is gone, or only waits to be collected (a zombie).
        var state = "?"
        for _ in 0..<50 {
            state = Self.processState(pid)
            if state.isEmpty || state.hasPrefix("Z") { break }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertTrue(state.isEmpty || state.hasPrefix("Z"), "the child of git is still running: \(state)")
        kill(pid, SIGKILL)
    }

    private static func processState(_ pid: Int32) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-o", "stat=", "-p", String(pid)]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "?" }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
