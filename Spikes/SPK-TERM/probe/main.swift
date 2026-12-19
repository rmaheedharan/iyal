// SPK-TERM-01 PTY probe (M0-11f, TD-010). Spike code only: it is not production code and is not part of the app.
// Measures the openpty-style PTY backend the M0-04 plan recommends: posix_openpt + posix_spawn with
// POSIX_SPAWN_SETSID (+ POSIX_SPAWN_CLOEXEC_DEFAULT on macOS), non-blocking master, DispatchSourceRead with
// back-pressure, TIOCSWINSZ resize, process-group signals, an allow-list child environment.
//
// Usage: probe <fx-term-tui path> <scratch dir> <label>
// Prints one line per check: "RESULT <label> <check> PASS|FAIL|INFO <detail>". Exit code 0 even when a check fails,
// so one run records every result; the runner script counts FAIL lines.
// Builds on macOS (the product) and on Linux (only to type-check and to compare behavior; Linux is not the product).

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Dispatch
import Foundation

// MARK: - Small helpers

let args = CommandLine.arguments
guard args.count >= 4 else {
    FileHandle.standardError.write("usage: probe <fx-term-tui> <scratch dir> <label>\n".data(using: .utf8)!)
    exit(2)
}
let fixture = args[1]
let scratch = args[2]
let label = args[3]
var failCount = 0

func report(_ check: String, _ ok: Bool?, _ detail: String) {
    let verdict = ok == nil ? "INFO" : (ok! ? "PASS" : "FAIL")
    if ok == false { failCount += 1 }
    let clean = detail.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: " | ")
    print("RESULT \(label) \(check) \(verdict) \(clean)")
    fflush(stdout)
}

func errnoText(_ e: Int32) -> String { "\(e) (\(String(cString: strerror(e))))" }

func monotonicMs() -> Double {
    var ts = timespec()
    clock_gettime(CLOCK_MONOTONIC, &ts)
    return Double(ts.tv_sec) * 1000 + Double(ts.tv_nsec) / 1_000_000
}

func openFdCount() -> Int {
    var n = 0
    for fd in 0..<1024 where fcntl(Int32(fd), F_GETFD) != -1 { n += 1 }
    return n
}

/// FNV-1a 64, same as the fixture's checksum mode.
struct FNV {
    var h: UInt64 = 1469598103934665603
    var count: UInt64 = 0
    mutating func add(_ b: UInt8) { h ^= UInt64(b); h = h &* 1099511628211; count += 1 }
    mutating func add<S: Sequence>(_ s: S) where S.Element == UInt8 { for b in s { add(b) } }
}

/// Same pattern as fx-term-tui.c pattern_byte.
func patternByte(_ i: UInt64) -> UInt8 {
    let col = i % 64
    if col == 63 { return 10 }
    let line = i / 64
    return UInt8(33 + (line &* 7 &+ col) % 94)
}

// MARK: - Environment allow-list (AC-TERM-011)

