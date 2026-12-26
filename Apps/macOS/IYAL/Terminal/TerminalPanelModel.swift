// CORE-T2 terminal panel state for one window (UXC-TERM-01 sections 1 to 4; AC-TERM-001, 005, 006, 017).
// Sessions keep running while the panel is hidden (A06) and come back unchanged (A07).
import AppKit
import Observation
import TerminalEngine

@MainActor
@Observable
final class TerminalPanelModel {
    /// Panel shown under the editor (L01).
    private(set) var isVisible = false
    private(set) var sessions: [TerminalSession] = []
    var selectedID: TerminalSession.ID?
    /// Set by the terminal view when it gains or loses keyboard focus (menu titles, A01).
    var terminalHasFocus = false
    /// Bumped to ask the selected terminal view to take keyboard focus (K07).
    private(set) var focusRequest = 0
    /// The workspace root; new sessions start here (A01, A02). nil while no folder is open.
    var workspaceRoot: URL?
    /// The file open in the window now (nil when none). "Open Terminal Here" starts in its folder (AC-TERM-002).
    var activeDocument: URL?
    /// The folder is missing (S07): New Terminal is disabled until it is back.
    var workspaceMissing = false
    /// A session waiting for the "Close this terminal?" answer (C02).
    var pendingClose: PendingClose?
    /// The divider is being dragged (R02 size label).
    var isDraggingDivider = false
    /// The last polite announcement (X02); the view posts it.
    private(set) var announcement: Announcement?

    struct PendingClose: Identifiable, Equatable {
        let id = UUID()
        let sessionID: TerminalSession.ID
        let program: String
    }

    struct Announcement: Equatable {
        let id = UUID()
        let text: String
    }

    /// Builds the start of a new session. Tests replace it with a short script.
    @ObservationIgnored var makeLaunch: (String) -> ShellLaunch = { folder in ShellLaunch.loginShell(in: folder) }
    /// Where focus was before the terminal took it, so hiding gives it back (K07).
    @ObservationIgnored weak var previousResponder: NSResponder?
    /// Every open panel, for the quit check (C03).
    @ObservationIgnored private static var allPanels: [WeakPanel] = []

    private struct WeakPanel { weak var value: TerminalPanelModel? }

    init() {
        Self.allPanels.removeAll { $0.value == nil }
        Self.allPanels.append(WeakPanel(value: self))
    }

    static var openPanels: [TerminalPanelModel] { allPanels.compactMap(\.value) }

    var selected: TerminalSession? { sessions.first { $0.id == selectedID } ?? sessions.last }

    var canCreateSession: Bool { workspaceRoot != nil && !workspaceMissing }

    /// The folder that holds the active document, only when it is the workspace folder or inside it (FR-TERM-009).
    /// Links are resolved first, so a link that leads outside the workspace gives nil.
    var documentFolder: URL? { Self.folder(containing: activeDocument, inside: workspaceRoot) }

    /// Open Terminal Here (AC-TERM-002) is possible.
    var canOpenHere: Bool { canCreateSession && documentFolder != nil }

    static func folder(containing file: URL?, inside root: URL?) -> URL? {
        guard let file, let root else { return nil }
        let folder = file.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { return nil }
        let inside = folder.path == base.path || folder.path.hasPrefix(base.path.hasSuffix("/") ? base.path : base.path + "/")
        return inside ? folder : nil
    }

    // MARK: Menu titles (A01, A06)

    /// The View menu item always says what Ctrl+` will do now.
    var toggleTitle: String {
        if !isVisible { return "Show Terminal" }
        return terminalHasFocus ? "Hide Terminal" : "Focus Terminal"
    }

    /// Sessions whose process has not ended.
    var runningCount: Int { sessions.filter(\.isRunning).count }

    /// "n terminals running" while the panel is hidden (A06), else nil.
    var hiddenRunningText: String? {
        guard !isVisible, runningCount > 0 else { return nil }
        return runningCount == 1 ? "1 terminal running" : "\(runningCount) terminals running"
    }

    // MARK: Open, close, switch (A01..A07)

    /// Ctrl+` (A01): show, or move focus in, or hide when the terminal already has focus.
    func toggleFromShortcut() {
        if !isVisible {
            show()
        } else if terminalHasFocus {
            hide()
        } else {
            focusRequest += 1
        }
    }

    /// Shows the panel; the first open with no session starts one in the workspace root (AC-TERM-001).
    func show() {
        isVisible = true
        if sessions.isEmpty, canCreateSession { newSession() }
        focusRequest += 1
    }

