// M1-21: the Markdown source editor. A native AppKit NSTextView on TextKit 2 (EDITOR-TK2-001, ADR TD-003 in
// Spikes/SPK-ED/README.md). It shows the Markdown source with light styling (MarkdownStyler): the symbols stay visible, only fonts and
// colours change. Rendered blocks (hidden symbols, tables, images) come later.
//
// Rules this file keeps (ADR conditions):
//   1. Return and paste insert the file's own line ending (`LineBreakStyle`), so typing in a CRLF file never
//      makes mixed endings.
//   3/4. Tamil and other input methods come from AppKit; the manual Mac check and VoiceOver script are listed in the PR.
//   6. The edit hook (`Coordinator.syncFromView`) ignores marked (provisional) text until the input method commits.
//   7. Undo is the system undo of the text view; Cmd-V pastes plain text only.
//   TextKit 2 only: the view is made with `usingTextLayoutManager: true`, and nothing here touches `layoutManager`
//   (reading it would switch the view to TextKit 1). A notification observer records any switch; a test fails on it.
//   TEXTSUBST-001: automatic text changes are ON by default in the product. Until the guard M1-33 merges they ship
//   OFF, so Markdown is never changed by a quote, dash or replacement the user did not type. This is a temporary
//   step the owner knows about (board row OWNER-1219).
import AppKit
import MarkdownParser
import SwiftUI

/// The line ending a document uses. Return and paste give the editor text this style (ADR condition 1).
enum LineBreakStyle: Equatable {
    case lf, crlf, cr
    /// Mixed documents keep what they are given: nothing is rewritten.
    case mixed

    /// Scans the text once. A text without a line break counts as LF.
    static func detect(in text: String) -> LineBreakStyle {
        var lf = 0, crlf = 0, cr = 0
        var previousWasCR = false
        for byte in text.utf8 {
            if byte == 0x0A {
                if previousWasCR { crlf += 1; cr -= 1 } else { lf += 1 }
                previousWasCR = false
            } else if byte == 0x0D {
                cr += 1
                previousWasCR = true
            } else {
                previousWasCR = false
            }
        }
        switch (lf > 0, crlf > 0, cr > 0) {
        case (false, false, false), (true, false, false): return .lf
        case (false, true, false): return .crlf
        case (false, false, true): return .cr
        default: return .mixed
        }
    }

    /// The text Return inserts.
    var returnText: String {
        switch self {
        case .lf, .mixed: return "\n"
        case .crlf: return "\r\n"
        case .cr: return "\r"
        }
    }

    /// Gives every line break in `text` this style. Mixed documents keep the text as it is.
    func normalize(_ text: String) -> String {
        guard self != .mixed else { return text }
        let target = Array(returnText.unicodeScalars)
        var out = String.UnicodeScalarView()
        var previousWasCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\r" {
                out.append(contentsOf: target)
                previousWasCR = true
            } else if scalar == "\n" {
                if !previousWasCR { out.append(contentsOf: target) }  // the CR before it already gave a break
                previousWasCR = false
            } else {
                out.append(scalar)
                previousWasCR = false
            }
        }
        return String(out)
    }
}

/// The text view of the editor. It exists only to give Return and paste the document's line ending.
final class SourceTextView: NSTextView {
    var lineBreak: LineBreakStyle = .lf
    /// Called after marked text was committed by `unmarkText()` (a click elsewhere, focus loss, some input
    /// methods). AppKit sends no change notification for that, so the editor syncs the model itself (Vignesh B1).
    var onCommit: (() -> Void)?

    override func unmarkText() {
        let hadMarkedText = hasMarkedText()
        super.unmarkText()
        if hadMarkedText { onCommit?() }
    }

