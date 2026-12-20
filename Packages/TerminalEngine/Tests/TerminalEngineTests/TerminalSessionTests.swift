// covers: AC-TERM-001
// covers: AC-TERM-004
// covers: AC-TERM-005
// CORE-T2 session tests (UXC-TERM-01 S02..S06, A05; AC-TERM-001, 005). Real processes, real PTYs, real screen.
import Foundation
import XCTest
@testable import TerminalEngine

@MainActor
final class TerminalSessionTests: XCTestCase {
    private nonisolated let folder = NSTemporaryDirectory() + "iyal-session-" + UUID().uuidString

    override func setUp() {
        super.setUp()
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: folder)
        super.tearDown()
    }

    private func sh(_ script: String) -> ShellLaunch {
        ShellLaunch(executable: "/bin/sh", arguments: ["sh", "-c", script],
                    environment: TerminalEnvironment.build(account: .current, shell: "/bin/sh", appEnvironment: [:]),
                    workingDirectory: folder)
    }

    /// S02: input typed while the shell starts waits for the first output, then goes to the program.
    func testInputTypedWhileStartingIsKept() {
        let s = TerminalSession(launch: sh("sleep 0.3; echo READY; read x; echo GOT:$x"), cols: 40, rows: 5)
        s.start()
        XCTAssertEqual(s.state, .starting)
        s.send(Array("hello\r".utf8))
        XCTAssertTrue(spin { s.emulator.allText().contains("GOT:hello") }, s.emulator.allText())
        XCTAssertTrue(spin { s.state == .exited(.code(0)) })
    }

    /// S04, S05: the exit is kept with the output, never auto-closed.
    func testExitIsKeptWithTheOutput() {
        let s = TerminalSession(launch: sh("echo last words; exit 4"), cols: 40, rows: 5)
        var announced: TerminalExit?
        s.onExit = { announced = $0 }
        s.start()
        XCTAssertTrue(spin { s.state == .exited(.code(4)) })
        XCTAssertEqual(announced, .code(4))
        XCTAssertTrue(s.emulator.allText().contains("last words"))
        XCTAssertEqual(TerminalExit.code(4).finishedText,
                       "Process exited with code 4. Press Return to close, or choose New Terminal.")
        XCTAssertEqual(TerminalExit.code(1).announcement(shell: "zsh"), "Terminal zsh exited with code 1.")
    }

    /// S06: a missing shell shows a message, not a blank screen; "Use /bin/zsh" starts the fallback.
    func testMissingShellFailsWithAMessage() {
        var bad = sh("true")
        bad.executable = folder + "/missing-shell"
        let s = TerminalSession(launch: bad, cols: 40, rows: 5)
        s.start()
        XCTAssertEqual(s.state, .starting, "the start runs off the main actor (V-CORE-T2-N4)")
        XCTAssertTrue(spin { if case .failed = s.state { true } else { false } })
        guard case .failed(let error) = s.state else { return XCTFail("\(s.state)") }
        XCTAssertEqual(error.message, "IYAL could not start your shell (\(folder)/missing-shell). The file was not found.")
        s.start(shellPath: "/bin/sh")
        XCTAssertNotEqual(s.state, .failed(error))
        XCTAssertEqual(s.shellName, "sh")
        s.close()
    }

    /// S07: the folder is gone.
    func testMissingFolderFails() {
        var gone = sh("true")
        gone.workingDirectory = folder + "/gone"
        let s = TerminalSession(launch: gone)
        s.start()
        XCTAssertTrue(spin { if case .failed = s.state { true } else { false } })
        guard case .failed(let error) = s.state else { return XCTFail("\(s.state)") }
        XCTAssertTrue(error.isFolderProblem)
        XCTAssertEqual(error.message, "The folder for this terminal is no longer available.")
    }

    /// V-CORE-T2-N3: a second start while the shell is starting or running does nothing (no orphaned shell).
    func testSecondStartDoesNotStartASecondShell() {
        let s = TerminalSession(launch: sh("echo $$; sleep 100"), cols: 40, rows: 5)
        s.start()
        s.start()
        XCTAssertTrue(spin { s.state == .running })
        s.start()
        _ = spin(timeout: 0.5) { false }
        let pids = s.emulator.allText().split(whereSeparator: \.isNewline).filter { Int($0) != nil }
        XCTAssertEqual(pids.count, 1, s.emulator.allText())
        XCTAssertEqual(TerminalSession.endAllForQuit([s], wait: 1), 0)
    }

    /// V-CORE-T2-N4: a start does not block the main actor; closing the tab while it starts ends the new shell.
    func testCloseWhileStartingEndsTheNewShell() {
        let s = TerminalSession(launch: sh("sleep 100"), cols: 40, rows: 5)
        s.start()
        XCTAssertEqual(s.state, .starting)
        s.close()
        XCTAssertTrue(spin { if case .exited = s.state { true } else { false } }, "the new shell was not ended: \(s.state)")
    }

    /// Yazhini Y-2: a program can claim any folder (OSC 7). The shown folder comes from the system when it can be
    /// read, so the claim is not shown; it is display only in any case.
    func testFolderClaimedByTheProgramIsNotTrusted() {
        let s = TerminalSession(launch: sh("printf '\\033]7;file://host/etc\\007'; echo done; sleep 5"), cols: 40, rows: 5)
        s.start()
        XCTAssertTrue(spin { s.emulator.allText().contains("done") })
        XCTAssertEqual(s.emulator.reportedFolder, "/etc")
        XCTAssertNotEqual(s.currentFolder, "/etc")
        XCTAssertFalse(s.folderIsReportedByProgram)
        s.close()
    }

    /// R02, R04: a resize reaches the program; the same size again does nothing.
    func testResizeBothSides() {
        let s = TerminalSession(launch: sh("echo go; sleep 0.6; stty size"), cols: 80, rows: 24)
        var redraws = 0
        s.onScreenChange = { redraws += 1 }
        s.start()
        XCTAssertTrue(spin { s.state == .running })
        s.resize(cols: 90, rows: 20, cellWidth: 7, cellHeight: 15)
        let after = redraws
        s.resize(cols: 90, rows: 20, cellWidth: 7, cellHeight: 15)
        XCTAssertEqual(redraws, after, "same size: no work (R04)")
        XCTAssertTrue(spin { s.emulator.allText().contains("20 90") }, s.emulator.allText())
    }
}
