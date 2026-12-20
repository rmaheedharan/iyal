// CORE-T2 session: one shell in one PTY, with its screen (UXC-TERM-01 S01..S07, A05, R02..R04, C01, C02).
import Foundation
import Observation

@MainActor
@Observable
public final class TerminalSession: Identifiable {
    public enum State: Equatable, Sendable {
        /// Started, no output yet (S02). Input is queued until the first output arrives.
        case starting
        case running
        /// The process ended (S04, S05). The output stays.
        case exited(TerminalExit)
        /// The shell could not start (S06) or the folder is gone (S07).
        case failed(TerminalStartError)
    }

    public nonisolated let id = UUID()
    public private(set) var state: State = .starting
    /// Shell name for the tab and the identity strip ("zsh").
    public private(set) var shellName: String
    /// The shell's current folder (L05), starting at the workspace root. DISPLAY ONLY (Yazhini Y-2): never use it
    /// for a file action. It comes from the kernel (the shell's real working folder) when that can be read, and
    /// only otherwise from the program (OSC 7), which can say anything; then `folderIsReportedByProgram` is true.
    public private(set) var currentFolder: String
    /// The folder shown came from the program (OSC 7), not from the system.
    public private(set) var folderIsReportedByProgram = false
    /// Window title set by the program (OSC 0/2), if any. Not shown in Core-1; kept for later.
    public private(set) var programTitle: String?
    /// True while starting for more than 1 s ("Starting shell…", S02).
    public private(set) var isSlowToStart = false
    /// TIOCSCTTY failed (App Sandbox): the shell runs but without job control.
    public private(set) var hasNoJobControl = false
    /// New output arrived while the view was scrolled up ("Jump to Bottom", K08).
    public private(set) var hasUnseenOutput = false

    /// The screen. Not observed: the view redraws through `onScreenChange`.
    @ObservationIgnored public let emulator: TerminalEmulator
    /// Called after new output or a size change (the view sets needsDisplay).
    @ObservationIgnored public var onScreenChange: (() -> Void)?
    /// Called once when the process ends (the panel announces it, X02).
    @ObservationIgnored public var onExit: ((TerminalExit) -> Void)?

    @ObservationIgnored private(set) var launch: ShellLaunch
    @ObservationIgnored private var process: PTYProcess?
    @ObservationIgnored private var queuedInput: [UInt8] = []
    @ObservationIgnored private var slowTimer: Timer?
    /// A start is running off the main actor (V-CORE-T2-N4).
    @ObservationIgnored private var isSpawning = false
    /// close() was called while the start was running: the new process is ended as soon as it exists.
    @ObservationIgnored private var closedWhileStarting = false
    @ObservationIgnored private var lastFolderCheck = Date.distantPast

    public init(launch: ShellLaunch, cols: Int = 80, rows: Int = 24) {
        self.launch = launch
        shellName = launch.shellName
        currentFolder = launch.workingDirectory
        emulator = TerminalEmulator(cols: cols, rows: rows)
        emulator.onWriteBack = { [weak self] bytes in self?.process?.write(bytes) }
        emulator.onTitleOrFolderChange = { [weak self] in self?.refreshTitleAndFolder(force: true) }
    }

