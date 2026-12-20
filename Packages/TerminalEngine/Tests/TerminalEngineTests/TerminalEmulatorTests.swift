// covers: AC-TERM-003
// covers: AC-TERM-004
// CORE-T2 screen core tests: libghostty-vt 1.1.0 through IYAL's wrapper (TERM-CORE-001; UXC-TERM-01 K01..K05,
// R01, V02, section 10; V-SPK-T02-N3 emulator side). Run with `swift test` on the GitHub-hosted macOS runner.
import Foundation
import XCTest
@testable import TerminalEngine

@MainActor
final class TerminalEmulatorTests: XCTestCase {
    private func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }

    func testLibraryIsThePinnedVersion() {
        XCTAssertEqual(TerminalEmulator.libraryVersion, "1.1.0")
    }

    /// V-SPK-T02-N3 (emulator side): the cell widths measured in SPK-TERM-02, with mode 2027 on by default.
    func testTamilClusterWidths() {
        let cases: [(String, Int)] = [("இயல்", 3), ("கி", 2), ("க்ஷ", 2), ("ஸ்ரீ", 2), ("中", 2), ("❤️", 2)]
        for (text, cells) in cases {
            let e = TerminalEmulator(cols: 40, rows: 3)
            e.feed(text)
            XCTAssertEqual(e.cursorPosition.x, cells, "\(text) takes \(cells) cells")
            XCTAssertEqual(TerminalEmulator.graphemeWidths(text).reduce(0, +), cells, "width function agrees for \(text)")
        }
    }

    func testFrameHasTextColoursAndWideCells() {
        let e = TerminalEmulator(cols: 20, rows: 3)
        e.apply(.light)
        e.feed("\u{1b}[31mRED\u{1b}[0m 中x")
        let f = e.frame()
        XCTAssertEqual(f.cols, 20)
        XCTAssertEqual(f.rows, 3)
        XCTAssertEqual(f.cells[0][0].text, "R")
        XCTAssertEqual(f.cells[0][0].foreground, TerminalColorScheme.light.ansi[1])
        XCTAssertNil(f.cells[0][4].foreground)
        XCTAssertEqual(f.cells[0][4].text, "中")
        XCTAssertEqual(f.cells[0][4].width, 2)
        XCTAssertEqual(f.cells[0][5].width, 0)
        XCTAssertEqual(f.cells[0][6].text, "x")
        XCTAssertEqual(f.lines[0], "RED 中x")
        XCTAssertEqual(f.background, TerminalColorScheme.light.background)
        XCTAssertEqual(f.cursor?.x, 7)
    }

    func testBoldAndUnderlineFlags() {
        let e = TerminalEmulator(cols: 10, rows: 2)
        e.feed("\u{1b}[1;4mB\u{1b}[0mn")
        let f = e.frame()
        XCTAssertTrue(f.cells[0][0].flags.contains(.bold))
        XCTAssertTrue(f.cells[0][0].flags.contains(.underline))
        XCTAssertEqual(f.cells[0][1].flags, [])
    }

    /// K01: every key goes to the program with the expected bytes (same values as the SPK-TERM-02 probe).
    func testKeyEncoding() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x7E, modifiers: [], text: nil, unshifted: nil)), "1b5b41")  // Up
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x35, modifiers: [], text: nil, unshifted: nil)), "1b")  // Esc
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x08, modifiers: .control, text: nil, unshifted: "c")), "03")  // Ctrl-C
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x02, modifiers: .control, text: nil, unshifted: "d")), "04")  // Ctrl-D
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x7A, modifiers: [], text: nil, unshifted: nil)), "1b4f50")  // F1
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x30, modifiers: [], text: "\t", unshifted: "\t")), "09")  // Tab
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x24, modifiers: [], text: "\r", unshifted: "\r")), "0d")  // Return
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x00, modifiers: [], text: "a", unshifted: "a")), "61")
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x00, modifiers: .shift, text: "A", unshifted: "a")), "41")
        XCTAssertEqual(hex(e.encodeText("இ")), "e0ae87")  // committed Tamil text (K05)
    }

    /// K02: Option types what the system types (å), never an Esc prefix.
    func testOptionTypesTheSystemCharacter() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        let bytes = e.encodeKey(macKeyCode: 0x00, modifiers: .option, text: "å", unshifted: "a")
        XCTAssertEqual(hex(bytes), "c3a5")
    }

    func testCursorKeysFollowApplicationMode() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        e.feed("\u{1b}[?1h")  // DECCKM, as vim and less set it
        XCTAssertEqual(hex(e.encodeKey(macKeyCode: 0x7E, modifiers: [], text: nil, unshifted: nil)), "1b4f41")
    }

    /// K03: bracketed paste when the program asks for it; unsafe control bytes never pass.
    func testPasteEncoding() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        XCTAssertEqual(e.encodePaste("ls\nwc"), Array("ls\rwc".utf8))
        let escaped = e.encodePaste("a\u{1b}[31mb")
        XCTAssertFalse(escaped.contains(0x1b), "ESC in pasted text must not reach the program as a control byte")
        e.feed("\u{1b}[?2004h")
        XCTAssertTrue(e.bracketedPaste)
        let wrapped = e.encodePaste("x\ny")
        XCTAssertEqual(Array(wrapped.prefix(6)), Array("\u{1b}[200~".utf8))
        XCTAssertEqual(Array(wrapped.suffix(6)), Array("\u{1b}[201~".utf8))
    }

    func testQueryRepliesGoBackToTheProgram() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        var replies: [[UInt8]] = []
        e.onWriteBack = { replies.append($0) }
        e.feed("ab\u{1b}[6n")
        XCTAssertEqual(replies.first.map { String(decoding: $0, as: UTF8.self) }, "\u{1b}[1;3R")
    }

    /// Yazhini Y-1 (PR #81): a program sets a title, then asks for it back (CSI 21 t, also CSI 20 t for the icon
    /// label). A reply would put program-chosen text into the shell's input, so there must be none. Title reports
    /// stay off (GHOSTTY_TERMINAL_OPT_TITLE_REPORT is never set).
    func testTitleQueriesGetNoReply() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        var replies: [[UInt8]] = []
        e.onWriteBack = { replies.append($0) }
        e.feed("\u{1b}]2;rm -rf ~\u{07}")
        XCTAssertEqual(e.title, "rm -rf ~")
        e.feed("\u{1b}[21t")
        e.feed("\u{1b}[20t")
        let text = replies.map { String(decoding: $0, as: UTF8.self) }.joined()
        XCTAssertFalse(text.contains("rm -rf"), "title echoed back to the shell: \(text.debugDescription)")
        XCTAssertTrue(replies.isEmpty, "unexpected reply: \(text.debugDescription)")
    }

    /// TERM-AI03 and Yazhini's terminal rules: programs cannot read or write the clipboard through the terminal.
    func testClipboardSequencesDoNothing() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        var replies: [[UInt8]] = []
        e.onWriteBack = { replies.append($0) }
        e.feed("\u{1b}]52;c;?\u{07}")  // read request
        e.feed("\u{1b}]52;c;aGVsbG8=\u{07}")  // write request
        XCTAssertEqual(replies, [])
    }

    /// R01: full-screen programs use the alternate screen; leaving it brings the shell's screen back.
    func testAlternateScreen() {
        let e = TerminalEmulator(cols: 20, rows: 4)
        e.feed("shell line")
        e.feed("\u{1b}[?1049h\u{1b}[HTUI")
        XCTAssertTrue(e.isAlternateScreen)
        XCTAssertEqual(e.frame().lines[0], "TUI")
        e.feed("\u{1b}[?1049l")
        XCTAssertFalse(e.isAlternateScreen)
        XCTAssertEqual(e.frame().lines[0], "shell line")
    }

    func testResizeChangesTheGrid() {
        let e = TerminalEmulator(cols: 80, rows: 24)
        e.resize(cols: 100, rows: 30, cellWidth: 7, cellHeight: 15)
        let f = e.frame()
        XCTAssertEqual(f.cols, 100)
        XCTAssertEqual(f.rows, 30)
    }

    /// K08: scrollback, scrolling up, and back to the bottom.
    func testScrollback() {
        let e = TerminalEmulator(cols: 20, rows: 5)
        for i in 1...50 { e.feed("line \(i)\r\n") }
        XCTAssertTrue(e.isAtBottom)
        e.scroll(rows: -10)
        XCTAssertFalse(e.isAtBottom)
        XCTAssertTrue(e.frame().lines.contains("line 37") || e.frame().lines.contains("line 36"), "\(e.frame().lines)")
        e.scrollToBottom()
        XCTAssertTrue(e.isAtBottom)
        XCTAssertGreaterThan(e.scrollbar.total, 5)
    }

    /// K03, K04: select all copies scrollback and screen; Cmd+K clears both.
    func testSelectAllCopyAndClear() {
        let e = TerminalEmulator(cols: 20, rows: 3)
        e.feed("hello\r\nworld\r\nmore\r\nlast")
        XCTAssertFalse(e.hasSelection)
        e.selectAll()
        XCTAssertTrue(e.hasSelection)
        let text = e.selectedText() ?? ""
        XCTAssertTrue(text.contains("hello\nworld"), text)
        XCTAssertTrue(text.contains("last"), text)
        e.clearSelection()
        XCTAssertNil(e.selectedText())
        e.clearScreenAndScrollback()
        XCTAssertFalse(e.allText().contains("hello"), e.allText())
    }

    func testMouseSelectionByGesture() {
        let e = TerminalEmulator(cols: 20, rows: 3)
        e.resize(cols: 20, rows: 3, cellWidth: 8, cellHeight: 16)
        e.feed("alpha beta gamma")
        e.selectionGesture(.press, column: 0, row: 0, x: 1, y: 1, timeNanoseconds: 1_000_000_000, rectangle: false,
                           viewWidth: 160, viewHeight: 48)
        e.selectionGesture(.drag, column: 4, row: 0, x: 38, y: 1, timeNanoseconds: 0, rectangle: false,
                           viewWidth: 160, viewHeight: 48)
        e.selectionGesture(.release, column: 4, row: 0, x: 38, y: 1, timeNanoseconds: 0, rectangle: false,
                           viewWidth: 160, viewHeight: 48)
        XCTAssertEqual(e.selectedText(), "alpha")
    }

    func testMouseReportingOnlyWhenAsked() {
        let e = TerminalEmulator(cols: 20, rows: 3)
        e.resize(cols: 20, rows: 3, cellWidth: 8, cellHeight: 16)
        XCTAssertEqual(e.encodeMouse(.press, button: .left, modifiers: [], x: 4, y: 4, viewWidth: 160, viewHeight: 48,
                                     anyButtonPressed: true), [])
        e.feed("\u{1b}[?1000h\u{1b}[?1006h")
        XCTAssertTrue(e.mouseTracking)
        let bytes = e.encodeMouse(.press, button: .left, modifiers: [], x: 4, y: 4, viewWidth: 160, viewHeight: 48,
                                  anyButtonPressed: true)
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self), "\u{1b}[<0;1;1M")
    }

    /// V02: the normal 8 ANSI colours and bright black reach 4.5:1 on the background, light and dark.
    func testColourContrast() {
        for scheme in [TerminalColorScheme.light, .dark] {
            XCTAssertGreaterThanOrEqual(scheme.foreground.contrast(with: scheme.background), 7)
            for i in 0...8 {
                XCTAssertGreaterThanOrEqual(scheme.ansi[i].contrast(with: scheme.background), 4.5, "colour \(i)")
            }
        }
    }

    func testOSC7FolderIsRead() {
        let e = TerminalEmulator(cols: 20, rows: 3)
        var changes = 0
        e.onTitleOrFolderChange = { changes += 1 }
        e.feed("\u{1b}]7;file://host/Users/u/notes%20dir\u{07}")
        XCTAssertEqual(e.reportedFolder, "/Users/u/notes dir")
        XCTAssertGreaterThan(changes, 0)
    }
}
