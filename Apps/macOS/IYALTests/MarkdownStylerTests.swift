// covers: AC-DOC-005
// covers: AC-DOC-009
// M1-21 (medium step): the Markdown source is styled while typing. The symbols stay visible, only fonts and colours
// change, the text bytes and the undo history never change, and styling waits while an input method holds marked text.
import AppKit
import MarkdownParser
import SwiftUI
import XCTest
@testable import IYAL

@MainActor
final class MarkdownStylerTests: XCTestCase {
    private func spans(_ text: String) throws -> [StyleSpan] {
        let document = try SourceModel(bytes: Array(text.utf8)).mapped()
        return MarkdownStyler.spans(for: text, document: document)
    }

    private func range(_ needle: String, in text: String) -> NSRange { (text as NSString).range(of: needle) }

    func testHeadingBoldItalicCodeAndLinkGetSpans() throws {
        let text = "# Title\n\nSome **bold** and *it* and `code` and ~~gone~~ and [l](http://x.y).\n"
        let all = try spans(text)
        XCTAssertTrue(all.contains(StyleSpan(range: range("# Title", in: text), kind: .heading(level: 1))))
        XCTAssertTrue(all.contains(StyleSpan(range: range("#", in: text), kind: .marker)))
        XCTAssertTrue(all.contains(StyleSpan(range: range("**bold**", in: text), kind: .bold)))
        XCTAssertTrue(all.contains(StyleSpan(range: range("*it*", in: text), kind: .italic)))
        XCTAssertTrue(all.contains(StyleSpan(range: range("`code`", in: text), kind: .inlineCode)))
        XCTAssertTrue(all.contains(StyleSpan(range: range("~~gone~~", in: text), kind: .strike)))
        let bracket = range("[l]", in: text)
        XCTAssertTrue(all.contains(StyleSpan(range: NSRange(location: bracket.location + 1, length: 1), kind: .link)))
    }

    func testListQuoteAndSetextHeading() throws {
        let text = "- one\n- two **b**\n\n> quoted\n\nSetext\n======\n"
        let all = try spans(text)
        XCTAssertEqual(all.filter { $0.kind == .listMarker }.count, 2)
        XCTAssertTrue(all.contains(StyleSpan(range: range("**b**", in: text), kind: .bold)))
        XCTAssertTrue(all.contains { $0.kind == .quote })
        XCTAssertTrue(all.contains(StyleSpan(range: range("Setext", in: text), kind: .heading(level: 1))))
    }

    func testTamilAndEmojiOffsetsAreUTF16() throws {
        let text = "# தமிழ் 😀\n\n**வணக்கம்** 😀 `x`\n"
        let all = try spans(text)
        XCTAssertTrue(all.contains(StyleSpan(range: range("**வணக்கம்**", in: text), kind: .bold)))
        XCTAssertTrue(all.contains(StyleSpan(range: range("`x`", in: text), kind: .inlineCode)))
        for s in all { XCTAssertLessThanOrEqual(NSMaxRange(s.range), (text as NSString).length) }
    }

    func testFencedCodeIsNotStyledInline() throws {
        let text = "```mermaid\n**not bold** `x`\n```\n"
        let all = try spans(text)
        XCTAssertFalse(all.contains { $0.kind == .bold || $0.kind == .inlineCode })
        XCTAssertTrue(all.contains(StyleSpan(range: NSRange(location: 0, length: (text as NSString).length - 1), kind: .codeBlock)))
    }

    func testUnfinishedMarksStayPlain() throws {
        let all = try spans("an *open and **half and `tick\n")
        XCTAssertTrue(all.isEmpty)
    }

    /// Vignesh B1: an opener with no closer must not make the scan quadratic. Loose time limit; the scan is linear now.
    func testUnclosedOpenersStayFast() throws {
        for unit in ["*a ", "`a ", "[a ", "_a ", "~~a ", "**a "] {
            let text = String(repeating: unit, count: 99_000)
            let document = try SourceModel(bytes: Array(text.utf8)).mapped()
            let start = Date()
            _ = MarkdownStyler.spans(for: text, document: document)
            XCTAssertLessThan(Date().timeIntervalSince(start), 5, "opener \(unit)")
        }
    }

    func testBOMFirstLineHeadingIsStyled() throws {
        let text = "\u{FEFF}# Head\n"
        XCTAssertTrue(try spans(text).contains { $0.kind == .heading(level: 1) })
    }

