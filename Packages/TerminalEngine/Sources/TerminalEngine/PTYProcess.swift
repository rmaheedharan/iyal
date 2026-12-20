// CORE-T2 PTY service: one process in one PTY (FR-TERM-001..003, 005, 006; AC-TERM-001, 004, 005, 006).
// Design from SPK-TERM-01 (PR #63): non-blocking master, read source with back-pressure, TIOCSWINSZ resize,
// signals to the session's process group, allow-list environment. The fork/exec part is C (CIYALPTY).
import CIYALPTY
import Dispatch
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// How a terminal process ended (UXC-TERM-01 S04, S05).
public enum TerminalExit: Equatable, Sendable {
    case code(Int32)
    case signal(Int32)

    public var isSuccess: Bool { self == .code(0) }
}

/// Why a terminal program could not start (UXC-TERM-01 S06, S07).
public enum TerminalStartError: Error, Equatable, Sendable {
    /// The shell file does not exist.
    case shellNotFound(path: String)
    /// The shell exists but is not executable or not allowed (EACCES, EPERM, ENOEXEC).
    case shellNotExecutable(path: String, errno: Int32)
    /// The working folder is missing or not allowed (S07).
    case folderUnavailable(path: String, errno: Int32)
    /// Any other system failure (openpty, fork, ...): the step name and errno.
    case system(step: String, errno: Int32)
}

/// One child process in its own PTY. Main actor only; the reads run on a private queue and are delivered to the
/// main actor in order. The process is reaped exactly once; no signal is sent after it was reaped (SPK-TERM-F1).
@MainActor
public final class PTYProcess {
    public let pid: pid_t
    public let launch: ShellLaunch
    /// TIOCSCTTY failed (for example inside the App Sandbox, SPK-TERM-01): the program runs without job control.
    public let noControllingTerminal: Bool
    public private(set) var exitStatus: TerminalExit?
    public private(set) var isClosed = false

    /// Output bytes, in order, on the main actor.
    public var onOutput: ((Data) -> Void)?
    /// Called once, after the last output that was readable when the process ended.
    public var onExit: ((TerminalExit) -> Void)?

    /// Signals this object sent to the process group, in order (tests check SPK-TERM-F1 with it).
    private(set) var signalsSent: [Int32] = []

    private let io: PTYIO
    #if canImport(Darwin)
    private var exitSource: DispatchSourceProcess?
    #endif
    private var exitPoll: Timer?
    private var hangupTimer: Timer?
    /// The foreground process group when the terminal was closed, if it was not the shell's own group.
    private var foregroundGroup: pid_t = 0
    /// Signals sent to that foreground group (tests check them).
    public private(set) var foregroundSignalsSent: [Int32] = []
    /// Processes stay here until reaped, so a closed tab never leaves a zombie behind.
    private static var retained: [ObjectIdentifier: PTYProcess] = [:]

    /// Starts the process and waits on the calling (main) thread until it runs or fails. Tests use this; the app
    /// uses `start(launch:rows:cols:)`, which waits off the main thread.
    public convenience init(launch: ShellLaunch, rows: UInt16, cols: UInt16) throws(TerminalStartError) {
        try self.init(launch: launch, spawned: Self.spawn(launch, rows: rows, cols: cols))
    }

    /// Starts the process without blocking the main actor (V-CORE-T2-N4): the fork and the wait until the child
    /// runs `execve` (or reports a failure, for example a `chdir` into a network folder that hangs) happen on a
    /// background thread. The process is set up on the main actor when the start is done.
    public static func start(launch: ShellLaunch, rows: UInt16, cols: UInt16) async throws(TerminalStartError)
        -> PTYProcess {
        let result = await withCheckedContinuation { (done: CheckedContinuation<SpawnResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(returning: SpawnResult(raw: spawn(launch, rows: rows, cols: cols)))
            }
        }
        return try PTYProcess(launch: launch, spawned: result.raw)
    }

    /// The C result, moved from the background thread to the main actor (plain integers only).
    private struct SpawnResult: @unchecked Sendable { let raw: iyal_pty_spawn_result }

    /// fork + exec through the C helper. Safe on any thread: it touches no Swift state.
    private nonisolated static func spawn(_ launch: ShellLaunch, rows: UInt16, cols: UInt16) -> iyal_pty_spawn_result {
        let strings = launch.cStrings()
        defer {
            for p in strings.argv { free(p) }
            for p in strings.envp { free(p) }
        }
        var argv = strings.argv
        var envp = strings.envp
        let result = argv.withUnsafeMutableBufferPointer { a in
            envp.withUnsafeMutableBufferPointer { e in
                iyal_pty_spawn(launch.executable, a.baseAddress, e.baseAddress, launch.workingDirectory,
                               max(rows, 1), max(cols, 1))
            }
        }
        if result.fatal_stage == 0, result.pid > 0 { SpawnGate.shared.spawned(pid: result.pid) }
        return result
    }