    /// Starts the shell. Safe to call again after a failure (S06 "Try Again"); `shellPath` replaces the shell
    /// (S06 "Use /bin/zsh").
    public func start(shellPath: String? = nil) {
        // V-CORE-T2-N3: never start a second shell while one is starting or running (it would orphan the first).
        guard !isSpawning, !isRunning || process == nil else { return }
        if let shellPath {
            launch = ShellLaunch.loginShell(in: launch.workingDirectory, shellPath: shellPath)
            shellName = launch.shellName
        }
        state = .starting
        isSlowToStart = false
        slowTimer?.invalidate()
        slowTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .starting else { return }
                self.isSlowToStart = true
            }
        }
        // V-CORE-T2-N4: the fork and the wait for exec run off the main actor, so a slow folder never freezes the
        // window. The tab shows "starting" (S02, and "slow to start" after 1 s) meanwhile.
        isSpawning = true
        closedWhileStarting = false
        let launch = launch
        let rows = UInt16(clamping: emulator.rows), cols = UInt16(clamping: emulator.cols)
        Task { @MainActor [weak self] in
            let result: Result<PTYProcess, TerminalStartError>
            do throws(TerminalStartError) {
                result = .success(try await PTYProcess.start(launch: launch, rows: rows, cols: cols))
            } catch {
                result = .failure(error)
            }
            guard let self else {
                if case .success(let p) = result { p.close() }
                return
            }
            self.spawned(result)
        }
    }

    /// The start finished (on the main actor).
    private func spawned(_ result: Result<PTYProcess, TerminalStartError>) {
        isSpawning = false
        switch result {
        case .success(let p):
            process = p
            hasNoJobControl = p.noControllingTerminal
            p.onOutput = { [weak self] data in self?.received(data) }
            p.onExit = { [weak self] exit in self?.ended(exit) }
            if closedWhileStarting {
                // The tab was closed while the shell was starting: end it at once.
                p.close()
                return
            }
            // The size may have changed while starting.
            p.resize(rows: UInt16(clamping: emulator.rows), cols: UInt16(clamping: emulator.cols))
        case .failure(let error):
            slowTimer?.invalidate()
            state = .failed(error)
            queuedInput.removeAll()
        }
    }

    // MARK: Input

    /// Sends bytes typed or pasted by the user. While the shell is starting they wait for the first output, so
    /// zsh does not drop them (S02).
    public func send(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        switch state {
        case .starting: queuedInput.append(contentsOf: bytes)
        case .running:
            if !emulator.isAtBottom {
                emulator.scrollToBottom()
                hasUnseenOutput = false
                onScreenChange?()
            }
            process?.write(bytes)
        case .exited, .failed: break
        }
    }

    public func paste(_ text: String) { send(emulator.encodePaste(text)) }

    // MARK: Size (R02..R04)

    /// Sets both sides of a resize: the emulator grid and the PTY size (SIGWINCH). No-op when unchanged (R04).
    public func resize(cols: Int, rows: Int, cellWidth: Int, cellHeight: Int) {
        let cols = max(cols, 2)
        let rows = max(rows, 1)
        guard cols != emulator.cols || rows != emulator.rows else { return }
        emulator.resize(cols: cols, rows: rows, cellWidth: cellWidth, cellHeight: cellHeight)
        process?.resize(rows: UInt16(clamping: rows), cols: UInt16(clamping: cols))
        onScreenChange?()
    }

    // MARK: Screen commands

    /// Cmd+K (A05): clears the screen and scrollback. At an idle shell prompt it also sends Ctrl-L so the
    /// prompt is drawn again; it never stops the process.
    public func clearScreen() {
        emulator.clearScreenAndScrollback()
        if state == .running, foregroundProgram == nil, !emulator.isAlternateScreen {
            process?.write([0x0c])
        }
        onScreenChange?()
    }

    public func scrollToBottom() {
        emulator.scrollToBottom()
        hasUnseenOutput = false
        onScreenChange?()
    }

    /// Scrolls the view (trackpad, wheel, Shift+PageUp/Down). Not on the alternate screen (TERM-R01).
    public func scroll(rows: Int) {
        guard !emulator.isAlternateScreen else { return }
        emulator.scroll(rows: rows)
        if emulator.isAtBottom { hasUnseenOutput = false }
        onScreenChange?()
    }

    // MARK: Process facts

    /// The program running in the foreground other than the shell (C01, C02), or nil.
    public var foregroundProgram: String? { process?.foregroundProgramName() }

    public var isRunning: Bool { state == .running || state == .starting }

    /// Ends the session: hang-up to the process group (TERM-C03), SIGKILL later if needed.
    public func close() {
        slowTimer?.invalidate()
        if isSpawning { closedWhileStarting = true }
        process?.close()
        queuedInput.removeAll()
    }

    /// Ends every session before the app quits and waits for them (V-CORE-T2-N1): hang-up, a short wait, then
    /// SIGKILL to what is left. Returns how many needed SIGKILL.
    @discardableResult
    public static func endAllForQuit(_ sessions: [TerminalSession], wait: TimeInterval = 1.5,
                                     stopNewShells: Bool = false) -> Int {
        // A shell still starting has no process object yet. The spawn gate kills it (SIGKILL), also when its fork ends
        // after this call, when `stopNewShells` is set (the real quit; Yazhini, PR #87).
        for session in sessions {
            session.slowTimer?.invalidate()
            session.queuedInput.removeAll()
            if session.isSpawning { session.closedWhileStarting = true }
        }
        return PTYProcess.endAll(sessions.compactMap(\.process), wait: wait, stopNewShells: stopNewShells).count
    }

    // MARK: Private

    private func received(_ data: Data) {
        let wasAtBottom = emulator.isAtBottom
        emulator.feed(data)
        if state == .starting {
            state = .running
            slowTimer?.invalidate()
            isSlowToStart = false
            if !queuedInput.isEmpty {
                let bytes = queuedInput
                queuedInput.removeAll()
                process?.write(bytes)
            }
        }
        if !wasAtBottom { hasUnseenOutput = true }
        refreshTitleAndFolder(force: false)
        onScreenChange?()
    }

    private func ended(_ exit: TerminalExit) {
        slowTimer?.invalidate()
        isSlowToStart = false
        queuedInput.removeAll()
        state = .exited(exit)
        onScreenChange?()
        onExit?(exit)
    }

    private func refreshTitleAndFolder(force: Bool) {
        programTitle = emulator.title
        let now = Date()
        guard force || now.timeIntervalSince(lastFolderCheck) > 1 else { return }
        lastFolderCheck = now
        // The kernel's answer first: the program cannot fake it. OSC 7 only when the system cannot tell.
        if let folder = process?.currentDirectory() {
            if folder != currentFolder { currentFolder = folder }
            folderIsReportedByProgram = false
        } else if let folder = emulator.reportedFolder {
            if folder != currentFolder { currentFolder = folder }
            folderIsReportedByProgram = true
        }
    }
}