/// The child environment is built from an explicit allow-list, never copied from the app process.
func childEnvironment(extra: [String: String] = [:]) -> [String] {
    let pass = ["HOME", "USER", "LOGNAME", "PATH", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE", "SHELL"]
    var env: [String: String] = [:]
    for k in pass { if let v = getenv(k) { env[k] = String(cString: v) } }
    if env["PATH"] == nil { env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin" }
    if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
    env["TERM"] = "xterm-256color"
    env["COLORTERM"] = "truecolor"
    for (k, v) in extra { env[k] = v }
    return env.map { "\($0.key)=\($0.value)" }.sorted()
}

func inheritedEnvironment() -> [String] {
    ProcessInfo.processInfo.environment.map { "\($0.key)=\($0.value)" }
}

// MARK: - PTY session (spike shape of the future TerminalEngine backend)

enum SpawnStyle: String { case inheritSlave = "dup2-slave", openSlaveInChild = "open-in-child", helper = "helper" }

/// pty-exec-helper next to the fixture: makes the slave the controlling terminal, then execs the real program.
let helperPath = ((fixture as NSString).deletingLastPathComponent as NSString).appendingPathComponent("pty-exec-helper")

enum SpawnError: Error, CustomStringConvertible {
    case pty(String), spawn(Int32)
    var description: String {
        switch self {
        case .pty(let s): return "pty: \(s)"
        case .spawn(let e): return "posix_spawn: \(errnoText(e))"
        }
    }
}

#if !canImport(Darwin)
// Linux only (type-check and comparison runs): glibc hides these behind _XOPEN_SOURCE/_GNU_SOURCE.
@_silgen_name("posix_openpt") func posix_openpt(_ flags: Int32) -> Int32
@_silgen_name("grantpt") func grantpt(_ fd: Int32) -> Int32
@_silgen_name("unlockpt") func unlockpt(_ fd: Int32) -> Int32
@_silgen_name("ptsname") func ptsname(_ fd: Int32) -> UnsafeMutablePointer<CChar>?
let POSIX_SPAWN_SETSID: Int32 = 0x80
#endif

#if canImport(Darwin)
typealias SpawnAttr = posix_spawnattr_t?
typealias SpawnActions = posix_spawn_file_actions_t?
func blankAttr() -> SpawnAttr { nil }
func blankActions() -> SpawnActions { nil }
#else
typealias SpawnAttr = posix_spawnattr_t
typealias SpawnActions = posix_spawn_file_actions_t
func blankAttr() -> SpawnAttr { posix_spawnattr_t() }
func blankActions() -> SpawnActions { posix_spawn_file_actions_t() }
#endif

func setWinsize(_ fd: Int32, rows: UInt16, cols: UInt16) -> Int32 {
    var ws = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
    return ioctl(fd, UInt(TIOCSWINSZ), &ws)
}

final class PTYSession {
    let master: Int32
    let pid: pid_t
    let slavePath: String
    private(set) var output = [UInt8]()
    private(set) var exitStatus: Int32? = nil

    init(argv: [String], env: [String], cwd: String? = nil, rows: UInt16 = 24, cols: UInt16 = 80,
         style: SpawnStyle = .helper, path: String? = nil) throws {
        let m = posix_openpt(O_RDWR | O_NOCTTY)
        guard m >= 0 else { throw SpawnError.pty("posix_openpt \(errnoText(errno))") }
        guard grantpt(m) == 0, unlockpt(m) == 0, let namePtr = ptsname(m) else {
            let e = errno; close(m); throw SpawnError.pty("grantpt/unlockpt/ptsname \(errnoText(e))")
        }
        let name = String(cString: namePtr)
        _ = fcntl(m, F_SETFD, FD_CLOEXEC)
        _ = setWinsize(m, rows: rows, cols: cols)
        let s = open(name, O_RDWR | O_NOCTTY | O_CLOEXEC)
        guard s >= 0 else { let e = errno; close(m); throw SpawnError.pty("open slave \(errnoText(e))") }
        _ = setWinsize(s, rows: rows, cols: cols)  // macOS: a size set on the master before the slave opens is lost
        // termios defaults: UTF-8 input editing (IUTF8), everything else as the kernel default.
        var t = termios()
        if tcgetattr(s, &t) == 0 {
            t.c_iflag |= tcflag_t(IUTF8)
            _ = tcsetattr(s, TCSANOW, &t)
        }

        var attr: SpawnAttr = blankAttr()
        var acts: SpawnActions = blankActions()
        posix_spawnattr_init(&attr)
        posix_spawn_file_actions_init(&acts)
        defer { posix_spawnattr_destroy(&attr); posix_spawn_file_actions_destroy(&acts) }

        var flags = Int32(POSIX_SPAWN_SETSID) | Int32(POSIX_SPAWN_SETSIGDEF) | Int32(POSIX_SPAWN_SETSIGMASK)
        #if canImport(Darwin)
        flags |= Int32(POSIX_SPAWN_CLOEXEC_DEFAULT)
        #endif
        posix_spawnattr_setflags(&attr, Int16(truncatingIfNeeded: flags))
        // Reset every catchable signal to default and clear the mask: the app's ignored SIGPIPE must not leak.
        var all = sigset_t()
        sigfillset(&all)
        posix_spawnattr_setsigdefault(&attr, &all)
        var none = sigset_t()
        sigemptyset(&none)
        posix_spawnattr_setsigmask(&attr, &none)

        switch style {
        case .inheritSlave, .helper:
            posix_spawn_file_actions_adddup2(&acts, s, 0)
            posix_spawn_file_actions_adddup2(&acts, s, 1)
            posix_spawn_file_actions_adddup2(&acts, s, 2)
        case .openSlaveInChild:
            // Opening the slave in the child after setsid lets the kernel make it the controlling terminal.
            posix_spawn_file_actions_addopen(&acts, 0, name, O_RDWR, 0)
            posix_spawn_file_actions_adddup2(&acts, 0, 1)
            posix_spawn_file_actions_adddup2(&acts, 0, 2)
        }
        if let cwd {
            #if canImport(Darwin)
            posix_spawn_file_actions_addchdir_np(&acts, cwd)
            #else
            posix_spawn_file_actions_addchdir_np(&acts, cwd)
            #endif
        }

        var exe = path ?? argv[0]
        var fullArgv = argv
        if style == .helper { fullArgv = [helperPath, exe] + argv; exe = helperPath }
        var cargv: [UnsafeMutablePointer<CChar>?] = fullArgv.map { strdup($0) } + [nil]
        var cenv: [UnsafeMutablePointer<CChar>?] = env.map { strdup($0) } + [nil]
        defer { cargv.forEach { free($0) }; cenv.forEach { free($0) } }
        var p: pid_t = 0
        let rc = posix_spawn(&p, exe, &acts, &attr, &cargv, &cenv)
        close(s)  // the parent must not keep the slave open, or it never sees EOF
        guard rc == 0 else { close(m); throw SpawnError.spawn(rc) }
        _ = fcntl(m, F_SETFL, fcntl(m, F_GETFL) | O_NONBLOCK)
        master = m
        pid = p
        slavePath = name
    }

    /// Reads what is available within `ms`. Returns false at EOF (0 or EIO).
    @discardableResult
    func pump(ms: Int) -> Bool {
        var pfd = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
        let n = poll(&pfd, 1, Int32(ms))
        if n <= 0 { return true }
        var buf = [UInt8](repeating: 0, count: 65536)
        while true {
            let k = read(master, &buf, buf.count)
            if k > 0 { output.append(contentsOf: buf[0..<k]); continue }
            if k == 0 { return false }
            if errno == EAGAIN || errno == EINTR { return true }
            return false  // EIO: slave side closed
        }
    }

    var text: String { String(decoding: output, as: UTF8.self) }

    /// Pumps until `needle` appears in the output (searched from `from`) or the time runs out.
    @discardableResult
    func wait(for needle: String, from: Int = 0, timeoutMs: Double = 5000) -> Bool {
        let end = monotonicMs() + timeoutMs
        while monotonicMs() < end {
            if String(decoding: output[min(from, output.count)...], as: UTF8.self).contains(needle) { return true }
            if !pump(ms: 50) {
                return String(decoding: output[min(from, output.count)...], as: UTF8.self).contains(needle)
            }
        }
        return false
    }

    func send(_ s: String) { send(Array(s.utf8)) }
    func send(_ bytes: [UInt8]) {
        var off = 0
        while off < bytes.count {
            let k = bytes[off...].withUnsafeBufferPointer { write(master, $0.baseAddress, $0.count) }
            if k > 0 { off += k; continue }
            if errno == EAGAIN || errno == EINTR { _ = pump(ms: 5); continue }
            break
        }
    }

    /// Waits for the child to exit (reaps it: no zombie). Returns the raw wait status or nil on timeout.
    func reap(timeoutMs: Double = 5000) -> Int32? {
        if let s = exitStatus { return s }
        let end = monotonicMs() + timeoutMs
        while monotonicMs() < end {
            var st: Int32 = 0
            let r = waitpid(pid, &st, WNOHANG)
            if r == pid { exitStatus = st; return st }
            if r < 0 { return nil }
            _ = pump(ms: 20)
        }
        return nil
    }

    func closeMaster() { close(master) }
}

func statusText(_ st: Int32?) -> String {
    guard let st else { return "timeout" }
    let sig = st & 0x7f
    if sig == 0 { return "exit \((st >> 8) & 0xff)" }
    return "signal \(sig)"
}

func exitedBySignal(_ st: Int32?, _ sig: Int32) -> Bool { guard let st else { return false }; return (st & 0x7f) == sig }
func exitedCleanly(_ st: Int32?) -> Bool { guard let st else { return false }; return st == 0 }

func line(_ text: String, tag: String) -> String? {
    text.replacingOccurrences(of: "\r", with: "").split(separator: "\n")
        .last { $0.hasPrefix(tag + " ") }.map(String.init)
}

/// True if the process exists and is not a zombie. (Linux containers often have no init that reaps orphans.)
func alive(_ pid: pid_t) -> Bool {
    guard kill(pid, 0) == 0 else { return false }
    #if canImport(Darwin)
    return true
    #else
    let stat = (try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8)) ?? ""
    guard let close = stat.lastIndex(of: ")") else { return true }
    return !stat[stat.index(close, offsetBy: 2)...].hasPrefix("Z")
    #endif
}

func processName(_ pid: pid_t) -> String {
    #if canImport(Darwin)
    var buf = [CChar](repeating: 0, count: 1024)
    let n = proc_name(pid, &buf, UInt32(buf.count))
    return n > 0 ? String(cString: buf) : "(proc_name failed \(errnoText(errno)))"
    #else
    return (try? String(contentsOfFile: "/proc/\(pid)/comm", encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "(unknown)"
    #endif
}

func processCwd(_ pid: pid_t) -> String {
    #if canImport(Darwin)
    var info = proc_vnodepathinfo()
    let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
    let n = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size)
    guard n == size else { return "(proc_pidinfo failed \(errnoText(errno)))" }
    return withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
        String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
    }
    #else
    return (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(pid)/cwd")) ?? "(unknown)"
    #endif
}

func userShell() -> String {
    if let pw = getpwuid(getuid()), let sh = pw.pointee.pw_shell { return String(cString: sh) }
    return "/bin/zsh"
}

// MARK: - Checks

print("INFO \(label) start pid=\(getpid()) shell=\(userShell()) fixture=\(fixture)")
#if canImport(Darwin)
if let c = getenv("APP_SANDBOX_CONTAINER_ID") { print("INFO \(label) sandbox container=\(String(cString: c))") }
else { print("INFO \(label) sandbox container=(none)") }
#endif

setenv("IYAL_SPIKE_CANARY", "spk-term-canary-not-a-secret", 1)
signal(SIGPIPE, SIG_IGN)  // as a Foundation/AppKit app usually has; checks that the child does not inherit it

// 1. Basic spawn, controlling terminal, session, fd hygiene, env allow-list, signal state (both spawn styles).
for style in [SpawnStyle.inheritSlave, .openSlaveInChild, .helper] {
    let extraFd = open("/dev/null", O_RDONLY)  // NOT close-on-exec: must still not reach the child
    do {
        let s = try PTYSession(argv: [fixture, "report"], env: childEnvironment(), style: style)
        s.wait(for: "ENV ", timeoutMs: 5000)
        _ = s.wait(for: "\n", from: s.output.count, timeoutMs: 300)
        let st = s.reap()
        let t = s.text
        let ctty = line(t, tag: "CTTY") ?? "?"
        let ids = line(t, tag: "PID") ?? "?"
        let parts = ids.split(separator: " ")
        let sidOk = parts.count >= 8 && parts[1] == parts[3] && parts[3] == parts[5] && parts[5] == parts[7]
        report("spawn-\(style.rawValue)", exitedCleanly(st), "\(statusText(st)) tty=\(line(t, tag: "TTY") ?? "?")")
        // Only the helper style is expected to give a controlling terminal on macOS; the others are recorded facts.
        let cttyOk = ctty == "CTTY yes" && sidOk
        report("ctty-\(style.rawValue)", style == .helper ? cttyOk : nil, "\(ctty); \(ids) (want PID=SID=PGID=TPGID)")
        let fds = line(t, tag: "FDS") ?? "?"
        report("fd-hygiene-\(style.rawValue)", fds.contains("(extra 0)"), fds)
        let env = line(t, tag: "ENV") ?? "?"
        report("env-allowlist-\(style.rawValue)", env.contains("CANARY=absent") && env.contains("TERM=xterm-256color"), env)
        let sig = line(t, tag: "SIG") ?? "?"
        report("signal-state-\(style.rawValue)", sig.contains("PIPE=default") && sig.contains("BLOCKED=0"), sig)
        s.closeMaster()
    } catch {
        report("spawn-\(style.rawValue)", false, "\(error)")
    }
    close(extraFd)
}

// 1b. Negative control: passing the app environment through does leak the canary (proves the check can fail).
do {
    let s = try PTYSession(argv: [fixture, "report"], env: inheritedEnvironment())
    s.wait(for: "ENV ")
    _ = s.reap()
    report("env-negative-control", (line(s.text, tag: "ENV") ?? "").contains("CANARY=PRESENT"),
           "inherited env shows the canary, so the allow-list check is meaningful")
    s.closeMaster()
} catch { report("env-negative-control", false, "\(error)") }

// 2. Working directory with spaces and Unicode.
do {
    let dir = scratch + "/iyal spike தமிழ் é"
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let s = try PTYSession(argv: [fixture, "report"], env: childEnvironment(), cwd: dir)
    s.wait(for: "ENV ")
    _ = s.reap()
    let cwd = line(s.text, tag: "CWD") ?? "?"
    report("cwd-unicode", cwd.hasSuffix("iyal spike தமிழ் é") || cwd.precomposedStringWithCanonicalMapping
        .hasSuffix("iyal spike தமிழ் é".precomposedStringWithCanonicalMapping), cwd)
    s.closeMaster()
} catch { report("cwd-unicode", false, "\(error)") }

// 3. Missing executable and permission denied are distinct errors (UX lifecycle states).
do {
    _ = try PTYSession(argv: ["/nonexistent/iyal-shell"], env: childEnvironment(), style: .inheritSlave)
    report("missing-executable", false, "spawn unexpectedly succeeded")
} catch SpawnError.spawn(let e) {
    report("missing-executable", e == ENOENT, "posix_spawn returned \(errnoText(e))")
} catch { report("missing-executable", false, "\(error)") }
do {
    let p = scratch + "/not-executable.sh"
    _ = FileManager.default.createFile(atPath: p, contents: Data("#!/bin/sh\necho hi\n".utf8))
    chmod(p, 0o644)
    let s = try PTYSession(argv: [p], env: childEnvironment(), style: .inheritSlave)
    // Some systems report EACCES from posix_spawn, others exit 127 in the child. Record both.
    let st = s.reap()
    report("permission-denied", nil, "spawn returned 0, child \(statusText(st))")
    s.closeMaster()
} catch SpawnError.spawn(let e) {
    report("permission-denied", e == EACCES, "posix_spawn returned \(errnoText(e))")
} catch { report("permission-denied", false, "\(error)") }

// 3b. Through the helper, a missing program is an exit code (127), so the app must check the path before spawning.
do {
    let s = try PTYSession(argv: ["/nonexistent/iyal-shell"], env: childEnvironment())
    let st = s.reap()
    report("missing-executable-helper", st.map { ($0 >> 8) & 0xff } == 127 && (st.map { $0 & 0x7f } == 0),
           "child \(statusText(st)); helper message: \(s.text.trimmingCharacters(in: .whitespacesAndNewlines))")
    s.closeMaster()
} catch { report("missing-executable-helper", false, "\(error)") }

// 4. Resize storm: 100 resizes in about 1 s; the child's last reported size equals the last size set.
do {
    let s = try PTYSession(argv: [fixture, "size", "1500"], env: childEnvironment())
    s.wait(for: "SIZE 24 80")
    var lastR: UInt16 = 0, lastC: UInt16 = 0
    var ioctlFail = 0
    let t0 = monotonicMs()
    for i in 0..<100 {
        lastR = UInt16(20 + i % 40); lastC = UInt16(60 + (i * 7) % 120)
        if setWinsize(s.master, rows: lastR, cols: lastC) != 0 { ioctlFail += 1 }
        s.pump(ms: 10)
    }
    let ms = monotonicMs() - t0
    s.wait(for: "DONE", timeoutMs: 5000)
    let st = s.reap()
    let sizes = s.text.replacingOccurrences(of: "\r", with: "").split(separator: "\n").filter { $0.hasPrefix("SIZE ") }
    let last = sizes.last.map(String.init) ?? "?"
    report("resize-storm", last == "SIZE \(lastR) \(lastC)" && ioctlFail == 0 && exitedCleanly(st),
           "100 resizes in \(Int(ms)) ms, child saw \(sizes.count) SIGWINCH reports, last=\(last), want SIZE \(lastR) \(lastC), ioctl failures \(ioctlFail)")
    s.closeMaster()
} catch { report("resize-storm", false, "\(error)") }

// 5. Ctrl-C from the line discipline reaches the foreground process (needs a real controlling terminal).
for (name, byte, sig) in [("ctrl-c", UInt8(3), SIGINT), ("ctrl-backslash", UInt8(0x1c), SIGQUIT)] {
    do {
        let s = try PTYSession(argv: [fixture, "wait-signal"], env: childEnvironment())
        s.wait(for: "READY")
        s.send([byte])
        let st = s.reap(timeoutMs: 3000)
        report(name, exitedBySignal(st, sig), "child \(statusText(st)), want signal \(sig)")
        if st == nil { kill(s.pid, SIGKILL); _ = s.reap() }
        s.closeMaster()
    } catch { report(name, false, "\(error)") }
}

// 6. Keyboard bytes arrive unchanged in raw mode (input checksum).
do {
    let s = try PTYSession(argv: [fixture, "checksum"], env: childEnvironment())
    s.wait(for: "READY")
    var input: [UInt8] = Array("hello இயல் 中文 🙂".utf8)
    input += [0x1b, 0x5b, 0x41, 0x1b, 0x4f, 0x50, 0x1b, 0x5b, 0x32, 0x30, 0x30, 0x7e, 0x09, 0x0d, 0x7f, 0x03, 0x1a]
    for i in 0..<5000 { input.append(UInt8(32 + i % 90)) }  // longer than one canonical line buffer
    var want = FNV(); want.add(input)
    s.send(input + [0x04])
    let from = 0
    s.wait(for: "SUM ", from: from, timeoutMs: 5000)
    _ = s.wait(for: "\n", from: s.output.count - 1, timeoutMs: 500)
    let st = s.reap()
    let got = line(s.text, tag: "SUM") ?? "?"
    let expect = "SUM \(want.count) \(String(format: "%016llx", want.h))"
    report("input-bytes", got == expect && exitedCleanly(st), "got \(got), want \(expect)")
    s.closeMaster()
} catch { report("input-bytes", false, "\(error)") }

// 7. Login shell: prompt, command, exit (user's shell from the user database, not $SHELL alone).
do {
    let sh = userShell()
    let base = (sh as NSString).lastPathComponent
    let s = try PTYSession(argv: ["-" + base, "-i"], env: childEnvironment(), path: sh)
    s.pump(ms: 800)
    s.send("echo IYAL$((6*7))\r")
    let ok = s.wait(for: "IYAL42", timeoutMs: 8000)
    s.send("exit\r")
    let st = s.reap(timeoutMs: 5000)
    report("login-shell", ok && st != nil, "shell \(sh) as login; command output \(ok ? "seen" : "missing"); \(statusText(st))")
    if st == nil { kill(-s.pid, SIGKILL); _ = s.reap() }
    s.closeMaster()
} catch { report("login-shell", false, "\(error)") }

// 8. Job control, foreground process detection and cwd discovery with zsh (no rc files, so it is deterministic).
if FileManager.default.isExecutableFile(atPath: "/bin/zsh") {
    do {
        let s = try PTYSession(argv: ["zsh", "-f", "-i"], env: childEnvironment(), cwd: scratch, path: "/bin/zsh")
        // zsh drops typeahead while its line editor starts: wait until a first command has really run.
        s.pump(ms: 300)
        s.send("echo READY-$((2+3))\r")
        let ready = s.wait(for: "READY-5", timeoutMs: 5000)
        s.pump(ms: 200)
        s.send("cd /tmp && sleep 30\r")
        var fg = tcgetpgrp(s.master)
        let fgEnd = monotonicMs() + 4000
        while (fg <= 0 || fg == s.pid) && monotonicMs() < fgEnd { s.pump(ms: 50); fg = tcgetpgrp(s.master) }
        Thread.sleep(forTimeInterval: 0.2)
        let fgName = fg > 0 ? processName(fg) : "(tcgetpgrp \(errnoText(errno)))"
        report("foreground-process", fg > 0 && fg != s.pid && fgName == "sleep",
               "zsh ready=\(ready); tcgetpgrp(master)=\(fg) name=\(fgName), shell pid \(s.pid)"
               + (fgName == "sleep" ? "" : "; output tail: " + String(s.text.suffix(300)).debugDescription))
        let cwd = processCwd(s.pid)
        report("cwd-discovery", cwd.hasSuffix("/tmp"), "shell cwd by process inspection: \(cwd)")
        let mark = s.output.count
        s.send([0x1a])  // Ctrl-Z
        let suspended = s.wait(for: "suspended", from: mark, timeoutMs: 3000)
        let fgAfter = tcgetpgrp(s.master)
        s.send("jobs; echo JC-$((1+1))\r")
        let jobs = s.wait(for: "JC-2", from: mark, timeoutMs: 3000)
        s.send("kill -9 %1; exit\r")
        s.send("exit\r")
        let st = s.reap(timeoutMs: 5000)
        report("job-control", suspended && jobs && fgAfter == s.pid,
               "Ctrl-Z suspended=\(suspended), shell back in foreground=\(fgAfter == s.pid), jobs ran=\(jobs), \(statusText(st))")
        if st == nil { kill(-s.pid, SIGKILL); _ = s.reap() }
        s.closeMaster()
    } catch { report("job-control", false, "\(error)") }
} else { report("job-control", nil, "/bin/zsh not present") }

// 9. Process-group termination leaves no children, two ways: SIGHUP to the group, and closing the master.
for way in ["killpg-sighup", "close-master"] {
    do {
        let s = try PTYSession(argv: [fixture, "grandchildren", "3"], env: childEnvironment())
        s.wait(for: "KIDS")
        _ = s.wait(for: "\n", from: s.output.count - 1, timeoutMs: 500)
        let kids = (line(s.text, tag: "KIDS") ?? "").split(separator: " ").dropFirst().compactMap { pid_t($0) }
        if way == "killpg-sighup" { killpg(s.pid, SIGHUP) } else { s.closeMaster() }
        let st = s.reap(timeoutMs: 3000)
        Thread.sleep(forTimeInterval: 0.5)  // grandchildren are reparented and reaped by launchd/init
        let left = kids.filter { alive($0) }
        report("group-terminate-\(way)", exitedBySignal(st, SIGHUP) && kids.count == 3 && left.isEmpty,
               "child \(statusText(st)); grandchildren \(kids.count), still alive \(left.count)")
        left.forEach { kill($0, SIGKILL) }
        if st == nil { kill(-s.pid, SIGKILL); _ = s.reap() }
        if way == "killpg-sighup" { s.closeMaster() }
    } catch { report("group-terminate-\(way)", false, "\(error)") }
}

// 10. 1,000 spawn/exit cycles: no zombies, no fd leak.
if true {
    let before = openFdCount()
    var failures = 0
    let t0 = monotonicMs()
    for _ in 0..<1000 {
        do {
            let s = try PTYSession(argv: ["/usr/bin/true"], env: childEnvironment())
            if s.reap(timeoutMs: 3000) == nil { failures += 1; kill(s.pid, SIGKILL); _ = s.reap() }
            s.closeMaster()
        } catch { failures += 1 }
    }
    let ms = monotonicMs() - t0
    var st: Int32 = 0
    let zombie = waitpid(-1, &st, WNOHANG)
    let noChildren = zombie == -1 && errno == ECHILD
    let after = openFdCount()
    report("spawn-cycles", failures == 0 && noChildren && after == before,
           "1000 cycles in \(Int(ms)) ms; failures \(failures); unreaped children \(noChildren ? 0 : 1)+; fds before \(before) after \(after)")
}

// 11. 20 concurrent sessions: each gets only its own input (no cross-talk).
do {
    var sessions: [(PTYSession, String)] = []
    for i in 0..<20 {
        let s = try PTYSession(argv: [fixture, "checksum"], env: childEnvironment())
        var f = FNV(); let payload = String(repeating: "session-\(i)-", count: 50 + i); f.add(Array(payload.utf8))
        sessions.append((s, "SUM \(f.count) \(String(format: "%016llx", f.h))"))
        s.wait(for: "READY")
        s.send(payload)
    }
    for (s, _) in sessions { s.send([0x04]) }
    var ok = 0
    for (s, want) in sessions {
        s.wait(for: "SUM ")
        _ = s.wait(for: "\n", from: s.output.count - 1, timeoutMs: 500)
        if line(s.text, tag: "SUM") == want { ok += 1 }
        _ = s.reap(); s.closeMaster()
    }
    report("concurrent-20", ok == 20, "\(ok)/20 sessions got exactly their own input")
} catch { report("concurrent-20", false, "\(error)") }

// 12. Flood throughput and back-pressure with DispatchSourceRead (the planned I/O design).
/// Reads the master on a dedicated queue into a bounded buffer. When the buffer is full the source is suspended,
/// so the kernel PTY buffer fills and the child blocks in write(). Bytes are never dropped.
final class PumpedReader {
    let fd: Int32
    let queue = DispatchQueue(label: "spk-term.reader")
    let source: DispatchSourceRead
    let cap: Int
    private let lock = NSLock()
    private var buffer = [UInt8]()
    private(set) var suspended = false
    private(set) var eof = false
    private(set) var highWater = 0

    init(fd: Int32, cap: Int) {
        self.fd = fd; self.cap = cap
        source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [unowned self] in self.readAvailable() }
        source.resume()
    }

    private func readAvailable() {
        var tmp = [UInt8](repeating: 0, count: 65536)
        while true {
            lock.lock()
            let room = cap - buffer.count
            lock.unlock()
            if room <= 0 {
                lock.lock(); if !suspended { suspended = true; source.suspend() }; lock.unlock()
                return
            }
            let k = read(fd, &tmp, min(room, tmp.count))
            if k > 0 {
                lock.lock(); buffer.append(contentsOf: tmp[0..<k]); highWater = max(highWater, buffer.count); lock.unlock()
                continue
            }
            if k < 0 && (errno == EAGAIN || errno == EINTR) { return }
            lock.lock(); eof = true; lock.unlock()
            source.cancel()
            return
        }
    }

    /// Consumer takes everything buffered; resumes the source if it was suspended.
    func take() -> [UInt8] {
        lock.lock()
        let out = buffer
        buffer.removeAll(keepingCapacity: true)
        let wasSuspended = suspended
        suspended = false
        lock.unlock()
        if wasSuspended { source.resume() }
        return out
    }

    var isEOF: Bool { lock.lock(); defer { lock.unlock() }; return eof }
    var isSuspended: Bool { lock.lock(); defer { lock.unlock() }; return suspended }
}

func floodRun(bytes: UInt64, pauseAfter: Int?, pauseSeconds: Double) -> (ok: Bool, detail: String) {
    do {
        let s = try PTYSession(argv: [fixture, "flood", "\(bytes)"], env: childEnvironment())
        let reader = PumpedReader(fd: s.master, cap: 1 << 20)
        var got = FNV()
        var paused = false
        var childAliveWhilePaused = false
        var suspendedWhilePaused = false
        let t0 = monotonicMs()
        var pauseMs = 0.0
        while true {
            let chunk = reader.take()
            got.add(chunk)
            if let p = pauseAfter, !paused, got.count >= UInt64(p) {
                paused = true
                let pt = monotonicMs()
                Thread.sleep(forTimeInterval: pauseSeconds)
                suspendedWhilePaused = reader.isSuspended
                var st: Int32 = 0
                childAliveWhilePaused = waitpid(s.pid, &st, WNOHANG) == 0
                pauseMs = monotonicMs() - pt
            }
            if chunk.isEmpty {
                if reader.isEOF { break }
                Thread.sleep(forTimeInterval: 0.001)
            }
            if monotonicMs() - t0 > 120_000 { break }
        }
        let rest = reader.take(); got.add(rest)
        let ms = monotonicMs() - t0 - pauseMs
        let st = s.reap(timeoutMs: 5000)
        var want = FNV()
        for i in 0..<bytes { want.add(patternByte(i)) }
        let same = got.count == want.count && got.h == want.h
        let mbps = Double(bytes) / 1_048_576 / (ms / 1000)
        var detail = "\(bytes) bytes, received \(got.count), checksum \(same ? "equal" : "DIFFERENT"), \(String(format: "%.1f", mbps)) MiB/s, buffer high-water \(reader.highWater), child \(statusText(st))"
        var ok = same && exitedCleanly(st)
        if pauseAfter != nil {
            detail += "; during \(pauseSeconds) s consumer pause: reader suspended=\(suspendedWhilePaused), child blocked (alive)=\(childAliveWhilePaused)"
            ok = ok && childAliveWhilePaused && suspendedWhilePaused && reader.highWater <= (1 << 20)
        }
        s.closeMaster()
        return (ok, detail)
    } catch { return (false, "\(error)") }
}

let flood = floodRun(bytes: 256 << 20, pauseAfter: nil, pauseSeconds: 0)
report("flood-throughput", flood.ok, flood.detail)
let bp = floodRun(bytes: 64 << 20, pauseAfter: 8 << 20, pauseSeconds: 2)
report("backpressure", bp.ok, bp.detail)

// 13. Sandbox and shell environment facts (INFO; compared between the sandbox ON and OFF runs).
do {
    let sh = userShell()
    let base = (sh as NSString).lastPathComponent
    let cmd = "echo RC=${IYAL_SPK_RC_MARK:-none}; echo HOMEVAR=$HOME; "
        + "(ls ~ >/dev/null 2>&1 && echo LSHOME=ok) || echo LSHOME=denied; "
        + "echo GIT=$(/usr/bin/git --version 2>&1 | head -1); "
        + "(touch ~/iyal-spk-term-write-probe 2>/dev/null && echo WRITEHOME=ok && rm -f ~/iyal-spk-term-write-probe) || echo WRITEHOME=denied; "
        + "echo SBX=${APP_SANDBOX_CONTAINER_ID:-none}; echo FACTS-END"
    let s = try PTYSession(argv: ["-" + base, "-l", "-c", cmd], env: childEnvironment(), path: sh)
    s.wait(for: "FACTS-END", timeoutMs: 15000)
    let st = s.reap()
    let facts = s.text.replacingOccurrences(of: "\r", with: "").split(separator: "\n")
        .filter { ["RC=", "HOMEVAR=", "LSHOME=", "GIT=", "WRITEHOME=", "SBX="].contains(where: $0.hasPrefix) }
        .joined(separator: "; ")
    report("shell-environment", nil, "\(facts); \(statusText(st))")
    s.closeMaster()
} catch { report("shell-environment", false, "\(error)") }

print("SUMMARY \(label) fail=\(failCount)")
exit(0)
