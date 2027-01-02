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
//   TEXTSUBST-001 / M1-33: smart quotes, smart dashes, text replacement and spelling correction are ON by default
//   (the user can turn each off in Edit > Substitutions; the choice is kept). They are switched off for as long as
//   the caret is where they would break Markdown: front matter, fenced code (Mermaid too), inline code, link and
//   image destinations, reference definitions and open HTML tags (`AutomaticTextGuard`). Every automatic change is
//   an ordinary edit: it goes through the edit hook and the undo manager. Opening and saving change no byte.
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

/// The user's choice for each automatic text change (TEXTSUBST-001). All are ON until the user turns one off.
/// The choice is an app setting, kept in the app's own preferences, never in the workspace.
enum TextChangePreferences {
    enum Kind: String, CaseIterable {
        case quotes = "IYAL.autoSmartQuotes"
        case dashes = "IYAL.autoSmartDashes"
        case replacement = "IYAL.autoTextReplacement"
        case spelling = "IYAL.autoSpellingCorrection"
    }

    static func isOn(_ kind: Kind, in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: kind.rawValue) as? Bool ?? true
    }

    static func set(_ kind: Kind, _ on: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: kind.rawValue)
    }
}

/// The text view of the editor. It gives Return and paste the document's line ending, and keeps the user's
/// choice for automatic text changes when the user toggles one in the Substitutions menu.
final class SourceTextView: NSTextView {
    var lineBreak: LineBreakStyle = .lf
    /// Called after the user changed a Substitutions menu item, so the editor applies the new choice at the caret.
    var onTextChangeChoice: (() -> Void)?
    var defaults: UserDefaults = .standard