    /// For tests: forks a shell like `start` does, without adopting it (the caller reaps it).
    static func spawnForTesting(_ launch: ShellLaunch) -> iyal_pty_spawn_result {
        spawn(launch, rows: 24, cols: 80)
    }

    /// Yazhini (PR #87): the app can quit while a shell is still being forked on a background thread, before the main
    /// actor knows its pid. This gate closes that window. A shell that is forked but not yet adopted is on a list, so
    /// `endAll` can SIGKILL its group. After a quit has begun, a shell that finishes forking is killed at once.
    /// The shell is a session leader (setsid) and is not reaped before it is adopted, so its pid cannot be reused.
    final class SpawnGate: @unchecked Sendable {
        static let shared = SpawnGate()
        private let lock = NSLock()
        private var quitting = false
        private var unadopted: Set<pid_t> = []

        func spawned(pid: pid_t) {
            lock.lock()
            let kill = quitting
            if !kill { unadopted.insert(pid) }
            lock.unlock()
            // The master stays open: the adopting PTYProcess owns it and closes it, so its descriptor number is not
            // closed here and then reused by something else before it is adopted (Yazhini, PR #94).
            if kill { _ = Glibc_or_Darwin_kill(-pid, SIGKILL) }
        }

        func adopted(pid: pid_t) {
            lock.lock()
            unadopted.remove(pid)
            lock.unlock()
        }

        /// SIGKILL to every shell that is forked but not yet adopted. `stopNewShells` also kills later ones.
        func killUnadopted(stopNewShells: Bool) {
            lock.lock()
            if stopNewShells { quitting = true }
            let pids = unadopted
            unadopted.removeAll()
            lock.unlock()
            for pid in pids { _ = Glibc_or_Darwin_kill(-pid, SIGKILL) }
        }

        func resetForTests() {
            lock.lock()
            quitting = false
            unadopted.removeAll()
            lock.unlock()
        }
    }

    private init(launch: ShellLaunch, spawned result: iyal_pty_spawn_result) throws(TerminalStartError) {
        self.launch = launch
        if result.fatal_stage != 0 {
            throw Self.startError(stage: result.fatal_stage, errno: result.fatal_errno, launch: launch)
        }
        pid = result.pid
        SpawnGate.shared.adopted(pid: result.pid)
        noControllingTerminal = result.warning_stage == Int32(IYAL_PTY_STAGE_CTTY)
        io = PTYIO(fd: result.master)
        let id = ObjectIdentifier(self)
        Self.retained[id] = self
        io.start { [weak self] chunk in
            MainActor.assumeIsolated { self?.deliver(chunk) }
        }
        watchExit()
    }

    static func startError(stage: Int32, errno code: Int32, launch: ShellLaunch) -> TerminalStartError {
        switch stage {
        case Int32(IYAL_PTY_STAGE_EXEC):
            return code == ENOENT || code == ENOTDIR ? .shellNotFound(path: launch.executable)
                : .shellNotExecutable(path: launch.executable, errno: code)
        case Int32(IYAL_PTY_STAGE_CHDIR):
            return .folderUnavailable(path: launch.workingDirectory, errno: code)
        case Int32(IYAL_PTY_STAGE_OPENPTY): return .system(step: "openpty", errno: code)
        case Int32(IYAL_PTY_STAGE_PIPE): return .system(step: "pipe", errno: code)
        case Int32(IYAL_PTY_STAGE_FORK): return .system(step: "fork", errno: code)
        case Int32(IYAL_PTY_STAGE_SETSID): return .system(step: "setsid", errno: code)
        default: return .system(step: "dup2", errno: code)
        }
    }

    // MARK: Input, size, queries

    /// Sends bytes to the program. Never blocks the main actor: what the PTY cannot take now is queued.
    public func write(_ bytes: [UInt8]) {
        guard !isClosed, !bytes.isEmpty else { return }
        io.write(bytes)
    }

    /// Sets the PTY size; the kernel sends SIGWINCH to the foreground group (AC-TERM-004). Last call wins.
    public func resize(rows: UInt16, cols: UInt16) {
        guard !isClosed else { return }
        _ = iyal_pty_set_size(io.fd, max(rows, 1), max(cols, 1))
    }