extension TerminalStartError {
    /// The S06/S07 message (UXC-TERM-01), in plain words.
    public var message: String {
        switch self {
        case .shellNotFound(let path):
            return "IYAL could not start your shell (\(path)). The file was not found."
        case .shellNotExecutable(let path, let code):
            return "IYAL could not start your shell (\(path)). \(code == EACCES || code == EPERM ? "Permission was denied." : "The file is not a program IYAL can run.")"
        case .folderUnavailable:
            return "The folder for this terminal is no longer available."
        case .system(let step, let code):
            return "IYAL could not start a terminal (\(step) failed, error \(code))."
        }
    }

    public var isFolderProblem: Bool {
        if case .folderUnavailable = self { return true }
        return false
    }
}

extension TerminalExit {
    /// The line the app draws after the output (S04, S05).
    public var finishedText: String {
        switch self {
        case .code(0): return "Process finished. Press Return to close, or choose New Terminal."
        case .code(let c): return "Process exited with code \(c). Press Return to close, or choose New Terminal."
        case .signal(let s): return "Process ended by signal \(s) (\(Self.signalName(s))). Press Return to close, or choose New Terminal."
        }
    }

    /// The polite announcement when a session ends (X02).
    public func announcement(shell: String) -> String {
        switch self {
        case .code(let c): return "Terminal \(shell) exited with code \(c)."
        case .signal(let s): return "Terminal \(shell) ended by signal \(Self.signalName(s))."
        }
    }

    static func signalName(_ s: Int32) -> String {
        switch s {
        case SIGHUP: return "SIGHUP"
        case SIGINT: return "SIGINT"
        case SIGQUIT: return "SIGQUIT"
        case SIGKILL: return "SIGKILL"
        case SIGTERM: return "SIGTERM"
        case SIGSEGV: return "SIGSEGV"
        case SIGABRT: return "SIGABRT"
        default: return "signal \(s)"
        }
    }
}
