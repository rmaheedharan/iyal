// covers: AC-DOC-005
// covers: AC-DOC-009
// M1-21: the TextKit 2 source editor (EDITOR-TK2-001, ADR TD-003 conditions 1, 6 and 7), Tamil input through the
// same calls an input method makes, undo and redo, and the structure tracker that asks again after a busy or
// stale parse (board rows M1-18-F1, M1-21-N). A real Tamil keyboard and VoiceOver are manual Mac checks (PR text).
import AppKit
import MarkdownParser
import SwiftUI
import Synchronization
import XCTest
@testable import IYAL

@MainActor
final class EditorTextViewTests: XCTestCase {
    private final class Box { var commit: (@MainActor () -> Void)?; var text: String; init(_ text: String) { self.text = text } }

    /// A real window with the editor in it, as the app shows it.
    @MainActor private struct Harness {
        let window: NSWindow
        let hosting: NSHostingView<EditorTextView>
        let box: Box
        let tracker: StructureTracker
        let makeRoot: () -> EditorTextView

        var textView: SourceTextView { Self.find(in: hosting)! }
        static func find(in view: NSView) -> SourceTextView? {
            if let hit = view as? SourceTextView { return hit }
            for child in view.subviews { if let hit = find(in: child) { return hit } }
            return nil
        }
        var coordinator: EditorTextView.Coordinator { textView.delegate as! EditorTextView.Coordinator }
    }

