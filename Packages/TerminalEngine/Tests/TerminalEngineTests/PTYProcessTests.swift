// covers: AC-TERM-001
// covers: AC-TERM-004
// covers: AC-TERM-005
// covers: AC-TERM-011
// CORE-T2 PTY service tests (FR-TERM-001..003, 005, 006; AC-TERM-001, 004, 005, 011; SPK-TERM-F1, F2).
// They start real processes in real PTYs. They run with `swift test` on the GitHub-hosted macOS runner, outside
// the App Sandbox (inside it TIOCSCTTY is refused, SPK-TERM-01).
import Foundation
import XCTest
import CIYALPTY
@testable import TerminalEngine

/// Spins the main run loop (timers, main-queue deliveries) until `condition` holds or `timeout` passes.
@MainActor
func spin(timeout: TimeInterval = 10, until condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > end { return false }
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    return true
}

@MainActor
final class PTYProcessTests: XCTestCase {
    private nonisolated let folder = NSTemporaryDirectory() + "iyal-term-" + UUID().uuidString

    override func setUp() {
        super.setUp()
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: folder)
        super.tearDown()
    }

    private func launch(_ executable: String, _ args: [String], env: [String: String]? = nil) -> ShellLaunch {
        let account = UserAccount.current
        return ShellLaunch(executable: executable, arguments: [executable] + args,
                           environment: env ?? TerminalEnvironment.build(account: account, shell: "/bin/sh",
                                                                         appEnvironment: [:]),
                           workingDirectory: folder)
    }

    /// Runs a program to its end and returns its output and exit.
    private func run(_ l: ShellLaunch, rows: UInt16 = 24, cols: UInt16 = 80,
                     before: ((PTYProcess) -> Void)? = nil) throws -> (String, TerminalExit?) {
        let p = try PTYProcess(launch: l, rows: rows, cols: cols)
        var out = Data()
        var exit: TerminalExit?
        p.onOutput = { out.append($0) }
        p.onExit = { exit = $0 }
        before?(p)
        XCTAssertTrue(spin { exit != nil }, "process did not end")
        return (String(decoding: out, as: UTF8.self), exit)
    }

    func testEnvironmentIsBuiltFromTheAllowListOnly() {
        let app = ["IYAL_GATE_TOKEN": "canary-1", "OPENAI_API_KEY": "canary-2", "ANTHROPIC_API_KEY": "canary-3",
                   "GITHUB_TOKEN": "canary-4", "AWS_SECRET_ACCESS_KEY": "canary-5", "DYLD_INSERT_LIBRARIES": "/x",
                   "LANG": "ta_IN.UTF-8", "SSH_AUTH_SOCK": "/tmp/agent.sock"]
        let env = TerminalEnvironment.build(account: UserAccount(userName: "u", homeDirectory: "/Users/u", shell: "/bin/zsh"),
                                            shell: "/bin/zsh", appEnvironment: app)
        XCTAssertTrue(Set(env.keys).isSubset(of: TerminalEnvironment.allowedNames), "\(env.keys.sorted())")
        XCTAssertFalse(env.values.contains { $0.hasPrefix("canary") })
        XCTAssertNil(env["DYLD_INSERT_LIBRARIES"])
        XCTAssertEqual(env["LANG"], "ta_IN.UTF-8")
        XCTAssertEqual(env["HOME"], "/Users/u")
        XCTAssertEqual(env["TERM"], "xterm-256color")
        XCTAssertEqual(env["PATH"], TerminalEnvironment.defaultPath)
    }

    func testChildSeesOnlyTheGivenEnvironment() throws {
        setenv("IYAL_TEST_CANARY", "must-not-leak", 1)
        defer { unsetenv("IYAL_TEST_CANARY") }
        let env = TerminalEnvironment.build(account: .current, shell: "/bin/sh",
                                            appEnvironment: ProcessInfo.processInfo.environment)
        let (out, exit) = try run(launch("/usr/bin/env", [], env: env))
        XCTAssertEqual(exit, .code(0))
        XCTAssertFalse(out.contains("IYAL_TEST_CANARY"), out)
        let names = out.split(whereSeparator: \.isNewline).compactMap { $0.split(separator: "=").first.map(String.init) }
        XCTAssertFalse(names.isEmpty)
        for name in names {
            XCTAssertTrue(TerminalEnvironment.allowedNames.contains(name), "unexpected variable \(name)")
        }
    }

    func testChildHasControllingTerminalAndStartsInTheFolder() throws {
        let (out, exit) = try run(launch("/bin/sh", ["-c", "tty; pwd -P; ps -o tpgid= -p $$"]))
        XCTAssertEqual(exit, .code(0))
        XCTAssertTrue(out.contains("/dev/tty") || out.contains("/dev/pts/"), out)
        let real = (folder as NSString).resolvingSymlinksInPath
        XCTAssertTrue(out.contains(real) || out.contains(folder), out)
        // A controlling terminal has a foreground group: tpgid is not -1 (SPK-TERM-01 finding).
        let lines = out.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertFalse(lines.contains("-1"), out)
        XCTAssertTrue(lines.contains { Int($0).map { $0 > 0 } ?? false }, out)
    }

    func testExitCodeAndSignalAreReported() throws {
        XCTAssertEqual(try run(launch("/bin/sh", ["-c", "exit 3"])).1, .code(3))
        XCTAssertEqual(try run(launch("/bin/sh", ["-c", "kill -TERM $$"])).1, .signal(SIGTERM))
    }

    func testStartErrorsAreNamed() throws {
        XCTAssertThrowsError(try PTYProcess(launch: launch(folder + "/no-such-shell", []), rows: 24, cols: 80)) {
            XCTAssertEqual($0 as? TerminalStartError, .shellNotFound(path: folder + "/no-such-shell"))
        }
        let plain = folder + "/not-a-program"
        _ = FileManager.default.createFile(atPath: plain, contents: Data("text".utf8), attributes: [.posixPermissions: 0o644])
        XCTAssertThrowsError(try PTYProcess(launch: launch(plain, []), rows: 24, cols: 80)) {
            guard case .shellNotExecutable(let path, _)? = $0 as? TerminalStartError else { return XCTFail("\($0)") }
            XCTAssertEqual(path, plain)
        }
        var gone = launch("/bin/sh", ["-c", "true"])
        gone.workingDirectory = folder + "/removed"
        XCTAssertThrowsError(try PTYProcess(launch: gone, rows: 24, cols: 80)) {
            guard case .folderUnavailable? = $0 as? TerminalStartError else { return XCTFail("\($0)") }
        }
    }

    func testResizeReachesTheProgram() throws {
        let (out, _) = try run(launch("/bin/sh", ["-c", "sleep 0.5; stty size"]), before: { $0.resize(rows: 30, cols: 100) })
        XCTAssertTrue(out.contains("30 100"), out)
    }

    func testLastOutputArrivesBeforeTheExit() throws {
        let (out, exit) = try run(launch("/bin/sh", ["-c", "head -c 300000 /dev/zero | tr '\\0' a; echo; echo END-MARK"]))
        XCTAssertEqual(exit, .code(0))
        XCTAssertTrue(out.contains("END-MARK"))
        XCTAssertGreaterThanOrEqual(out.filter { $0 == "a" }.count, 300000)
    }

    func testCloseEndsTheProcessGroupAndReapsIt() throws {
        let p = try PTYProcess(launch: launch("/bin/sh", ["-c", "sleep 100 & sleep 100"]), rows: 24, cols: 80)
        var exit: TerminalExit?
        p.onExit = { exit = $0 }
        _ = spin(timeout: 0.3) { false }
        p.close(grace: 0.5)
        XCTAssertTrue(spin { exit != nil })
        XCTAssertEqual(kill(p.pid, 0), -1, "process still exists")
        XCTAssertEqual(errno, ESRCH)
        XCTAssertTrue(spin(timeout: 5) { kill(-p.pid, 0) == -1 }, "process group still has members")
    }

    func testNoSignalIsSentAfterTheProcessWasReaped() throws {
        let p = try PTYProcess(launch: launch("/bin/sh", ["-c", "exit 0"]), rows: 24, cols: 80)
        var exit: TerminalExit?
        p.onExit = { exit = $0 }
        XCTAssertTrue(spin { exit != nil })
        p.close(grace: 0.1)
        _ = spin(timeout: 0.5) { false }
        XCTAssertEqual(p.signalsSent, [], "a reaped pid or group must never be signalled (SPK-TERM-F1)")
    }

    /// V-CORE-T2-N1: at quit the app cannot wait for the 3 s timer. endAll waits briefly itself, then sends
    /// SIGKILL to a shell group that ignores the hang-up.
    func testQuitEndsAProgramThatIgnoresHangUp() throws {
        let stubborn = try PTYProcess(launch: launch("/bin/sh", ["-c", "trap '' HUP TERM; echo UP; while :; do sleep 0.1; done"]),
                                      rows: 24, cols: 80)
        let polite = try PTYProcess(launch: launch("/bin/sh", ["-c", "sleep 100"]), rows: 24, cols: 80)
        var out = Data()
        stubborn.onOutput = { out.append($0) }
        XCTAssertTrue(spin { String(decoding: out, as: UTF8.self).contains("UP") }, "trap not set yet")
        let killed = PTYProcess.endAll([stubborn, polite], wait: 0.5)
        XCTAssertEqual(killed.map(\.pid), [stubborn.pid])
        XCTAssertEqual(stubborn.exitStatus, .signal(SIGKILL))
        XCTAssertEqual(stubborn.signalsSent, [SIGHUP, SIGKILL])
        XCTAssertEqual(polite.signalsSent, [SIGHUP])
        XCTAssertNotNil(polite.exitStatus)
        XCTAssertTrue(spin(timeout: 5) { kill(-stubborn.pid, 0) == -1 }, "process group still has members")
    }

    /// Yazhini (PR #84): a program the shell runs as a job in its own process group, which ignores the hang-up,
    /// also gets SIGKILL at quit. Job control (`set -m`) puts it in its own group as the foreground job.
    func testQuitEndsAForegroundJobInItsOwnGroup() throws {
        let p = try PTYProcess(launch: launch("/bin/sh", ["-c",
            "set -m; /bin/sh -c 'trap \"\" HUP TERM; echo UP; while :; do sleep 0.1; done'"]), rows: 24, cols: 80)
        var out = Data()
        p.onOutput = { out.append($0) }
        XCTAssertTrue(spin { String(decoding: out, as: UTF8.self).contains("UP") }, "job did not start")
        XCTAssertTrue(spin { p.foregroundProgramName() != nil }, "job is not in its own foreground group")
        PTYProcess.endAll([p], wait: 0.5)
        XCTAssertEqual(p.foregroundSignalsSent, [SIGKILL])
        // The killed job is reaped by its new parent (launchd), which can take a moment.
        XCTAssertTrue(spin(timeout: 5) { p.isFinished }, "foreground job still in the session")
    }

    /// V-CORE-T2-N6: a large paste reaches a slow reader whole and in order (written from an offset, no copy of
    /// the rest after each partial write).
    func testLargeWriteArrivesWhole() throws {
        let size = 4 << 20
        let p = try PTYProcess(launch: launch("/bin/sh", ["-c", "stty raw -echo; echo READY; head -c \(size) | wc -c"]),
                               rows: 24, cols: 80)
        var out = Data()
        var exit: TerminalExit?
        p.onOutput = { out.append($0) }
        p.onExit = { exit = $0 }
        XCTAssertTrue(spin { String(decoding: out, as: UTF8.self).contains("READY") })
        p.write([UInt8](repeating: UInt8(ascii: "a"), count: size))
        XCTAssertTrue(spin(timeout: 30) { exit != nil }, "the reader did not get all bytes")
        XCTAssertTrue(String(decoding: out, as: UTF8.self).contains("\(size)"), String(decoding: out, as: UTF8.self))
    }

    /// Yazhini Y-3: an app descriptor with a high number (above 65536 when the limit allows it) does not leak into
    /// the shell. Before, the child closed descriptors only up to 65536.
    func testHighDescriptorDoesNotLeakIntoTheShell() throws {
        #if canImport(Darwin)
        let files = RLIMIT_NOFILE
        #else
        let files = __rlimit_resource_t(RLIMIT_NOFILE.rawValue)
        #endif
        var saved = rlimit()
        XCTAssertEqual(getrlimit(files, &saved), 0)
        defer { _ = setrlimit(files, &saved) }
        var raised = saved
        raised.rlim_cur = min(saved.rlim_max, 70_000)
        #if canImport(Darwin)
        // macOS also caps each process at kern.maxfilesperproc. A limit above it can be set, but descriptors above
        // it still cannot be opened, so ask for no more than the kernel allows.
        var perProcess: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.maxfilesperproc", &perProcess, &size, nil, 0) == 0, perProcess > 0 {
            raised.rlim_cur = min(raised.rlim_cur, rlim_t(perProcess))
        }
        #endif
        _ = setrlimit(files, &raised)
        let high = Int32(min(Int(getdtablesize()) - 1, 66_000))
        // If this machine cannot open a descriptor above 65536, the old code also passed here. That case is proven by
        // testCloseBoundCoversTheHighestOpenDescriptor, which needs no descriptors (Yazhini, PR #87).
        guard high > 65_536 else { return }
        let source = open("/dev/null", O_RDONLY)
        XCTAssertGreaterThanOrEqual(source, 0)
        XCTAssertEqual(dup2(source, high), high, "could not open descriptor \(high)")
        Darwin_or_Glibc_close(source)
        defer { Darwin_or_Glibc_close(high) }
        let (out, exit) = try run(launch("/bin/sh", ["-c", "if [ -e /dev/fd/\(high) ]; then echo LEAKED; else echo CLOSED; fi"]))
        XCTAssertEqual(exit, .code(0))
        XCTAssertTrue(out.contains("CLOSED"), "descriptor \(high) reached the shell: \(out)")
    }

    /// Yazhini Y-3 (pure): the child closes up to the highest open descriptor plus 64, even above 65536.
    func testCloseBoundCoversTheHighestOpenDescriptor() {
        XCTAssertEqual(iyal_pty_close_bound(1, 0, 256, 5), 256)
        XCTAssertEqual(iyal_pty_close_bound(1, 0, 1_000_000, 5), 65_536, "the soft limit is capped at 65536")
        XCTAssertEqual(iyal_pty_close_bound(1, 1, 0, 5), 65_536, "no limit is capped at 65536")
        XCTAssertEqual(iyal_pty_close_bound(0, 0, 0, 5), 256, "unknown limit")
        XCTAssertEqual(iyal_pty_close_bound(1, 0, 1_000_000, 66_000), 66_065, "a descriptor above the cap is covered")
        XCTAssertEqual(iyal_pty_close_bound(1, 1, 0, 70_000), 70_065)
        XCTAssertEqual(iyal_pty_close_bound(1, 0, 256, 300), 365, "above a small limit too")
        XCTAssertEqual(iyal_pty_close_bound(1, 0, 256, -1), 256, "highest unknown")
    }

    /// Yazhini (PR #87): a shell that was forked but not yet adopted when the app quits is killed.
    func testQuitKillsAShellThatIsStillBeingAdopted() throws {
        let gate = PTYProcess.SpawnGate.shared
        defer { gate.resetForTests() }
        // A shell is forked on a background thread; the main actor has not adopted it yet.
        let raw = PTYProcess.spawnForTesting(launch("/bin/sh", ["-c", "trap '' HUP; sleep 30"]))
        XCTAssertEqual(raw.fatal_stage, 0)
        PTYProcess.endAll([], wait: 0.1)
        var status: Int32 = 0
        XCTAssertTrue(spin(timeout: 5) { waitpid(raw.pid, &status, WNOHANG) == raw.pid }, "the shell survived the quit")
        XCTAssertEqual(status & 0x7f, SIGKILL)
        _ = Darwin_or_Glibc_close(raw.master)
        // After a quit has begun, a shell that finishes forking is killed at once.
        gate.killUnadopted(stopNewShells: true)
        let late = PTYProcess.spawnForTesting(launch("/bin/sh", ["-c", "trap '' HUP; sleep 30"]))
        XCTAssertTrue(spin(timeout: 5) { waitpid(late.pid, &status, WNOHANG) == late.pid }, "a late shell survived the quit")
        XCTAssertEqual(status & 0x7f, SIGKILL)
        // The master of a late shell is still open, so the object that adopts it owns a valid descriptor.
        XCTAssertNotEqual(fcntl(late.master, F_GETFD), -1, "the gate closed the master of a late shell")
        _ = Darwin_or_Glibc_close(late.master)
    }

    func testForegroundProgramIsSeen() throws {
        guard FileManager.default.isExecutableFile(atPath: "/bin/zsh") else { throw XCTSkip("needs /bin/zsh") }
        var env = TerminalEnvironment.build(account: .current, shell: "/bin/zsh", appEnvironment: [:])
        env["PS1"] = "READY%# "
        let p = try PTYProcess(launch: ShellLaunch(executable: "/bin/zsh", arguments: ["-zsh", "-f", "-i"],
                                                   environment: env, workingDirectory: folder), rows: 24, cols: 80)
        var out = ""
        p.onOutput = { out += String(decoding: $0, as: UTF8.self) }
        XCTAssertTrue(spin { out.contains("READY") }, out)
        XCTAssertNil(p.foregroundProgramName(), "idle prompt: no foreground program (C01)")
        p.write(Array("sleep 30\r".utf8))
        XCTAssertTrue(spin { p.foregroundProgramName() == "sleep" }, "foreground: \(p.foregroundProgramName() ?? "nil")")
        p.write([0x03])  // Ctrl-C reaches the foreground group
        XCTAssertTrue(spin { p.foregroundProgramName() == nil })
        var exit: TerminalExit?
        p.onExit = { exit = $0 }
        p.close(grace: 1)
        XCTAssertTrue(spin { exit != nil })
    }

    func testManyStartsLeaveNoDescriptorsOrZombies() throws {
        func openDescriptors() -> Int { (0..<1024).filter { fcntl(Int32($0), F_GETFD) != -1 }.count }
        _ = try run(launch("/usr/bin/true", []))
        let before = openDescriptors()
        for _ in 0..<40 { _ = try run(launch("/usr/bin/true", [])) }
        _ = spin(timeout: 0.3) { false }
        XCTAssertEqual(openDescriptors(), before)
    }
}

#if canImport(Darwin)
@discardableResult private func Darwin_or_Glibc_close(_ fd: Int32) -> Int32 { Darwin.close(fd) }
#else
@discardableResult private func Darwin_or_Glibc_close(_ fd: Int32) -> Int32 { Glibc.close(fd) }
#endif
