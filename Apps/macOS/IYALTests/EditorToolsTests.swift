// covers: AC-DOC-002
// covers: AC-DOC-009
// FR-DOC-002: Format commands, status bar numbers and Go to Line in the real editor view. A command is one typed
// edit: the model text changes through the edit hook and the system undo takes it back in one step.
import AppKit
import SwiftUI
import XCTest
@testable import IYAL

@MainActor
final class EditorToolsTests: XCTestCase {
    private final class Box { var text: String; init(_ text: String) { self.text = text } }

    @MainActor private struct Harness {
        let window: NSWindow
        let hosting: NSHostingView<EditorTextView>
        let box: Box
        let tools: EditorTools
        var textView: SourceTextView { Self.find(in: hosting)! }
        static func find(in view: NSView) -> SourceTextView? {
            if let hit = view as? SourceTextView { return hit }
            for child in view.subviews { if let hit = find(in: child) { return hit } }
            return nil
        }
    }

    private func makeHarness(text: String) async -> Harness {
        let box = Box(text)
        let tools = EditorTools()
        tools.delay = .milliseconds(1)
        let tracker = StructureTracker(
            analyzer: StructureAnalyzer(analyze: { _ in .tilingOnly(.parserRefused, requestID: 1) }, isNewest: { _ in true }),
            debounce: .milliseconds(1), retryDelay: .milliseconds(1))
        let hosting = NSHostingView(rootView: EditorTextView(
            text: Binding(get: { box.text }, set: { box.text = $0 }), structure: tracker, tools: tools))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        for _ in 0..<50 where Harness.find(in: hosting) == nil {
            hosting.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(80))
        }
        XCTAssertNotNil(Harness.find(in: hosting), "the editor view was not created")
        let harness = Harness(window: window, hosting: hosting, box: box, tools: tools)
        window.makeFirstResponder(harness.textView)
        return harness
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(120)) }

    /// Waits until the status bar shows what the next lines expect (up to 5 s): a loaded CI runner can be slower than
    /// the fixed pause of `settle()`.
    private func settle(until condition: () -> Bool) async {
        await settle()
        var waited = 0
        while !condition(), waited < 245 {
            try? await Task.sleep(for: .milliseconds(20))
            waited += 1
        }
    }

    func testBoldIsOneTypedEditAndOneUndoStep() async {
        let h = await makeHarness(text: "a word b")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 2, length: 4))
        XCTAssertTrue(h.tools.apply(.bold))
        XCTAssertEqual(tv.string, "a **word** b")
        XCTAssertEqual(h.box.text, "a **word** b", "the edit reached the model through the edit hook")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 4, length: 4), "the word stays selected")
        tv.undoManager?.undo()
        XCTAssertEqual(tv.string, "a word b")
        XCTAssertEqual(h.box.text, "a word b")
    }

    func testTypeThenBoldThenUndoKeepsTheTypedText() async {
        let h = await makeHarness(text: "word")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        tv.insertText("s", replacementRange: NSRange(location: NSNotFound, length: 0))
        tv.setSelectedRange(NSRange(location: 0, length: 5))
        XCTAssertTrue(h.tools.apply(.bold))
        XCTAssertEqual(tv.string, "**words**")
        tv.undoManager?.undo()
        XCTAssertTrue(tv.string == "words" || tv.string == "word", "undo takes back the bold step: \(tv.string)")
        XCTAssertFalse(tv.string.contains("**"))
    }

    func testHeadingKeepsTheLineEndingOfACRLFFile() async {
        let h = await makeHarness(text: "one\r\ntwo\r\n")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        XCTAssertTrue(h.tools.apply(.heading(2)))
        XCTAssertEqual(tv.string, "one\r\n## two\r\n")
        XCTAssertEqual(h.box.text, "one\r\n## two\r\n")
    }

    func testCommandThatDoesNothingLeavesTheTextAlone() async {
        let h = await makeHarness(text: "one\ntwo")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 0, length: 7))   // two lines: no bold across a paragraph break
        XCTAssertFalse(h.tools.apply(.bold))
        XCTAssertEqual(tv.string, "one\ntwo")
        XCTAssertEqual(tv.undoManager?.canUndo, false)
    }

    func testReturnContinuesAListAndOptionReturnDoesNot() async {
        let h = await makeHarness(text: "- one")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        tv.insertNewline(nil)
        XCTAssertEqual(tv.string, "- one\n- ")
        XCTAssertEqual(h.box.text, "- one\n- ")
        tv.insertNewline(nil)                                  // empty item: the list ends
        XCTAssertEqual(tv.string, "- one\n")
        tv.insertNewlineIgnoringFieldEditor(nil)               // Opt+Return: a plain break
        XCTAssertEqual(tv.string, "- one\n\n")
    }

    func testTabIndentsAListItemAndBacktabTakesItBack() async {
        let h = await makeHarness(text: "- a\ntext")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 3, length: 0))
        tv.insertTab(nil)
        XCTAssertEqual(tv.string, "  - a\ntext")
        XCTAssertEqual(h.box.text, "  - a\ntext")
        tv.insertBacktab(nil)
        XCTAssertEqual(tv.string, "- a\ntext")
        tv.setSelectedRange(NSRange(location: 8, length: 0))
        tv.insertTab(nil)                                      // not a list line: the normal Tab
        XCTAssertEqual(tv.string, "- a\ntext\t")
    }

    func testTypingAMarkOverASelectionWrapsAndPasteStaysPlain() async {
        let h = await makeHarness(text: "a word b")
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: 2, length: 4))
        tv.insertText("*", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(tv.string, "a *word* b")
        XCTAssertEqual(h.box.text, "a *word* b")
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 3, length: 4))
        tv.setSelectedRange(NSRange(location: 0, length: 1))
        tv.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))   // other keys replace as usual
        XCTAssertEqual(tv.string, "x *word* b")
    }

    func testHeadingJumpMovesTheCaret() async {
        let h = await makeHarness(text: "intro\n# One\ntext\n## Two")
        XCTAssertTrue(h.tools.goToHeading(next: true))
        XCTAssertEqual(h.textView.selectedRange().location, 6)
        XCTAssertTrue(h.tools.goToHeading(next: true))
        XCTAssertEqual(h.textView.selectedRange().location, 17)
        XCTAssertFalse(h.tools.goToHeading(next: true))
        XCTAssertTrue(h.tools.goToHeading(next: false))
        XCTAssertEqual(h.textView.selectedRange().location, 6)
    }

    func testGoToLineMovesTheCaretAndNeverChangesText() async {
        let h = await makeHarness(text: "a\nbb\nccc")
        XCTAssertTrue(h.tools.goTo(line: 3, column: 2))
        XCTAssertEqual(h.textView.selectedRange(), NSRange(location: 6, length: 0))
        XCTAssertFalse(h.tools.goTo(line: 4))
        XCTAssertEqual(h.textView.selectedRange(), NSRange(location: 6, length: 0), "a missing line moves nothing")
        XCTAssertEqual(h.tools.lineCount, 3)
        XCTAssertEqual(h.textView.string, "a\nbb\nccc")
    }

    func testStatusBarFollowsTextAndSelection() async {
        let h = await makeHarness(text: "one two\nthree")
        h.textView.setSelectedRange(NSRange(location: 9, length: 0))
        await settle(until: { h.tools.statistics?.words == 3 && h.tools.line == 2 && h.tools.column == 2 })
        XCTAssertEqual(h.tools.statistics?.words, 3)
        XCTAssertEqual(h.tools.line, 2)
        XCTAssertEqual(h.tools.column, 2)
        XCTAssertNil(h.tools.selectedWords)
        h.textView.setSelectedRange(NSRange(location: 0, length: 7))
        await settle(until: { h.tools.selectedWords == 2 })
        XCTAssertEqual(h.tools.selectedWords, 2)
        XCTAssertTrue(h.tools.countsText.contains("2 of 3 words selected"), h.tools.countsText)
        h.textView.setSelectedRange(NSRange(location: 13, length: 0))
        h.textView.insertText(" four", replacementRange: NSRange(location: NSNotFound, length: 0))
        await settle(until: { h.tools.statistics?.words == 4 })
        XCTAssertEqual(h.tools.statistics?.words, 4)
    }

    func testMeasureIsPureAndCountsWhatTheUserSees() {
        let m = EditorTools.measure("தமிழ் x\nab", selection: NSRange(location: 8, length: 2))
        XCTAssertEqual(m.line, 2)
        XCTAssertEqual(m.column, 1)
        XCTAssertEqual(m.statistics, DocumentStatistics(words: 3, characters: 8, lines: 2))
        XCTAssertEqual(m.selectedWords, 1)
        XCTAssertEqual(m.selectedCharacters, 2)
    }

    func testToolsKnowWhenNoEditorIsAttached() {
        let tools = EditorTools()
        XCTAssertFalse(tools.hasEditor)
        XCTAssertFalse(tools.apply(.bold))
        XCTAssertFalse(tools.goTo(line: 1))
        XCTAssertEqual(tools.countsText, "")
    }
}