    private func makeHarness(text: String = "") async -> Harness {
        let box = Box(text)
        let tracker = StructureTracker(
            analyzer: StructureAnalyzer(analyze: { _ in .tilingOnly(.parserRefused, requestID: 1) }, isNewest: { _ in true }),
            debounce: .milliseconds(1), retryDelay: .milliseconds(1))
        let makeRoot = {
            EditorTextView(text: Binding(get: { box.text }, set: { box.text = $0 }), structure: tracker,
                           registerCommit: { box.commit = $0 })
        }
        let hosting = NSHostingView(rootView: makeRoot())
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        let harness = Harness(window: window, hosting: hosting, box: box, tracker: tracker, makeRoot: makeRoot)
        // SwiftUI builds the hosted AppKit view on its own schedule: lay out and wait for it.
        for _ in 0..<50 where Harness.find(in: hosting) == nil {
            hosting.layoutSubtreeIfNeeded()
            await settle()
        }
        XCTAssertNotNil(Harness.find(in: hosting), "the editor view was not created")
        window.makeFirstResponder(harness.textView)
        return harness
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(80)) }

    private static let noRange = NSRange(location: NSNotFound, length: 0)

    // MARK: TextKit 2 and defaults

    func testEditorIsTextKit2AndNeverSwitchesToTextKit1() async {
        let h = await makeHarness(text: "# Title\n")
        let tv = h.textView
        XCTAssertNotNil(tv.textLayoutManager, "the editor must be on TextKit 2")
        XCTAssertNotNil(tv.textContentStorage)
        tv.insertText("more ", replacementRange: Self.noRange)
        tv.setSelectedRange(NSRange(location: 0, length: 3))
        tv.scrollRangeToVisible(NSRange(location: 0, length: 1))
        XCTAssertFalse(h.coordinator.textKit1SwitchSeen, "EDITOR-TK2-001: no fallback to TextKit 1")
        XCTAssertNotNil(tv.textLayoutManager)
        XCTAssertEqual(tv.accessibilityLabel(), "Document text")
        XCTAssertFalse(tv.isRichText)
    }

    /// TEXTSUBST-001 is ON in the product; until the guard M1-33 merges the editor ships with every automatic
    /// change OFF. When M1-33 lands, this test changes with it.
    func testAutomaticTextChangesAreOffUntilTheGuardMerges() async {
        let tv = (await makeHarness()).textView
        XCTAssertFalse(tv.isAutomaticQuoteSubstitutionEnabled)
        XCTAssertFalse(tv.isAutomaticDashSubstitutionEnabled)
        XCTAssertFalse(tv.isAutomaticTextReplacementEnabled)
        XCTAssertFalse(tv.isAutomaticSpellingCorrectionEnabled)
        XCTAssertFalse(tv.isAutomaticLinkDetectionEnabled)
        XCTAssertFalse(tv.smartInsertDeleteEnabled)
    }

    // MARK: typing, loading, keyboard

    func testTypingReachesTheModelAndModelTextLoadsIntoTheView() async {
        let h = await makeHarness(text: "start")
        XCTAssertEqual(h.textView.string, "start")
        h.textView.setSelectedRange(NSRange(location: 5, length: 0))
        h.textView.insertText(" typed", replacementRange: Self.noRange)
        XCTAssertEqual(h.box.text, "start typed")

        // A file opened or reloaded: new text comes from the model, with a fresh undo history.
        h.box.text = "from disk\n"
        h.hosting.rootView = h.makeRoot()
        await settle()
        XCTAssertEqual(h.textView.string, "from disk\n")
        XCTAssertEqual(h.textView.undoManager?.canUndo, false, "a reload is an undo barrier")
        XCTAssertEqual(h.box.text, "from disk\n")
    }

    func testKeyboardSelectionAndDeleteWork() async {
        let h = await makeHarness(text: "one two")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 7, length: 0))
        tv.moveWordLeft(nil)
        XCTAssertEqual(tv.selectedRange().location, 4)
        tv.moveToEndOfLineAndModifySelection(nil)
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 4, length: 3))
        tv.deleteBackward(nil)
        XCTAssertEqual(h.box.text, "one ")
    }

    // MARK: undo and redo (AC-DOC-005)

    func testUndoAndRedoRestoreTheExactText() async {
        let h = await makeHarness(text: "base")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        tv.insertText("abc", replacementRange: Self.noRange)
        XCTAssertEqual(h.box.text, "baseabc")
        tv.undoManager?.undo()
        XCTAssertEqual(h.box.text, "base")
        XCTAssertEqual(tv.string, "base")
        tv.undoManager?.redo()
        XCTAssertEqual(h.box.text, "baseabc")
    }

    // MARK: line endings (ADR condition 1)

    func testLineBreakStyleDetectsAndNormalizes() {
        XCTAssertEqual(LineBreakStyle.detect(in: ""), .lf)
        XCTAssertEqual(LineBreakStyle.detect(in: "a\nb\n"), .lf)
        XCTAssertEqual(LineBreakStyle.detect(in: "a\r\nb\r\n"), .crlf)
        XCTAssertEqual(LineBreakStyle.detect(in: "a\rb\r"), .cr)
        XCTAssertEqual(LineBreakStyle.detect(in: "a\r\nb\n"), .mixed)
        XCTAssertEqual(LineBreakStyle.detect(in: "a\rb\r\n"), .mixed)
        XCTAssertEqual(LineBreakStyle.crlf.normalize("x\ny\rz\r\nw"), "x\r\ny\r\nz\r\nw")
        XCTAssertEqual(LineBreakStyle.lf.normalize("x\r\ny\rz"), "x\ny\nz")
        XCTAssertEqual(LineBreakStyle.cr.normalize("x\r\ny\nz"), "x\ry\rz")
        XCTAssertEqual(LineBreakStyle.mixed.normalize("x\r\ny\nz"), "x\r\ny\nz", "a mixed document keeps what it is given")
        XCTAssertEqual(LineBreakStyle.crlf.normalize("தமிழ்\nok"), "தமிழ்\r\nok")
    }

    func testReturnAndPasteInACRLFFileInsertCRLF() async {
        let h = await makeHarness(text: "a\r\nb")
        let tv = h.textView
        XCTAssertEqual(tv.lineBreak, .crlf)
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        tv.insertNewline(nil)
        XCTAssertEqual(h.box.text, "a\r\nb\r\n")
        let board = NSPasteboard.general
        board.clearContents()
        board.setString("x\ny", forType: .string)
        tv.paste(nil)
        XCTAssertEqual(h.box.text, "a\r\nb\r\nx\r\ny")
        XCTAssertFalse(h.box.text.contains("\n\n"))
        // Same bytes: no lone LF anywhere.
        let bytes = Array(h.box.text.utf8)
        for (i, b) in bytes.enumerated() where b == 0x0A { XCTAssertTrue(i > 0 && bytes[i - 1] == 0x0D) }
    }

    func testReturnInAnLFFileInsertsLF() async {
        let h = await makeHarness(text: "a\nb")
        h.textView.setSelectedRange(NSRange(location: 3, length: 0))
        h.textView.insertNewline(nil)
        XCTAssertEqual(h.box.text, "a\nb\n")
    }

    // MARK: Tamil and marked text (ADR conditions 3 and 6)

    func testMarkedTextIsHeldUntilTheInputMethodCommits() async {
        let h = await makeHarness()
        let tv = h.textView
        tv.setMarkedText("த", selectedRange: NSRange(location: 1, length: 0), replacementRange: Self.noRange)
        XCTAssertTrue(tv.hasMarkedText())
        XCTAssertFalse(h.coordinator.syncFromView(tv), "the edit hook ignores marked text")
        XCTAssertEqual(h.box.text, "", "provisional text never reaches the model")
        tv.setMarkedText("தம", selectedRange: NSRange(location: 2, length: 0), replacementRange: Self.noRange)
        XCTAssertFalse(h.coordinator.syncFromView(tv))
        XCTAssertEqual(h.box.text, "")
        tv.insertText("தமிழ்", replacementRange: Self.noRange)   // the commit
        XCTAssertFalse(tv.hasMarkedText())
        XCTAssertEqual(h.box.text, "தமிழ்")
    }

    /// Vignesh B1: a commit through `unmarkText()` (click away, focus loss) sends no change notification.
    func testUnmarkTextCommitsTheComposedTextToTheModel() async {
        let h = await makeHarness()
        let tv = h.textView
        tv.setMarkedText("தமி", selectedRange: NSRange(location: 3, length: 0), replacementRange: Self.noRange)
        XCTAssertEqual(h.box.text, "")
        tv.unmarkText()
        XCTAssertEqual(tv.string, "தமி")
        XCTAssertEqual(h.box.text, "தமி", "the model must hold what the window shows")
    }

    /// Cmd-S, close and quit call the model's commit hook first, so a syllable still being composed is saved.
    func testCommitHookCommitsMarkedTextBeforeSave() async {
        let h = await makeHarness(text: "x")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        tv.setMarkedText("ழ்", selectedRange: NSRange(location: 2, length: 0), replacementRange: Self.noRange)
        XCTAssertEqual(h.box.text, "x")
        XCTAssertNotNil(h.box.commit)
        h.box.commit?()
        XCTAssertFalse(tv.hasMarkedText())
        XCTAssertEqual(h.box.text, "xழ்")
    }

    /// Cmd-Q: marked text is committed in every window before the Edited check (Vignesh round 2).
    func testQuitCommitsMarkedTextInEveryWindow() async {
        let h = await makeHarness(text: "x")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        tv.setMarkedText("க", selectedRange: NSRange(location: 1, length: 0), replacementRange: Self.noRange)
        let delegate = AppDelegate()
        let model = WorkspaceModel()
        model.commitPendingEdit = h.box.commit
        let coordinator = WindowCoordinator(model: model, registry: delegate.registry)
        delegate.registry.add(coordinator)
        _ = delegate.applicationShouldTerminate(NSApplication.shared)
        XCTAssertFalse(tv.hasMarkedText())
        XCTAssertEqual(h.box.text, "xக")
    }

    func testEveryLineBreakCommandAndDroppedTextUseTheFileEnding() async {
        let h = await makeHarness(text: "a\r\n")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 3, length: 0))
        tv.insertLineBreak(nil)
        tv.insertNewlineIgnoringFieldEditor(nil)
        tv.insertParagraphSeparator(nil)
        XCTAssertEqual(h.box.text, "a\r\n\r\n\r\n\r\n")
        XCTAssertFalse(h.box.text.contains("\u{2028}"))
        let board = NSPasteboard(name: NSPasteboard.Name("iyal.test.drop"))
        board.clearContents()
        board.setString("p\nq", forType: .string)
        XCTAssertTrue(tv.readSelection(from: board, type: .string))
        XCTAssertTrue(h.box.text.hasSuffix("p\r\nq"))
        XCTAssertEqual(h.box.text.utf8.filter { $0 == 0x0A }.count, h.box.text.utf8.filter { $0 == 0x0D }.count)
    }

    func testCancelledCompositionLeavesNothing() async {
        let h = await makeHarness(text: "x")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        tv.setMarkedText("க", selectedRange: NSRange(location: 1, length: 0), replacementRange: Self.noRange)
        tv.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: Self.noRange)
        tv.unmarkText()
        XCTAssertEqual(tv.string, "x")
        XCTAssertEqual(h.box.text, "x")
    }

    func testTamilWordsTypedDirectlyKeepEveryCharacter() async {
        let h = await makeHarness()
        let tv = h.textView
        let word = "தமிழ் கொடு க்ஷ ஸ்ரீ"
        for scalar in word.unicodeScalars {
            tv.insertText(String(scalar), replacementRange: Self.noRange)
        }
        XCTAssertEqual(h.box.text, word)
        XCTAssertEqual(Array(h.box.text.utf8), Array(word.utf8))
    }

    // MARK: structure tracker (M1-18-F1, M1-21-N)

    private final class Script: Sendable {
        private let outcomes: Mutex<[AnalysisOutcome]>
        private let newest: Set<UInt64>
        init(_ outcomes: [AnalysisOutcome], newest: Set<UInt64>) {
            self.outcomes = Mutex(outcomes); self.newest = newest
        }
        func analyzer() -> StructureAnalyzer {
            StructureAnalyzer(
                analyze: { [self] _ in outcomes.withLock { $0.isEmpty ? .tilingOnly(.parserRefused, requestID: 99) : $0.removeFirst() } },
                isNewest: { [self] in newest.contains($0.requestID) })
        }
    }

    private func mapped(_ id: UInt64) throws -> AnalysisOutcome {
        .mapped(try SourceModel(bytes: Array("# Title\n".utf8)).mapped(), requestID: id)
    }

    func testTrackerAsksAgainAfterBusy() async throws {
        let script = Script([.tilingOnly(.busy, requestID: 1), .tilingOnly(.busy, requestID: 2), try mapped(3)], newest: [3])
        let tracker = StructureTracker(analyzer: script.analyzer(), debounce: .milliseconds(1), retryDelay: .milliseconds(1))
        tracker.textChanged("# Title\n")
        await tracker.task?.value
        XCTAssertEqual(tracker.requestCount, 3, "two busy answers, then the structure")
        XCTAssertNotNil(tracker.structure)
        XCTAssertNil(tracker.limit)
    }

    func testTrackerAsksAgainWhenTheResultIsNotTheNewest() async throws {
        let script = Script([try mapped(1), try mapped(2)], newest: [2])
        let tracker = StructureTracker(analyzer: script.analyzer(), debounce: .milliseconds(1), retryDelay: .milliseconds(1))
        tracker.textChanged("# Title\n")
        await tracker.task?.value
        XCTAssertEqual(tracker.requestCount, 2)
        XCTAssertNotNil(tracker.structure)
    }

    func testTrackerStopsAtALimitAndKeepsTypingFree() async {
        let script = Script([.tilingOnly(.stalled, requestID: 1)], newest: [1, 99])
        let tracker = StructureTracker(analyzer: script.analyzer(), debounce: .milliseconds(1), retryDelay: .milliseconds(1))
        tracker.textChanged("text")
        await tracker.task?.value
        XCTAssertEqual(tracker.requestCount, 1)
        XCTAssertEqual(tracker.limit, .stalled)
        XCTAssertNil(tracker.structure)
        // The next change starts a new request.
        tracker.textChanged("text more")
        await tracker.task?.value
        XCTAssertEqual(tracker.requestCount, 2)
    }
}