    /// Name of the foreground program when it is not the shell itself (UXC-TERM-01 C01, C02), else nil.
    public func foregroundProgramName() -> String? {
        guard !isClosed, exitStatus == nil else { return nil }
        let group = iyal_pty_foreground_pgrp(io.fd)
        guard group > 0, group != pid else { return nil }
        var buf = [CChar](repeating: 0, count: 256)
        let n = iyal_pty_process_name(group, &buf, Int32(buf.count))
        return n > 0 ? Self.string(buf, Int(n)) : "a program"
    }

    /// The shell's current folder (identity strip, UXC-TERM-01 L05), or nil if it cannot be read.
    public func currentDirectory() -> String? {
        guard exitStatus == nil else { return nil }
        var buf = [CChar](repeating: 0, count: 4096)
        let n = iyal_pty_process_cwd(pid, &buf, Int32(buf.count))
        return n > 0 ? Self.string(buf, Int(n)) : nil
    }

    // MARK: Ending

    /// Closes the terminal: closes the master (hang-up to the session), sends SIGHUP to the shell's process group,
    /// and SIGKILL after `grace` seconds if it is still running. Every signal is sent only after a fresh check that
    /// the process was not reaped (SPK-TERM-F1: a reused pid or group is never hit).
    /// A program the shell put in its own process group (job control) gets the hang-up from the kernel when the
    /// master closes; its group is remembered here so a later SIGKILL reaches it too (Yazhini, PR #84).
    public func close(grace: TimeInterval = 3) {
        guard !isClosed else { return }
        isClosed = true
        if exitStatus == nil {
            let group = iyal_pty_foreground_pgrp(io.fd)
            if group > 0, group != pid { foregroundGroup = group }
        }
        io.close()
        signalGroupIfRunning(SIGHUP)
        guard !isFinished, grace.isFinite else { return }
        hangupTimer = Timer.scheduledTimer(withTimeInterval: grace, repeats: false) {
            [weak self, group = foregroundGroup, session = pid] _ in
            MainActor.assumeIsolated {
                if let self {
                    self.killEverythingLeft()
                } else {
                    // The shell was reaped and this object is gone; a job that ignored the hang-up may remain.
                    _ = Self.killGroup(group, ifInSession: session)
                }
            }
        }
    }