    /// Hides only: sessions keep running (A06). Focus goes back where it was (K07).
    func hide() {
        let back = previousResponder
        isVisible = false
        terminalHasFocus = false
        if let back, let window = (back as? NSView)?.window ?? NSApp.keyWindow {
            window.makeFirstResponder(back)
        }
    }

    /// New Terminal (A02): a new session in the workspace root, selected and focused.
    @discardableResult
    func newSession() -> TerminalSession? {
        guard let root = workspaceRoot, canCreateSession else { return nil }
        return newSession(in: root)
    }

    /// Open Terminal Here (AC-TERM-002): a new session in the folder of the active document.
    @discardableResult
    func newSessionHere() -> TerminalSession? {
        guard canCreateSession, let folder = documentFolder else { return nil }
        return newSession(in: folder)
    }

    private func newSession(in folder: URL) -> TerminalSession {
        let session = TerminalSession(launch: makeLaunch(folder.path))
        session.onExit = { [weak self, weak session] exit in
            guard let self, let session else { return }
            self.announcement = Announcement(text: exit.announcement(shell: session.shellName))
        }
        sessions.append(session)
        selectedID = session.id
        isVisible = true
        session.start()
        focusRequest += 1
        return session
    }

    func select(_ id: TerminalSession.ID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        selectedID = id
        focusRequest += 1
    }

    /// Ctrl+Tab / Shift+Ctrl+Tab (A04).
    func selectNext(_ forward: Bool = true) {
        guard sessions.count > 1, let current = selected,
              let index = sessions.firstIndex(where: { $0.id == current.id }) else { return }
        let next = (index + (forward ? 1 : sessions.count - 1)) % sessions.count
        select(sessions[next].id)
    }

    /// Close Terminal (A03, C01, C02): closes at once at an idle prompt or after the process ended; asks first
    /// when a program other than the shell is running.
    func requestClose(_ id: TerminalSession.ID? = nil) {
        guard let session = session(id ?? selected?.id) else { return }
        if let program = session.foregroundProgram {
            pendingClose = PendingClose(sessionID: session.id, program: program)
        } else {
            close(session.id)
        }
    }

    /// The answer to the C02 sheet.
    func resolvePendingClose(confirm: Bool) {
        guard let pending = pendingClose else { return }
        pendingClose = nil
        if confirm { close(pending.sessionID) }
    }

    /// Ends the session (hang-up to its process group) and removes its tab. The neighbour tab is selected.
    func close(_ id: TerminalSession.ID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let session = sessions.remove(at: index)
        session.close()
        if selectedID == id {
            selectedID = sessions.isEmpty ? nil : sessions[min(index, sessions.count - 1)].id
        }
        if sessions.isEmpty {
            terminalHasFocus = false
        } else {
            focusRequest += 1
        }
    }

    /// Programs (other than the shells) still running in this window's terminals (C03).
    var busyPrograms: [String] { sessions.compactMap(\.foregroundProgram) }

    /// Ends every session (window closed or app quitting).
    func closeAll() {
        for session in sessions { session.close() }
        sessions.removeAll()
        selectedID = nil
    }

    /// Ends every session of these panels before the app quits, waiting for them (V-CORE-T2-N1).
    /// Returns how many needed SIGKILL.
    @discardableResult
    static func endAllForQuit(_ panels: [TerminalPanelModel], wait: TimeInterval = 1.5,
                              stopNewShells: Bool = false) -> Int {
        let killed = TerminalSession.endAllForQuit(panels.flatMap(\.sessions), wait: wait, stopNewShells: stopNewShells)
        for panel in panels {
            panel.sessions.removeAll()
            panel.selectedID = nil
        }
        return killed
    }

    func session(_ id: TerminalSession.ID?) -> TerminalSession? {
        guard let id else { return nil }
        return sessions.first { $0.id == id }
    }

    // MARK: Quit and window close (C03, TERM-UX-002)

    /// The C03 question for these panels, or nil when no program other than an idle shell is running.
    static func runningProgramsQuestion(for panels: [TerminalPanelModel]) -> (title: String, message: String)? {
        let count = panels.reduce(0) { $0 + $1.busyPrograms.count }
        guard count > 0 else { return nil }
        let title = count == 1 ? "A terminal is still running a program." : "\(count) terminals are still running programs."
        return (title, "Closing will stop \(count == 1 ? "it" : "them").")
    }
}