    private func insertLineBreak() {
        if hasMarkedText() { unmarkText() }   // commit the composition first; the key is not lost
        insertText(lineBreak.returnText, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // Return, Ctrl-Return (U+2028 by default) and the other break commands all give the file's own ending (N1).
    override func insertNewline(_ sender: Any?) { insertLineBreak() }
    override func insertLineBreak(_ sender: Any?) { insertLineBreak() }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { insertLineBreak() }
    override func insertParagraphSeparator(_ sender: Any?) { insertLineBreak() }

    /// Dropped text and Services text come through here, not through `paste` (N2).
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string, isEditable, let text = pboard.string(forType: .string) else {
            return super.readSelection(from: pboard, type: type)
        }
        insertText(lineBreak.normalize(text), replacementRange: selectedRange())
        return true
    }

    /// Cmd-V: plain text only, with the document's line ending (ADR conditions 1 and 7).
    override func paste(_ sender: Any?) {
        guard isEditable, let text = NSPasteboard.general.string(forType: .string) else {
            super.paste(sender)
            return
        }
        insertText(lineBreak.normalize(text), replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
}

/// The editor in the window. `text` is the document text held by `WorkspaceModel`.
struct EditorTextView: NSViewRepresentable {
    @Binding var text: String
    let structure: StructureTracker
    /// Gives the model a way to commit marked text before save, close and quit (Vignesh B1).
    var registerCommit: (@escaping @MainActor () -> Void) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = SourceTextView(usingTextLayoutManager: true)  // TextKit 2 (EDITOR-TK2-001)
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.usesFindBar = true
        textView.usesFontPanel = false
        textView.font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        textView.textColor = .textColor
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        Self.applyAutomaticTextChangePolicy(to: textView)
        // Writing Tools and inline prediction can change text on their own: off for source (TEXTSUBST-001 / M1-33).
        textView.writingToolsBehavior = .none
        textView.inlinePredictionType = .no
        textView.setAccessibilityLabel("Document text")
        textView.onCommit = { [weak coordinator = context.coordinator, weak textView] in
            MainActor.assumeIsolated {
                if let textView, coordinator?.syncFromView(textView) == false { coordinator?.reapplyLastStyle() }
            }
        }
        structure.onResult = { [weak coordinator = context.coordinator] document, snapshot in
            coordinator?.applyStructure(document, for: snapshot)
        }
        registerCommit { [weak textView] in textView?.unmarkText() }
        context.coordinator.observeTextKitSwitch(of: textView)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.load(text, into: textView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        if text != context.coordinator.lastSyncedText { context.coordinator.load(text, into: textView) }
    }

    /// TEXTSUBST-001 / M1-33: every automatic change is OFF until the guard that keeps Markdown safe is merged.
    static func applyAutomaticTextChangePolicy(to textView: NSTextView) {
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditorTextView
        weak var textView: SourceTextView?
        /// The text last copied between the model and the view. A model text that differs came from outside
        /// (a file opened, a reload) and is loaded into the view.
        private(set) var lastSyncedText = ""
        /// True if the view ever left TextKit 2 (it must never). Tests assert it stays false.
        private(set) var textKit1SwitchSeen = false

        /// The newest parse result that was (or is waiting to be) applied as style, with the text it belongs to.
        private var lastStyled: (document: MappedDocument?, text: String)?
        /// Bumped for every style request; an older answer that arrives late is dropped (newest wins).
        private var styleGeneration = 0
        /// The style work in progress; a newer request cancels it.
        private var styleTask: Task<Void, Never>?

        init(_ parent: EditorTextView) { self.parent = parent }

        /// Styles the text from a parse result. Runs only if the view still holds exactly the parsed text and no
        /// input method holds marked text (Tamil, Japanese, ...). The spans are computed off the main thread.
        /// Attributes only: the bytes and the undo history do not change.
        func applyStructure(_ document: MappedDocument?, for snapshot: String) {
            lastStyled = (document, snapshot)
            styleGeneration += 1
            let generation = styleGeneration
            guard let textView, !textView.hasMarkedText(), Self.sameBytes(textView.string, snapshot) else { return }
            guard let document else {
                styleTask?.cancel()
                write(to: textView) { MarkdownStyler.clear($0) }
                return
            }
            styleTask?.cancel()
            styleTask = Task { [weak self] in
                let work = Task.detached(priority: .userInitiated) {
                    MarkdownStyler.spans(for: snapshot, document: document)
                }
                let spans = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard let self, generation == self.styleGeneration, let textView = self.textView,
                      !textView.hasMarkedText(), Self.sameBytes(textView.string, snapshot),
                      !Task.isCancelled else { return }
                self.write(to: textView) { MarkdownStyler.apply(spans, to: $0) }
            }
        }

        /// Attribute changes go through the content storage's editing transaction, the TextKit 2 way to change a
        /// storage that a text layout manager is showing (it tells the layout what changed).
        private func write(to textView: NSTextView, _ change: (NSTextStorage) -> Void) {
            guard let storage = textView.textStorage else { return }
            if let content = textView.textContentStorage {
                content.performEditingTransaction { change(storage) }
            } else {
                change(storage)
            }
        }

        /// After marked text ended without a text change, no new parse comes: style again from the last result.
        /// It runs one turn later, never inside `unmarkText()`: changing attributes in the middle of an input
        /// method's commit crashed the editor on the macOS runner (endless re-entry, then a stack overflow).
        func reapplyLastStyle() {
            Task { @MainActor [weak self] in
                guard let self, let last = self.lastStyled, let document = last.document else { return }
                self.applyStructure(document, for: last.text)
            }
        }

        private static func hasBaseTypingAttributes(_ textView: NSTextView) -> Bool {
            let typing = textView.typingAttributes
            let font = typing[.font] as? NSFont
            return font == MarkdownStyler.baseFont && typing[.obliqueness] == nil
                && typing[.backgroundColor] == nil && typing[.underlineStyle] == nil
                && typing[.strikethroughStyle] == nil
                && (typing[.foregroundColor] as? NSColor) == NSColor.textColor
        }

        /// Equal bytes, not just canonically equal text: style offsets are byte based.
        private static func sameBytes(_ a: String, _ b: String) -> Bool { a.utf8.elementsEqual(b.utf8) }

        /// Typing next to styled text must not inherit its style (a bold or heading font) before the next parse.
        func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange,
                      replacementString: String?) -> Bool {
            // Not while an input method composes (changing typing attributes there re-enters the composition),
            // and only when they differ.
            if !textView.hasMarkedText(), !Self.hasBaseTypingAttributes(textView) {
                textView.typingAttributes = MarkdownStyler.baseAttributes
            }
            return true
        }

        func observeTextKitSwitch(of textView: NSTextView) {
            // The observer goes away with the text view it watches.
            _ = NotificationCenter.default.addObserver(
                forName: NSTextView.willSwitchToNSLayoutManagerNotification, object: textView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.textKit1SwitchSeen = true }
            }
        }

        /// Puts text that came from the model into the view: a new document or a reload. It starts a fresh undo
        /// history (a reload is a barrier, as in the engine) and keeps the caret near where it was.
        func load(_ text: String, into textView: SourceTextView) {
            if textView.hasMarkedText() {
                textView.onCommit = nil   // the new text replaces it: nothing to sync
                textView.unmarkText()
                textView.onCommit = { [weak self, weak textView] in
                    MainActor.assumeIsolated {
                        if let textView, self?.syncFromView(textView) == false { self?.reapplyLastStyle() }
                    }
                }
            }
            let caret = textView.selectedRange()
            textView.string = text
            lastStyled = nil
            textView.lineBreak = LineBreakStyle.detect(in: text)
            let length = (text as NSString).length
            let location = min(caret.location, length)
            textView.setSelectedRange(NSRange(location: location, length: min(caret.length, length - location)))
            textView.undoManager?.removeAllActions()
            lastSyncedText = text
            parent.structure.textChanged(text)
        }

        /// The edit hook. Marked text (an input method's provisional text, for example while a Tamil syllable is
        /// still being composed) is not sent on; the commit is (ADR condition 6). Returns whether the model was updated.
        @discardableResult
        func syncFromView(_ textView: NSTextView) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            let text = textView.string
            guard text != lastSyncedText else { return false }
            lastSyncedText = text
            parent.text = text
            parent.structure.textChanged(text)
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            syncFromView(textView)
        }
    }
}