    /// Ends these processes before the app quits (V-CORE-T2-N1): the app exits before a `close(grace:)` timer could
    /// fire, so this waits here. Hang-up to each group, then wait up to `wait` seconds for them to exit, then SIGKILL
    /// to each group still running, and a short final wait so the kills are reaped. Each signal still checks the
    /// reap first (SPK-TERM-F1). Returns the processes that were sent SIGKILL.
    @discardableResult
    public static func endAll(_ processes: [PTYProcess], wait: TimeInterval = 1.5,
                              stopNewShells: Bool = false) -> [PTYProcess] {
        SpawnGate.shared.killUnadopted(stopNewShells: stopNewShells)
        for process in processes { process.close(grace: .infinity) }
        func waitForExit(_ seconds: TimeInterval) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                processes.forEach { $0.reapIfExited() }
                if processes.allSatisfy(\.isFinished) { return }
                usleep(20_000)
            }
        }
        waitForExit(wait)
        let killed = processes.filter { !$0.isFinished }
        for process in killed {
            process.hangupTimer?.invalidate()
            process.hangupTimer = nil
            process.killEverythingLeft()
        }
        if !killed.isEmpty { waitForExit(0.5) }
        return killed
    }

    /// The shell was reaped and no remembered foreground group is still in the shell's session.
    var isFinished: Bool { exitStatus != nil && !foregroundGroupIsInSession }

    /// The remembered foreground group still exists and its leader is in this terminal's session (sid == pid).
    /// A pid is not reused while a session or group with that id exists, so a match cannot be an unrelated process.
    /// If the leader already exited while other members remain, this is false and those members are not signalled.
    private var foregroundGroupIsInSession: Bool { Self.groupIsInSession(foregroundGroup, session: pid) }

    private static func groupIsInSession(_ group: pid_t, session: pid_t) -> Bool {
        group > 0 && getsid(group) == session
    }

    /// SIGKILL to `group` only if its leader is still in `session`. Returns whether it was sent.
    private static func killGroup(_ group: pid_t, ifInSession session: pid_t) -> Bool {
        guard groupIsInSession(group, session: session) else { return false }
        return kill(-group, SIGKILL) == 0
    }

    /// SIGKILL to the shell's group (if not reaped) and to the remembered foreground group (if still in the session).
    private func killEverythingLeft() {
        signalGroupIfRunning(SIGKILL)
        if Self.killGroup(foregroundGroup, ifInSession: pid) { foregroundSignalsSent.append(SIGKILL) }
    }

    /// Sends `sig` to the process group led by the shell (setsid made pgid == pid) unless it was already reaped.
    private func signalGroupIfRunning(_ sig: Int32) {
        reapIfExited()
        guard exitStatus == nil else { return }
        signalsSent.append(sig)
        _ = kill(-pid, sig)
    }

    // MARK: Private

    private func deliver(_ chunk: PTYIO.Chunk) {
        switch chunk {
        case .data(let data):
            onOutput?(data)
            io.consumed(data.count)
        case .closed:
            break
        }
    }

    private func watchExit() {
        #if canImport(Darwin)
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.reapIfExited() }
        }
        exitSource = source
        source.resume()
        #endif
        // Also poll: covers an exit before the source was armed, and platforms without process sources.
        exitPoll = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reapIfExited() }
        }
    }

    /// waitpid(WNOHANG) once; on exit records the status, drains the last output and reports the exit.
    private func reapIfExited() {
        guard exitStatus == nil else { return }
        var status: Int32 = 0
        let r = waitpid(pid, &status, WNOHANG)
        guard r == pid else { return }
        let exit: TerminalExit = Self.isSignaled(status) ? .signal(Self.termSignal(status)) : .code(Self.exitCode(status))
        exitStatus = exit
        #if canImport(Darwin)
        exitSource?.cancel()
        exitSource = nil
        #endif
        exitPoll?.invalidate()
        exitPoll = nil
        // Keep the timer while a remembered foreground job may still need its SIGKILL.
        if foregroundGroup == 0 {
            hangupTimer?.invalidate()
            hangupTimer = nil
        }
        // Output written just before the exit is still in the PTY: read it first, then report the exit, in order.
        io.drain { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Nothing more can be read or written: close the master now (no descriptor stays open).
                if !self.isClosed {
                    self.isClosed = true
                    self.io.close()
                }
                self.onExit?(exit)
                Self.retained[ObjectIdentifier(self)] = nil
            }
        }
    }

    static func string(_ buf: [CChar], _ count: Int) -> String {
        String(decoding: buf.prefix(count).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func isSignaled(_ status: Int32) -> Bool { (status & 0x7f) != 0 && (status & 0x7f) != 0x7f }
    static func termSignal(_ status: Int32) -> Int32 { status & 0x7f }
    static func exitCode(_ status: Int32) -> Int32 { (status >> 8) & 0xff }
}

/// The PTY master's reads and writes on a private serial queue. Back-pressure: reading pauses while more than
/// `highWater` bytes wait for the main actor, and goes on below `lowWater` (SPK-TERM-01 flood checks).
final class PTYIO: @unchecked Sendable {
    enum Chunk: Sendable {
        case data(Data)
        case closed
    }

    let fd: Int32
    private let queue = DispatchQueue(label: "iyal.terminal.pty", qos: .userInteractive)
    private var readSource: DispatchSourceRead?
    private var writeSource: DispatchSourceWrite?
    private var pendingWrite: [UInt8] = []
    /// Bytes of `pendingWrite` already written (V-CORE-T2-N6: no copy of the rest after each partial write).
    private var writeOffset = 0
    private var deliver: (@Sendable (Chunk) -> Void)?
    private var closed = false
    private var paused = false
    private var inFlight = 0
    private let lock = NSLock()
    private let highWater = 4 << 20
    private let lowWater = 1 << 20

    init(fd: Int32) { self.fd = fd }

    /// `deliver` and `readSource` are read on the queue, so they are also set on the queue (TSan found the race when
    /// they were set on the calling thread). `sync` is safe here: the queue never waits for the main thread.
    func start(_ deliver: @escaping @Sendable (Chunk) -> Void) {
        queue.sync { [self] in
            self.deliver = deliver
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [weak self] in self?.readAvailable() }
            // The master is closed only by close() (never on EOF), so the main actor never sees a reused fd number.
            source.setCancelHandler { [weak self] in self?.closeFDIfClosed() }
            readSource = source
            source.resume()
        }
    }

    /// Main actor: the delivered bytes were used; resume reading when the backlog is small again.
    func consumed(_ count: Int) {
        queue.async { [self] in
            lock.lock()
            inFlight -= count
            let resume = paused && inFlight < lowWater
            if resume { paused = false }
            lock.unlock()
            if resume { readSource?.resume() }
        }
    }

    func write(_ bytes: [UInt8]) {
        queue.async { [self] in
            guard !closed else { return }
            pendingWrite.append(contentsOf: bytes)
            flushWrites()
        }
    }

    /// Reads whatever is left (after the process ended), then calls `then` on the main queue after that output.
    func drain(then: @escaping @Sendable () -> Void) {
        queue.async { [self] in
            if !closed { readAvailable(drainAll: true) }
            DispatchQueue.main.async(execute: then)
        }
    }

    func close() {
        queue.async { [self] in
            guard !closed else { return }
            closed = true
            writeSource?.cancel()
            writeSource = nil
            pendingWrite.removeAll()
            writeOffset = 0
            if let source = readSource {
                if paused { paused = false; source.resume() }  // a suspended source cannot be cancelled cleanly
                source.cancel()  // the cancel handler closes the master: hang-up for the session
                readSource = nil
            } else {
                closeFDIfClosed()
            }
        }
    }

    // Queue only.
    private var fdOpen = true
    private func closeFDIfClosed() {
        guard closed, fdOpen else { return }
        fdOpen = false
        _ = Glibc_or_Darwin_close(fd)
    }

    // Queue only.
    private func readAvailable(drainAll: Bool = false) {
        guard !closed else { return }
        var buf = [UInt8](repeating: 0, count: 65536)
        var rounds = 0
        while true {
            let n = buf.withUnsafeMutableBytes { Darwin_or_Glibc_read(fd, $0.baseAddress, $0.count) }
            if n > 0 {
                let data = Data(buf[0..<n])
                lock.lock()
                inFlight += n
                let pause = !drainAll && !paused && inFlight > highWater
                if pause { paused = true }
                lock.unlock()
                let deliver = self.deliver
                DispatchQueue.main.async { deliver?(.data(data)) }
                if pause { readSource?.suspend(); return }
                rounds += 1
                if !drainAll && rounds >= 4 { return }  // let the main actor draw between large bursts
                continue
            }
            if n < 0 && errno == EINTR { continue }
            if n < 0 && errno == EAGAIN { return }
            // EOF or EIO: every slave descriptor is closed (the program and its children ended).
            if !drainAll, let source = readSource {
                source.cancel()
                readSource = nil
                let deliver = self.deliver
                DispatchQueue.main.async { deliver?(.closed) }
            }
            return
        }
    }

    // Queue only.
    private func flushWrites() {
        while writeOffset < pendingWrite.count {
            let start = writeOffset
            let n = pendingWrite.withUnsafeBytes { Darwin_or_Glibc_write(fd, $0.baseAddress! + start, $0.count - start) }
            if n > 0 {
                writeOffset += n
                // Drop written bytes now and then, not after every write, so a large paste stays linear.
                if writeOffset == pendingWrite.count {
                    pendingWrite.removeAll(keepingCapacity: true)
                    writeOffset = 0
                } else if writeOffset >= 1 << 20 {
                    pendingWrite.removeFirst(writeOffset)
                    writeOffset = 0
                }
                continue
            }
            if n < 0 && errno == EINTR { continue }
            if n < 0 && errno == EAGAIN {
                if writeSource == nil {
                    let source = DispatchSource.makeWriteSource(fileDescriptor: fd, queue: queue)
                    source.setEventHandler { [weak self] in self?.flushWrites() }
                    writeSource = source
                    source.resume()
                }
                return
            }
            pendingWrite.removeAll()  // EIO: the program is gone; drop input
            writeOffset = 0
            break
        }
        writeSource?.cancel()
        writeSource = nil
    }
}

#if canImport(Darwin)
private func Darwin_or_Glibc_read(_ fd: Int32, _ p: UnsafeMutableRawPointer?, _ n: Int) -> Int { Darwin.read(fd, p, n) }
private func Darwin_or_Glibc_write(_ fd: Int32, _ p: UnsafeRawPointer?, _ n: Int) -> Int { Darwin.write(fd, p, n) }
private func Glibc_or_Darwin_close(_ fd: Int32) -> Int32 { Darwin.close(fd) }
private func Glibc_or_Darwin_kill(_ pid: pid_t, _ sig: Int32) -> Int32 { Darwin.kill(pid, sig) }
#else
private func Darwin_or_Glibc_read(_ fd: Int32, _ p: UnsafeMutableRawPointer?, _ n: Int) -> Int { Glibc.read(fd, p, n) }
private func Darwin_or_Glibc_write(_ fd: Int32, _ p: UnsafeRawPointer?, _ n: Int) -> Int { Glibc.write(fd, p, n) }
private func Glibc_or_Darwin_close(_ fd: Int32) -> Int32 { Glibc.close(fd) }
private func Glibc_or_Darwin_kill(_ pid: pid_t, _ sig: Int32) -> Int32 { Glibc.kill(pid, sig) }
#endif