    // R5-07 (FR-DOC-002, AC-DOC-005): a soft band behind the line of the caret (View > Highlight Current Line, default on). It is drawn
    // only, never part of the text, and only when nothing is selected. The colour follows the system accent and gets stronger when
    // Increase Contrast is on. The setting is an app preference, never a file in the workspace.
    static let highlightLineKey = "editor.highlightCurrentLine"
    var highlightsCurrentLine = true { didSet { if highlightsCurrentLine != oldValue { needsDisplay = true } } }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard highlightsCurrentLine, selectedRange().length == 0, !hasMarkedText(), window != nil else { return }
        let caret = NSRange(location: min(selectedRange().location, (string as NSString).length), length: 0)
        let screen = firstRect(forCharacterRange: caret, actualRange: nil)
        guard screen != .zero, let window else { return }
        let inWindow = window.convertFromScreen(screen)
        let local = convert(inWindow, from: nil)
        guard local.height > 0, local.height < 2000 else { return }
        let band = NSRect(x: 0, y: local.minY, width: bounds.width, height: local.height)
        guard band.intersects(rect) else { return }
        let strong = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        NSColor.controlAccentColor.withAlphaComponent(strong ? 0.18 : 0.08).setFill()
        band.fill()
    }

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        if highlightsCurrentLine { needsDisplay = true }
    }

    private func toggle(_ kind: TextChangePreferences.Kind) {
        TextChangePreferences.set(kind, !TextChangePreferences.isOn(kind, in: defaults), in: defaults)
        onTextChangeChoice?()
    }

    override func toggleAutomaticQuoteSubstitution(_ sender: Any?) { toggle(.quotes) }
    override func toggleAutomaticDashSubstitution(_ sender: Any?) { toggle(.dashes) }
    override func toggleAutomaticTextReplacement(_ sender: Any?) { toggle(.replacement) }
    override func toggleAutomaticSpellingCorrection(_ sender: Any?) { toggle(.spelling) }
    /// Called after marked text was committed by `unmarkText()` (a click elsewhere, focus loss, some input
    /// methods). AppKit sends no change notification for that, so the editor syncs the model itself (Vignesh B1).
    var onCommit: (() -> Void)?

    override func unmarkText() {
        let hadMarkedText = hasMarkedText()
        super.unmarkText()
        if hadMarkedText { onCommit?() }
    }

    private func insertLineBreak(smart: Bool = false) {
        if hasMarkedText() { unmarkText() }   // commit the composition first; the key is not lost
        // FR-DOC-002: Return in a list or quote continues it; on an empty item it ends the list (ListEditor).
        if smart, isEditable, selectedRange().length == 0,
           let edit = ListEditor.returnEdit(in: textStorage?.mutableString ?? string as NSString,
                                            caret: selectedRange().location, lineBreak: lineBreak.returnText) {
            insertText(edit.replacement, replacementRange: edit.range)
            setSelectedRange(edit.selection)
            return
        }
        insertText(lineBreak.returnText, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // Return, Ctrl-Return (U+2028 by default) and the other break commands all give the file's own ending (N1).
    // Only plain Return is smart: Opt+Return and the others always give a plain line break.
    override func insertNewline(_ sender: Any?) { insertLineBreak(smart: true) }
    override func insertLineBreak(_ sender: Any?) { insertLineBreak() }
    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { insertLineBreak() }
    override func insertParagraphSeparator(_ sender: Any?) { insertLineBreak() }

    /// Dropped text and Services text come through here, not through `paste` (N2).
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string, isEditable, let text = pboard.string(forType: .string) else {
            return super.readSelection(from: pboard, type: type)
        }
        plainInsert(lineBreak.normalize(text), at: selectedRange())
        return true
    }

    /// Cmd-V: plain text only, with the document's line ending (ADR conditions 1 and 7).
    override func paste(_ sender: Any?) {
        guard isEditable, let text = NSPasteboard.general.string(forType: .string) else {
            super.paste(sender)
            return
        }
        // One web address over selected text makes a link (SmartTyping); the address is never fetched.
        if let edit = SmartTyping.pasteLink(text, in: textStorage?.mutableString ?? string as NSString,
                                            selection: selectedRange()) {
            insertText(edit.replacement, replacementRange: edit.range)
            setSelectedRange(edit.selection)
            undoManager?.setActionName("Paste as Link")
            return
        }
        plainInsert(lineBreak.normalize(text), at: NSRange(location: NSNotFound, length: 0))
    }

    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }

    /// True while the editor inserts text that must replace the selection as it is (paste, drop): no wrapping.
    private var insertsPlain = false

    private func plainInsert(_ text: String, at range: NSRange) {
        insertsPlain = true
        defer { insertsPlain = false }
        insertText(text, replacementRange: range)
    }

    /// Typing `*`, `_`, a backtick, `~`, `[` or `(` over a selected piece of one line wraps it (SmartTyping).
    override func insertText(_ string: Any, replacementRange: NSRange) {
        if replacementRange.location == NSNotFound, !insertsPlain, isEditable, !hasMarkedText(),
           selectedRange().length > 0,
           let typed = (string as? String) ?? (string as? NSAttributedString)?.string, typed.utf16.count == 1,
           let edit = SmartTyping.surround(typed, in: textStorage?.mutableString ?? self.string as NSString,
                                           selection: selectedRange()) {
            super.insertText(edit.replacement, replacementRange: edit.range)
            setSelectedRange(edit.selection)
            undoManager?.setActionName("Wrap Selection")
            return
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    /// Format menu (FR-DOC-002): the command's edit goes in as one ordinary typed change, so the model, autosave and
    /// undo see it like typing. Not while an input method composes. Returns false (and beeps) when nothing was done.
    @discardableResult
    func apply(_ format: MarkdownFormat) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = MarkdownFormatter.edit(format, in: string, selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        if edit.replacement.isEmpty && edit.range.length == 0 {
            setSelectedRange(edit.selection)
            return true
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName(format.undoTitle)
        return true
    }

    /// Insert menu (FR-DOC-002): a Markdown block at the caret, as one ordinary typed change.
    @discardableResult
    func insert(_ block: MarkdownInsert) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = MarkdownInserter.edit(block, in: textStorage?.mutableString ?? string as NSString,
                                               selection: selectedRange(), lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
        undoManager?.setActionName(block.undoTitle)
        return true
    }

    /// Format > Lines: move, duplicate or delete the lines of the selection, as one ordinary typed change.
    @discardableResult
    func perform(_ command: LineCommand) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = LineEditor.edit(command, in: textStorage?.mutableString ?? string as NSString,
                                         selection: selectedRange(), lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
        undoManager?.setActionName(command.undoTitle)
        return true
    }

    /// Tab and Shift+Tab on list items indent and outdent them (ListEditor). Anywhere else the normal Tab runs.
    override func insertTab(_ sender: Any?) { if !indentList(outdent: false) { super.insertTab(sender) } }
    override func insertBacktab(_ sender: Any?) { if !indentList(outdent: true) { super.insertBacktab(sender) } }

    /// Returns true when it changed the text. Not while an input method composes.
    @discardableResult
    func indentList(outdent: Bool) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = ListEditor.indentEdit(in: textStorage?.mutableString ?? string as NSString,
                                               selection: selectedRange(), outdent: outdent) else { return false }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName(outdent ? "Decrease Indent" : "Increase Indent")
        return true
    }

    /// PREVIEW-12: a click on a task box in the preview. One character changes, as a typed change (Undo works); the
    /// caret and the selection stay where they were.
    @discardableResult
    func toggleTaskBox(index: Int, expectedText: String) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = TaskToggle.toggle(string, index: index, expectedText: expectedText) else {
            NSSound.beep()
            return false
        }
        let selection = selectedRange()
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(selection)
        undoManager?.setActionName("Toggle Task")
        return true
    }

    /// Format > Toggle Task: task boxes of the list items in the selection (ListEditor). True when it changed the text.
    @discardableResult
    func toggleTasks() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = ListEditor.taskEdit(in: textStorage?.mutableString ?? string as NSString,
                                             selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Toggle Task")
        return true
    }

    /// Format > Align Table: lines up the columns of the table at the caret (TableFormatter), as one typed change.
    @discardableResult
    func alignTable() -> Bool {
        guard isEditable, !hasMarkedText(), selectedRange().length == 0,
              let edit = TableFormatter.alignEdit(in: textStorage?.mutableString ?? string as NSString,
                                                  caret: selectedRange().location) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Align Table")
        return true
    }

    /// Insert > Table Row Below: an empty row under the caret's table row (TableFormatter), as one typed change.
    @discardableResult
    func insertTableRow() -> Bool {
        guard isEditable, !hasMarkedText(), selectedRange().length == 0,
              let edit = TableFormatter.insertRowEdit(in: textStorage?.mutableString ?? string as NSString,
                                                      caret: selectedRange().location, lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Insert Table Row")
        return true
    }

    /// Insert > Delete Table Row: takes away the caret's body row (TableFormatter), as one typed change.
    @discardableResult
    func deleteTableRow() -> Bool {
        guard isEditable, !hasMarkedText(), selectedRange().length == 0,
              let edit = TableFormatter.deleteRowEdit(in: textStorage?.mutableString ?? string as NSString,
                                                      caret: selectedRange().location) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Delete Table Row")
        return true
    }

    /// Insert > Table Column Right, Delete Table Column and Sort Table by Column (TableEditor), as one typed change.
    @discardableResult
    func editTableColumn(_ command: TableColumnCommand) -> Bool {
        guard isEditable, !hasMarkedText(), selectedRange().length == 0 else { NSSound.beep(); return false }
        let ns = textStorage?.mutableString ?? string as NSString
        let caret = selectedRange().location
        let edit: FormatEdit?
        let name: String
        switch command {
        case .insert: edit = TableEditor.insertColumnEdit(in: ns, caret: caret); name = "Insert Table Column"
        case .delete: edit = TableEditor.deleteColumnEdit(in: ns, caret: caret); name = "Delete Table Column"
        case .sortAscending: edit = TableEditor.sortEdit(in: ns, caret: caret, descending: false); name = "Sort Table"
        case .sortDescending: edit = TableEditor.sortEdit(in: ns, caret: caret, descending: true); name = "Sort Table"
        }
        guard let edit else { NSSound.beep(); return false }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName(name)
        return true
    }

    /// Edit > Hard Wrap Paragraphs / Join Paragraph Lines (ParagraphReflow), as one typed change.
    @discardableResult
    func reflowParagraphs(join: Bool) -> Bool {
        guard isEditable, !hasMarkedText() else { NSSound.beep(); return false }
        let ns = textStorage?.mutableString ?? string as NSString
        guard let edit = join ? ParagraphReflow.joinEdit(in: ns, selection: selectedRange())
                              : ParagraphReflow.wrapEdit(in: ns, selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName(join ? "Join Paragraph Lines" : "Hard Wrap Paragraphs")
        return true
    }

    /// Format > Lists: Bulleted, Numbered, Task List and Renumber (ListConverter), as one typed change.
    @discardableResult
    func convertList(_ conversion: ListConversion) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = ListConverter.edit(in: textStorage?.mutableString ?? string as NSString,
                                            selection: selectedRange(), to: conversion) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName(conversion.undoTitle)
        return true
    }

    /// Insert > Callout: a GitHub alert (`> [!NOTE]` and so on) around the selection (CalloutInserter), as one typed
    /// change.
    @discardableResult
    func insertCallout(kind: String) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = CalloutInserter.edit(kind: kind, in: textStorage?.mutableString ?? string as NSString,
                                              selection: selectedRange(), lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Insert Callout")
        return true
    }

    /// Format > Transformations: upper case, lower case or capitalized words for the selected text (TextTransformer), as
    /// one typed change.
    @discardableResult
    func transformSelection(_ transform: TextTransformer.Transform) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = TextTransformer.edit(in: textStorage?.mutableString ?? string as NSString,
                                              selection: selectedRange(), transform: transform) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Change Case")
        return true
    }

    /// Insert > Date and Insert > Date and Time: today's date as plain text at the caret (DateInserter), as one typed
    /// change.
    @discardableResult
    func insertDate(style: DateInserter.Style) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = DateInserter.edit(in: textStorage?.mutableString ?? string as NSString, selection: selectedRange(),
                                           date: Date(), style: style, timeZone: .current) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Insert Date")
        return true
    }

    /// Insert > Table of Contents: a list of links to the headings (levels 2 to 4) at the caret (TableOfContentsInserter), as one typed change.
    @discardableResult
    func insertTableOfContents() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = TableOfContentsInserter.edit(in: textStorage?.mutableString ?? string as NSString, selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Insert Table of Contents")
        return true
    }

    /// Insert > Math Block: the selected lines between two `$$` lines, or the marks taken away again (MathBlockInserter),
    /// as one typed change.
    @discardableResult
    func insertMathBlock() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = MathBlockInserter.edit(in: textStorage?.mutableString ?? string as NSString,
                                                selection: selectedRange(), lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Insert Math Block")
        return true
    }

    /// Insert > Collapsible Section: the selected lines inside a `<details>` block (DetailsInserter), as one typed change.
    @discardableResult
    func insertDetails() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = DetailsInserter.edit(in: textStorage?.mutableString ?? string as NSString,
                                              selection: selectedRange(), lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Insert Collapsible Section")
        return true
    }

    /// Insert > Footnote: `[^n]` at the caret and a definition line at the end (FootnoteInserter), as one typed change.
    @discardableResult
    func insertFootnote() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = FootnoteInserter.edit(in: textStorage?.mutableString ?? string as NSString,
                                               selection: selectedRange(), lineBreak: lineBreak.returnText) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
        undoManager?.setActionName("Insert Footnote")
        return true
    }

    /// Insert > Convert Selection to Table: tab or comma separated lines become a pipe table (TableConverter), as one
    /// typed change.
    @discardableResult
    func convertSelectionToTable() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = TableConverter.edit(in: textStorage?.mutableString ?? string as NSString,
                                             selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Convert to Table")
        return true
    }

    /// Edit > Expand Selection / Shrink Selection (SelectionExpander): word, sentence, line, paragraph, section, document.
    private var selectionExpander = SelectionExpander()

    @discardableResult
    func expandSelection(grow: Bool) -> Bool {
        guard !hasMarkedText() else { return false }
        let ns = textStorage?.mutableString ?? string as NSString
        let next = grow ? selectionExpander.expand(in: ns, current: selectedRange())
                        : selectionExpander.shrink(in: ns, current: selectedRange())
        guard let next else { NSSound.beep(); return false }
        setSelectedRange(next)
        scrollRangeToVisible(next)
        return true
    }

    /// Format > Promote / Demote Heading: moves the heading lines in the selection one level (HeadingShifter), as one
    /// typed change.
    @discardableResult
    func shiftHeadings(promote: Bool) -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = HeadingShifter.edit(in: textStorage?.mutableString ?? string as NSString,
                                             selection: selectedRange(), promote: promote) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName(promote ? "Promote Heading" : "Demote Heading")
        return true
    }

    /// Format > Convert Quotes: straight quotes to curly ones and -- to an en dash on the selected lines (QuoteConverter), as one typed change.
    @discardableResult
    func convertQuotes() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = QuoteConverter.edit(in: textStorage?.mutableString ?? string as NSString, selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Convert Quotes")
        return true
    }

    /// Format > Links: Inline Links to Reference Style, and back (LinkStyleConverter), as one typed change.
    @discardableResult
    func convertLinkStyle(toReference: Bool) -> Bool {
        guard isEditable, !hasMarkedText() else { NSSound.beep(); return false }
        let ns = textStorage?.mutableString ?? string as NSString
        guard let edit = toReference ? LinkStyleConverter.toReferenceEdit(in: ns, selection: selectedRange())
                                     : LinkStyleConverter.toInlineEdit(in: ns, selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        let keep = selectedRange()
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(NSRange(location: min(keep.location, (string as NSString).length), length: 0))
        undoManager?.setActionName(toReference ? "Links to Reference Style" : "Links to Inline Style")
        return true
    }

    /// Edit > Copy Table as CSV / TSV (TableExporter): the table at the caret goes to the pasteboard as plain text. The document is not changed.
    @discardableResult
    func copyTable(as format: TableExportFormat) -> Bool {
        guard let text = TableExporter.export(in: textStorage?.mutableString ?? string as NSString,
                                              caret: selectedRange().location, as: format) else {
            NSSound.beep()
            return false
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        return true
    }

    /// Edit > Tidy Document... (DocumentTidy): says how many clean-ups it would make and changes the text only when the user chooses
    /// "Tidy". One typed change, so one undo. Never runs by itself.
    @discardableResult
    func tidyDocument() -> Bool {
        guard isEditable, !hasMarkedText() else { NSSound.beep(); return false }
        let ns = textStorage?.mutableString ?? string as NSString
        let alert = NSAlert()
        guard let result = DocumentTidy.edit(in: ns) else {
            if DocumentTidy.isTooLong(ns) {
                alert.messageText = "The document is too long to tidy"
                alert.informativeText = "Tidy Document works on files up to about 5 million characters."
                alert.addButton(withTitle: "OK")
                alert.runModal()
                return false
            }
            alert.messageText = "Nothing to tidy"
            alert.informativeText = "The document has no extra blank lines, tabs in lists or odd line breaks."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            return false
        }
        alert.messageText = result.tidy.changes == 1 ? "Tidy Document: 1 change" : "Tidy Document: \(result.tidy.changes) changes"
        alert.informativeText = result.tidy.summary.joined(separator: "\n")
        alert.addButton(withTitle: "Tidy")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        let keep = selectedRange()
        insertText(result.edit.replacement, replacementRange: result.edit.range)
        // The caret stays at the same place in the text: before the change it does not move, after it it moves by the length difference.
        let edit = result.edit.range
        let delta = result.edit.replacement.utf16.count - edit.length
        var place = keep.location
        if place >= NSMaxRange(edit) { place += delta } else if place > edit.location { place = edit.location + result.edit.replacement.utf16.count }
        setSelectedRange(NSRange(location: max(0, min(place, (string as NSString).length)), length: 0))
        undoManager?.setActionName("Tidy Document")
        return true
    }

    /// Edit > Paste as Markdown (HTMLToMarkdown): the HTML on the pasteboard goes in as Markdown. The HTML is untrusted and is only read as text
    /// (nothing is loaded or run). Without HTML, or when it is too long, the plain text is pasted. The normal paste is not changed.
    @discardableResult
    func pasteAsMarkdown() -> Bool {
        guard isEditable, !hasMarkedText() else { NSSound.beep(); return false }
        let board = NSPasteboard.general
        var text: String?
        if let html = board.string(forType: .html), let converted = HTMLToMarkdown.convert(html), !converted.isEmpty { text = converted }
        if text == nil, let plain = board.string(forType: .string), !plain.isEmpty { text = plain }
        guard let text else { NSSound.beep(); return false }
        insertText(text, replacementRange: selectedRange())
        undoManager?.setActionName("Paste as Markdown")
        return true
    }

    /// Format > Clear Formatting: takes the inline marks out of the selected lines (FormatClearer), as one typed change.
    @discardableResult
    func clearFormatting() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = FormatClearer.edit(in: textStorage?.mutableString ?? string as NSString, selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Clear Formatting")
        return true
    }

    /// Edit > Toggle Comment: wraps the selected lines in HTML comments or takes the marks away (CommentToggler), as
    /// one typed change.
    @discardableResult
    func toggleComment() -> Bool {
        guard isEditable, !hasMarkedText(),
              let edit = CommentToggler.edit(in: textStorage?.mutableString ?? string as NSString,
                                             selection: selectedRange()) else {
            NSSound.beep()
            return false
        }
        insertText(edit.replacement, replacementRange: edit.range)
        setSelectedRange(edit.selection)
        undoManager?.setActionName("Toggle Comment")
        return true
    }

    /// Go to Line: puts the caret at the offset, shows it and gives the editor the keyboard focus. Changes no text.
    func moveCaret(to offset: Int) {
        let length = (string as NSString).length
        let range = NSRange(location: min(max(offset, 0), length), length: 0)
        window?.makeFirstResponder(self)
        setSelectedRange(range)
        scrollRangeToVisible(range)
    }
}

extension MarkdownFormat {
    /// The name in Edit > Undo and Redo.
    var undoTitle: String {
        switch self {
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .strikethrough: return "Strikethrough"
        case .code: return "Code"
        case .link: return "Link"
        case .heading(let level): return "Heading \(level)"
        case .bodyText: return "Body Text"
        case .bulletList: return "Bulleted List"
        case .numberedList: return "Numbered List"
        case .quote: return "Quote"
        }
    }
}

/// The editor in the window. `text` is the document text held by `WorkspaceModel`.
struct EditorTextView: NSViewRepresentable {
    @Binding var text: String
    let structure: StructureTracker
    /// Gives the model a way to commit marked text before save, close and quit (Vignesh B1).
    var registerCommit: (@escaping @MainActor () -> Void) -> Void = { _ in }
    /// Tells the model whether an input method is composing now: autosave waits for it (M1-24a, M1-31 G1).
    var registerComposing: (@escaping @MainActor () -> Bool) -> Void = { _ in }
    /// Gives the outline a way to move the caret to an offset (FR-DOC-006). It selects nothing and changes no text.
    var registerReveal: (@escaping @MainActor (Int) -> Void) -> Void = { _ in }
    /// Called after the view has taken a new text from the model (a file opened or reloaded), so a waiting caret move can run.
    var onLoaded: (@MainActor () -> Void)?
    /// DOC-STATE-1: gives the model a way to read the caret and scroll place.
    var registerPlace: (@escaping @MainActor () -> DocumentViewState?) -> Void = { _ in }
    /// DOC-STATE-1: the place to show now, if the model has one (asked once; nil afterwards).
    var takePlace: @MainActor () -> DocumentViewState? = { nil }
    /// The window's writing tools (Format menu, status bar, Go to Line). The editor attaches its text view to them.
    var tools: EditorTools?
    /// R4-UI-1: the font size from Settings (a bad saved value gives the default). Read here so a change redraws the editor.
    @AppStorage(EditorPreferences.fontSizeKey) private var savedFontSize = EditorPreferences.defaultFontSize
    /// R4-UI-1: wrap long lines (default on). Off shows a horizontal scroll bar instead.
    @AppStorage(EditorPreferences.wrapKey) private var wrapLines = EditorPreferences.defaultWrap
    private var fontSize: CGFloat { CGFloat(EditorPreferences.clamp(savedFontSize.isFinite ? savedFontSize : EditorPreferences.defaultFontSize,
                                                                   to: EditorPreferences.fontSizeRange)) }

    /// R5-07: View > Highlight Current Line (default on).
    @AppStorage(SourceTextView.highlightLineKey) private var highlightLine = true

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
        textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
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
        Self.applyAutomaticTextChangePolicy(to: textView, guarded: false)
        // Writing Tools and inline prediction can change text on their own: off for source (TEXTSUBST-001 / M1-33).
        textView.writingToolsBehavior = .none
        textView.inlinePredictionType = .no
        textView.setAccessibilityLabel("Document text")
        textView.onTextChangeChoice = { [weak coordinator = context.coordinator, weak textView] in
            MainActor.assumeIsolated { if let textView { coordinator?.refreshTextChangePolicy(of: textView) } }
        }
        textView.onCommit = { [weak coordinator = context.coordinator, weak textView] in
            MainActor.assumeIsolated {
                if let textView, coordinator?.syncFromView(textView) == false { coordinator?.reapplyLastStyle() }
            }
        }
        structure.onResult = { [weak coordinator = context.coordinator] document, snapshot in
            coordinator?.applyStructure(document, for: snapshot)
        }
        registerCommit { [weak textView] in textView?.unmarkText() }
        registerComposing { [weak textView] in textView?.hasMarkedText() ?? false }
        registerReveal { [weak textView] offset in
            guard let textView else { return }
            let length = (textView.string as NSString).length
            let range = NSRange(location: min(max(offset, 0), length), length: 0)
            textView.window?.makeFirstResponder(textView)
            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }
        registerPlace { [weak textView] in
            guard let textView, let scroll = textView.enclosingScrollView else { return nil }
            return DocumentViewState(caret: textView.selectedRange().location,
                                     scrollY: Double(scroll.contentView.bounds.origin.y))
        }
        context.coordinator.observeTextKitSwitch(of: textView)
        context.coordinator.observeUndoAndRedo(of: textView)
        tools?.attach(textView)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = textView
        // ZOOM-1: View > Zoom In/Out set the magnification; the saved choice is applied here, 50% to 300%.
        scroll.allowsMagnification = true
        scroll.minMagnification = EditorZoom.minimum
        scroll.maxMagnification = EditorZoom.maximum
        scroll.magnification = EditorZoom.saved()
        context.coordinator.textView = textView
        context.coordinator.load(text, into: textView)
        return scroll
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        coordinator.stopObservingUndoAndRedo()
        if let view = scroll.documentView as? SourceTextView { coordinator.parent.tools?.detach(view) }
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.highlightsCurrentLine = highlightLine
        Self.applyWrap(wrapLines, to: textView, in: scroll)
        if textView.font?.pointSize != fontSize {
            textView.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        if text != context.coordinator.lastSyncedText { context.coordinator.load(text, into: textView) }
        if let place = takePlace() { Self.show(place, in: textView, of: scroll) }
    }

    /// R4-UI-1: wrapping on follows the view width; off lets lines run on and shows the horizontal scroll bar. Changes no text.
    static func applyWrap(_ wrap: Bool, to textView: NSTextView, in scroll: NSScrollView) {
        guard let container = textView.textContainer, container.widthTracksTextView != wrap else { return }
        scroll.hasHorizontalScroller = !wrap
        textView.isHorizontallyResizable = !wrap
        textView.autoresizingMask = wrap ? [.width] : []
        container.widthTracksTextView = wrap
        container.containerSize = NSSize(width: wrap ? max(scroll.contentSize.width, 1) : CGFloat.greatestFiniteMagnitude,
                                         height: CGFloat.greatestFiniteMagnitude)
        if wrap { textView.setFrameSize(NSSize(width: scroll.contentSize.width, height: textView.frame.height)) }
        textView.needsLayout = true
    }

    /// DOC-STATE-1: puts the caret and the scroll place back (the place is only a hint: both are clamped).
    static func show(_ place: DocumentViewState, in textView: NSTextView, of scroll: NSScrollView) {
        let place = place.clamped(to: textView.string as NSString)
        textView.setSelectedRange(NSRange(location: place.caret, length: 0))
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: place.scrollY))
        scroll.reflectScrolledClipView(clip)
    }

    /// TEXTSUBST-001 / M1-33: each automatic change follows the user's choice, except where `guarded` (the caret is in
    /// front matter, code, a link destination and so on): there it is off. Link and data detection, completion and
    /// smart insert and delete stay off always: they change bytes the user did not type.
    static func applyAutomaticTextChangePolicy(to textView: NSTextView, guarded: Bool,
                                               defaults: UserDefaults = .standard) {
        func on(_ kind: TextChangePreferences.Kind) -> Bool { !guarded && TextChangePreferences.isOn(kind, in: defaults) }
        textView.isAutomaticQuoteSubstitutionEnabled = on(.quotes)
        textView.isAutomaticDashSubstitutionEnabled = on(.dashes)
        textView.isAutomaticTextReplacementEnabled = on(.replacement)
        textView.isAutomaticSpellingCorrectionEnabled = on(.spelling)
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

        /// Switches the automatic changes for the caret's place. Not while an input method composes.
        func refreshTextChangePolicy(of textView: SourceTextView) {
            guard !textView.hasMarkedText() else { return }
            let anyOn = TextChangePreferences.Kind.allCases.contains { TextChangePreferences.isOn($0, in: textView.defaults) }
            let text: NSString = textView.textStorage?.mutableString ?? textView.string as NSString
            let guarded = anyOn && AutomaticTextGuard.isGuarded(text, caret: textView.selectedRange().location)
            EditorTextView.applyAutomaticTextChangePolicy(to: textView, guarded: guarded, defaults: textView.defaults)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? SourceTextView else { return }
            refreshTextChangePolicy(of: textView)
            parent.tools?.refresh()   // status bar: line, column, selection counts
        }

        func observeTextKitSwitch(of textView: NSTextView) {
            // The observer goes away with the text view it watches.
            _ = NotificationCenter.default.addObserver(
                forName: NSTextView.willSwitchToNSLayoutManagerNotification, object: textView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.textKit1SwitchSeen = true }
            }
        }

        private var undoObservers: [NSObjectProtocol] = []

        /// macOS 27 does not post the "text did change" notification (so `textDidChange` is never called) when undo or redo
        /// changes the text, so the model kept the text from before the undo and autosave would have written the wrong
        /// text (found on the Mac runner, CI-SELFHOSTED-003). The undo manager posts its own "did undo/redo" note after the
        /// change; the copy to the model is then done from there. `syncFromView` does nothing if the text is already
        /// copied, so on a system that posts both, the second call is a no-op.
        func observeUndoAndRedo(of textView: NSTextView) {
            let center = NotificationCenter.default
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                undoObservers.append(center.addObserver(forName: name, object: nil, queue: nil) { [weak self, weak textView] note in
                    // Undo and redo run on the main thread, and the note is sent from there (no queue: the copy must be done
                    // before `undo()` returns). Any other thread is ignored, so `assumeIsolated` can never trap.
                    guard Thread.isMainThread else { return }
                    let sender = (note.object as AnyObject?).map(ObjectIdentifier.init)
                    MainActor.assumeIsolated {
                        guard let self, let textView, let sender, let manager = textView.undoManager,
                              sender == ObjectIdentifier(manager) else { return }
                        self.syncFromView(textView)
                    }
                })
            }
        }

        func stopObservingUndoAndRedo() {
            for token in undoObservers { NotificationCenter.default.removeObserver(token) }
            undoObservers.removeAll()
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
            // L15: remember where the user was reading; keep it when the text above that place did not change.
            let scrollView = textView.enclosingScrollView
            let oldOrigin = scrollView?.contentView.bounds.origin
            let oldText = textView.string
            let topOffset = scrollView.map {
                textView.characterIndexForInsertion(at: NSPoint(x: 0, y: $0.contentView.bounds.minY))
            } ?? 0
            textView.string = text
            lastStyled = nil
            textView.lineBreak = LineBreakStyle.detect(in: text)
            let length = (text as NSString).length
            let location = min(caret.location, length)
            textView.setSelectedRange(NSRange(location: location, length: min(caret.length, length - location)))
            if let scrollView, let oldOrigin, ReloadPosition.keepsScroll(old: oldText, new: text, topOffset: topOffset) {
                textView.layoutSubtreeIfNeeded()
                let maxY = max(0, textView.frame.height - scrollView.contentView.bounds.height)
                scrollView.contentView.scroll(to: NSPoint(x: oldOrigin.x, y: min(oldOrigin.y, maxY)))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            textView.undoManager?.removeAllActions()
            refreshTextChangePolicy(of: textView)
            lastSyncedText = text
            parent.structure.textChanged(text)
            parent.tools?.refresh()
            parent.onLoaded?()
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
            parent.tools?.refresh()
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            syncFromView(textView)
        }
    }
}
