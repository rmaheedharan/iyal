// covers: AC-TERM-001
// covers: AC-TERM-005
// covers: AC-TERM-006
// covers: AC-TERM-017
// CORE-T2 terminal panel model (UXC-TERM-01 A01..A07, C01..C03, S07): menu titles follow Ctrl+` state, sessions
// start in the workspace root, keep running while hidden, switch in order, and close or ask first.
import XCTest
import TerminalEngine
@testable import IYAL

@MainActor
final class TerminalPanelModelTests: XCTestCase {
    private var dirs: [URL] = []
    private var panels: [TerminalPanelModel] = []

    override func tearDown() async throws {
        for panel in panels { panel.closeAll() }
        panels = []
        for dir in dirs { try? FileManager.default.removeItem(at: dir) }
        dirs = []
    }

    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-term-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dirs.append(dir)
        return dir.resolvingSymlinksInPath()
    }

    /// A panel whose sessions run a short /bin/sh script instead of the login shell.
    private func makePanel(script: String = "printf 'ready\\n'; exec cat") throws -> TerminalPanelModel {
        let panel = TerminalPanelModel()
        panel.makeLaunch = { folder in
            ShellLaunch(executable: "/bin/sh", arguments: ["sh", "-c", script],
                        environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm-256color"], workingDirectory: folder)
        }
        panel.workspaceRoot = try makeDir()
        panels.append(panel)
        return panel
    }

    private func spin(timeout: TimeInterval = 5, until done: () -> Bool) {
        let end = Date().addingTimeInterval(timeout)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }

    func testToggleTitleFollowsShortcutState() throws {
        let panel = try makePanel()
        XCTAssertEqual(panel.toggleTitle, "Show Terminal")
        panel.toggleFromShortcut()
        XCTAssertTrue(panel.isVisible)
        XCTAssertEqual(panel.toggleTitle, "Focus Terminal")
        panel.terminalHasFocus = true
        XCTAssertEqual(panel.toggleTitle, "Hide Terminal")
        panel.toggleFromShortcut()
        XCTAssertFalse(panel.isVisible)
        XCTAssertEqual(panel.toggleTitle, "Show Terminal")
    }

    func testFirstShowStartsOneSessionInTheWorkspaceRoot() throws {
        let panel = try makePanel(script: "pwd; exec cat")
        panel.show()
        XCTAssertEqual(panel.sessions.count, 1)
        let session = try XCTUnwrap(panel.selected)
        spin { session.emulator.allText().contains("iyal-term-") }
        XCTAssertTrue(session.emulator.allText().contains(panel.workspaceRoot!.lastPathComponent))
        panel.hide()
        panel.show()
        XCTAssertEqual(panel.sessions.count, 1, "showing again must not start a second session")
    }

    func testHiddenSessionsKeepRunning() throws {
        let panel = try makePanel()
        panel.show()
        panel.newSession()
        panel.hide()
        XCTAssertEqual(panel.runningCount, 2)
        XCTAssertEqual(panel.hiddenRunningText, "2 terminals running")
        panel.show()
        XCTAssertNil(panel.hiddenRunningText)
        XCTAssertEqual(panel.sessions.count, 2)
    }

    func testNextAndPreviousWrapAround() throws {
        let panel = try makePanel()
        let first = try XCTUnwrap(panel.newSession())
        let second = try XCTUnwrap(panel.newSession())
        let third = try XCTUnwrap(panel.newSession())
        XCTAssertEqual(panel.selectedID, third.id)
        panel.selectNext(true)
        XCTAssertEqual(panel.selectedID, first.id)
        panel.selectNext(false)
        XCTAssertEqual(panel.selectedID, third.id)
        panel.selectNext(false)
        XCTAssertEqual(panel.selectedID, second.id)
    }

    func testCloseAtIdlePromptClosesAndSelectsTheNeighbour() throws {
        let panel = try makePanel(script: "exit 0")
        let first = try XCTUnwrap(panel.newSession())
        let second = try XCTUnwrap(panel.newSession())
        spin { !first.isRunning && !second.isRunning }
        panel.requestClose(second.id)
        XCTAssertNil(panel.pendingClose)
        XCTAssertEqual(panel.sessions.map(\.id), [first.id])
        XCTAssertEqual(panel.selectedID, first.id)
    }

    func testCloseQuestionCancelKeepsAndConfirmCloses() throws {
        // Seeing the foreground program needs a controlling terminal, which the sandboxed test host does not give
        // (TIOCSCTTY EPERM); PTYProcessTests.testForegroundProgramIsSeen covers it. Here: the C02 answer path.
        let panel = try makePanel()
        let session = try XCTUnwrap(panel.newSession())
        panel.pendingClose = .init(sessionID: session.id, program: "sleep")
        panel.resolvePendingClose(confirm: false)
        XCTAssertNil(panel.pendingClose)
        XCTAssertEqual(panel.sessions.count, 1)
        panel.pendingClose = .init(sessionID: session.id, program: "sleep")
        panel.resolvePendingClose(confirm: true)
        XCTAssertTrue(panel.sessions.isEmpty)
        XCTAssertNil(panel.selectedID)
    }

    func testMissingFolderDisablesNewTerminal() throws {
        let panel = try makePanel()
        panel.workspaceMissing = true
        XCTAssertFalse(panel.canCreateSession)
        XCTAssertNil(panel.newSession())
        panel.workspaceRoot = nil
        panel.workspaceMissing = false
        XCTAssertFalse(panel.canCreateSession)
    }

    func testIdentityStripNamesTerminalShellAndFolder() throws {
        // AC-TERM-017 label part: the panel says "Terminal", the shell name and the working folder.
        let panel = try makePanel()
        XCTAssertEqual(TerminalPanelView.identityText(for: nil, root: nil), "Terminal")
        let session = try XCTUnwrap(panel.newSession())
        let text = TerminalPanelView.identityText(for: session, root: panel.workspaceRoot)
        XCTAssertTrue(text.hasPrefix("Terminal \u{00B7} sh \u{00B7} "), text)
        XCTAssertTrue(text.hasSuffix(panel.workspaceRoot!.lastPathComponent), text)
        let home = try XCTUnwrap(UserAccount.current.homeDirectory)
        XCTAssertEqual(TerminalPanelView.abbreviate(home + "/notes"), "~/notes")
    }

    func testQuitQuestionCountsPrograms() {
        XCTAssertNil(TerminalPanelModel.runningProgramsQuestion(for: []))
    }
}