    func testApplyChangesOnlyAttributes() throws {
        let text = "# Title\n\nSome **bold** text\n"
        let storage = NSTextStorage(string: text)
        MarkdownStyler.apply(try spans(text), to: storage)
        XCTAssertEqual(storage.string, text)
        let headingFont = storage.attribute(.font, at: 2, effectiveRange: nil) as? NSFont
        XCTAssertGreaterThan(headingFont?.pointSize ?? 0, NSFont.systemFontSize)
        let marker = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(marker, NSColor.secondaryLabelColor)
        let boldAt = range("bold", in: text).location
        let boldFont = storage.attribute(.font, at: boldAt, effectiveRange: nil) as? NSFont
        XCTAssertEqual(boldFont?.pointSize, NSFont.systemFontSize)
        MarkdownStyler.clear(storage)
        XCTAssertEqual(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, NSColor.textColor)
        XCTAssertEqual(storage.string, text)
    }

    // MARK: in the editor

    private final class Box { var text: String; init(_ t: String) { text = t } }

    private func makeEditor(_ text: String, parsing: Bool = false) async -> (SourceTextView, EditorTextView.Coordinator, NSWindow) {
        let box = Box(text)
        let tracker = StructureTracker(
            analyzer: StructureAnalyzer(
                analyze: { model in
                    guard parsing, let document = try? model.mapped() else { return .tilingOnly(.parserRefused, requestID: 1) }
                    return .mapped(document, requestID: 1)
                },
                isNewest: { _ in true }),
            debounce: .milliseconds(1), retryDelay: .milliseconds(1))
        let hosting = NSHostingView(rootView: EditorTextView(text: Binding(get: { box.text }, set: { box.text = $0 }),
                                                             structure: tracker))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false   // ARC owns it; the default would release it a second time on close()
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        func find(_ v: NSView) -> SourceTextView? {
            if let hit = v as? SourceTextView { return hit }
            for c in v.subviews { if let hit = find(c) { return hit } }
            return nil
        }
        for _ in 0..<50 where find(hosting) == nil {
            hosting.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(80))
        }
        let tv = find(hosting)!
        window.makeFirstResponder(tv)
        return (tv, tv.delegate as! EditorTextView.Coordinator, window)
    }

    private func pointSize(_ tv: NSTextView, at i: Int) -> CGFloat {
        ((tv.textStorage?.attribute(.font, at: i, effectiveRange: nil)) as? NSFont)?.pointSize ?? 0
    }

    func testEditorStylesWithoutChangingTextOrUndo() async throws {
        let text = "# தமிழ்\n\nplain **bold**\n"
        // The real path: the tracker parses, then the coordinator styles the result.
        let (tv, coordinator, window) = await makeEditor(text, parsing: true)
        defer { window.close() }
        for _ in 0..<100 where pointSize(tv, at: 0) == NSFont.systemFontSize {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertGreaterThan(pointSize(tv, at: 0), NSFont.systemFontSize, "the heading is larger")
        XCTAssertEqual(tv.string, text, "styling never changes the text")
        XCTAssertEqual(Array(tv.string.utf8), Array(text.utf8))
        XCTAssertEqual(tv.undoManager?.canUndo, false, "styling is not an undo step")
        XCTAssertFalse(coordinator.textKit1SwitchSeen)
    }

    /// An old result for text that is no longer there is dropped (here it would clear the style of the new text).
    func testStaleStyleResultIsDropped() async throws {
        let text = "# Head\n"
        let (tv, coordinator, window) = await makeEditor(text, parsing: true)
        defer { window.close() }
        for _ in 0..<100 where pointSize(tv, at: 0) == NSFont.systemFontSize {
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertGreaterThan(pointSize(tv, at: 0), NSFont.systemFontSize)
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        coordinator.applyStructure(nil, for: text)
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(tv.string, "# Headx\n")
        XCTAssertGreaterThan(pointSize(tv, at: 0), NSFont.systemFontSize, "the stale result must not touch the new text")
    }

    /// Marked text (a Tamil syllable in progress): no style is written until the input method commits.
    func testNoStyleIsWrittenWhileMarkedTextIsHeld() async throws {
        let text = "# Head\n"
        let (tv, coordinator, window) = await makeEditor(text, parsing: true)
        defer { window.close() }
        for _ in 0..<100 where pointSize(tv, at: 0) == NSFont.systemFontSize {
            try? await Task.sleep(for: .milliseconds(50))
        }
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.setMarkedText("\u{0BA4}", selectedRange: NSRange(location: 1, length: 0),
                         replacementRange: NSRange(location: NSNotFound, length: 0))
        coordinator.applyStructure(nil, for: tv.string)   // would clear the style if it were applied
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertGreaterThan(pointSize(tv, at: 0), NSFont.systemFontSize, "no style change while marked text is held")
        tv.unmarkText()
    }
}
