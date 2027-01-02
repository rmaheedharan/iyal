// FR-DOC-002, AC-DOC-002, AC-DOC-009: writing tools around the source editor.
//   - Format menu: Bold, Italic, Strikethrough, Code, Link, Heading 1 to 3, Body Text, lists and quote
//     (`MarkdownFormatter` makes the edit; the editor applies it as an ordinary typed change with its own undo step).
//   - Status bar at the bottom of the editor: line and column, words and characters (`DocumentStatistics`).
//   - Edit > Go to Line... (Cmd+L).
// Nothing here writes a file. The status bar choice is an app setting (UserDefaults), never kept in the workspace.
import AppKit
import SwiftUI

/// One per window. The editor attaches its text view; the menu commands, the status bar and Go to Line use it.
@MainActor
@Observable
final class EditorTools {
    /// The app setting that shows or hides the status bar.
    nonisolated static let statusBarKey = "IYAL.showEditorStatusBar"

    @ObservationIgnored private(set) weak var textView: SourceTextView?
    /// True while an editor is attached (a Markdown file is open).
    private(set) var hasEditor = false

    /// GIT-GUTTER-2: gives the ruler beside the text what to draw; the ruler is made on first use and hidden when empty.
    func showChangeBars(regions: [ChangeGutter.Region], lineStarts: [Int]) {
        guard let scroll = textView?.enclosingScrollView else { return }
        if let ruler = scroll.verticalRulerView as? ChangeBarRuler {
            ruler.show(regions: regions, lineStarts: lineStarts)
        } else if !regions.isEmpty {
            let ruler = ChangeBarRuler(scrollView: scroll)
            scroll.verticalRulerView = ruler
            scroll.hasVerticalRuler = true
            ruler.show(regions: regions, lineStarts: lineStarts)
        }
        scroll.rulersVisible = !regions.isEmpty && ChangeGutter.isShown()
    }
    /// Go to Line sheet.
    var goToLineShown = false

    // Status bar values. Nil until the first count has finished.
    private(set) var line = 1
    private(set) var column = 1
    private(set) var statistics: DocumentStatistics?
    /// Words in the selection, when something is selected.
    private(set) var selectedWords: Int?
    private(set) var selectedCharacters: Int?
    private(set) var reading: ReadingTime?
    private(set) var selectedReading: ReadingTime?

    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    /// How long the status bar waits after the last change before it counts again.
    @ObservationIgnored var delay: Duration = .milliseconds(150)

    /// ZOOM-1: the percent shown in the status bar for a moment after a change; nil when not changing.
    private(set) var zoomPercentShown: Int?
    @ObservationIgnored private var zoomHide: Task<Void, Never>?

    /// The current zoom of the attached editor (1 = actual size).
    var zoom: Double { Double(textView?.enclosingScrollView?.magnification ?? CGFloat(EditorZoom.actualSize)) }

    func zoomIn() { setZoom(EditorZoom.zoomedIn(from: zoom)) }
    func zoomOut() { setZoom(EditorZoom.zoomedOut(from: zoom)) }
    func zoomReset() { setZoom(EditorZoom.actualSize) }

    /// Posted after the user changes the zoom in one window; the other windows follow (ZOOM-1 follow-up).
    nonisolated static let zoomChangedNote = Notification.Name("IYAL.editorZoomChanged")

    @ObservationIgnored private var zoomObserver: ZoomObserver?

    private func setZoom(_ value: Double) {
        guard let scroll = textView?.enclosingScrollView else { return }
        let z = EditorZoom.clamped(value)
        scroll.magnification = z
        zoomChanged(to: z)
    }

    /// The user's own change (menu or pinch): keep it, show the percent, tell the other windows.
    fileprivate func zoomChanged(to value: Double) {
        let z = EditorZoom.clamped(value)
        EditorZoom.save(z)
        showZoomPercent(z)
        NotificationCenter.default.post(name: Self.zoomChangedNote, object: self)
    }

    private func showZoomPercent(_ z: Double) {
        zoomPercentShown = EditorZoom.percent(z)
        zoomHide?.cancel()
        zoomHide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.zoomPercentShown = nil }
        }
    }

    /// A pinch ended in this window.
    fileprivate func pinchEnded(on scroll: NSScrollView) {
        guard scroll === textView?.enclosingScrollView else { return }
        zoomChanged(to: Double(scroll.magnification))
    }

    /// Another window changed the zoom: take the saved value.
    fileprivate func followSavedZoom(from other: AnyObject?) {
        guard other !== self, let scroll = textView?.enclosingScrollView else { return }
        let z = EditorZoom.saved()
        scroll.magnification = z
        showZoomPercent(z)
    }

    /// Receives the pinch-end and zoom-changed notifications on the main thread (selector based, so no value crosses an actor line).
    @MainActor
    private final class ZoomObserver: NSObject {
        weak var tools: EditorTools?
        init(_ tools: EditorTools) {
            self.tools = tools
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(pinchEnded(_:)),
                                                   name: NSScrollView.didEndLiveMagnifyNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(zoomChanged(_:)),
                                                   name: EditorTools.zoomChangedNote, object: nil)
        }

        @objc func pinchEnded(_ note: Notification) {
            guard let scroll = note.object as? NSScrollView else { return }
            tools?.pinchEnded(on: scroll)
        }

        @objc func zoomChanged(_ note: Notification) { tools?.followSavedZoom(from: note.object as AnyObject?) }
    }

    func attach(_ view: SourceTextView) {
        textView = view
        hasEditor = true
        if let scroll = view.enclosingScrollView { scroll.magnification = EditorZoom.saved() }
        if zoomObserver == nil { zoomObserver = ZoomObserver(self) }
        refresh()
    }

    func detach(_ view: SourceTextView) {
        guard textView === view else { return }
        pending?.cancel()
        textView = nil
        hasEditor = false
        statistics = nil
        selectedWords = nil
        selectedCharacters = nil
        selectedReading = nil
        line = 1
        column = 1
    }

    // MARK: Commands

    /// Applies a Format command to the editor. Returns false when it did nothing (and the editor beeped).
    @discardableResult
    func apply(_ format: MarkdownFormat) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.apply(format)
    }

    /// Puts a Markdown block (code, Mermaid, table, rule) at the caret. Returns false when it did nothing.
    @discardableResult
    func insert(_ block: MarkdownInsert) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insert(block)
    }

    /// Moves, duplicates or deletes the lines of the selection. Returns false when it did nothing.
    @discardableResult
    func perform(_ command: LineCommand) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.perform(command)
    }

    /// Checks or clears the task boxes of the list items in the selection.
    @discardableResult
    func toggleTasks() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.toggleTasks()
    }

    /// PREVIEW-12: the preview's task box number `index` was clicked.
    @discardableResult
    func toggleTaskBox(index: Int, expectedText: String) -> Bool {
        guard let textView else { return false }
        return textView.toggleTaskBox(index: index, expectedText: expectedText)
    }

    /// Lines up the columns of the table at the caret.
    @discardableResult
    func alignTable() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.alignTable()
    }

    /// Puts an empty row under the table row at the caret.
    @discardableResult
    func insertTableRow() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertTableRow()
    }

    /// Adds, deletes or sorts the table column at the caret.
    @discardableResult
    func editTableColumn(_ command: TableColumnCommand) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.editTableColumn(command)
    }

    /// Deletes the table row at the caret (not the header or delimiter row).
    @discardableResult
    func deleteTableRow() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.deleteTableRow()
    }

    /// Makes a GitHub alert (`> [!KIND]`) of the selected lines, or changes the kind of the alert at the caret.
    @discardableResult
    func insertCallout(kind: String) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertCallout(kind: kind)
    }

    /// Changes the case of the selected text.
    @discardableResult
    func transformSelection(_ transform: TextTransformer.Transform) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.transformSelection(transform)
    }

    /// Puts a list of links to the headings at the caret (one undo step). Beeps when there are no headings of level 2 to 4.
    @discardableResult
    func insertTableOfContents() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertTableOfContents()
    }

    /// Edit > Copy Table of Contents: a Markdown list of the headings (levels 2 to 4) with links, as plain text on the pasteboard (R4-UI-3).
    /// The document is not changed. No headings in range copies nothing.
    @discardableResult
    func copyTableOfContents() -> Bool {
        guard let textView else { return false }
        let toc = TableOfContentsBuilder.build(from: textView.string)
        guard !toc.isEmpty else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(toc, forType: .string)
        return true
    }

    /// Edit > Copy as HTML: the selected Markdown goes on the pasteboard as an HTML fragment, with the Markdown itself as plain text
    /// (R4-UI-4). With nothing selected the whole file is copied. A text that cannot be converted (empty or over the size limit) copies nothing and the pasteboard is left as it was.
    @discardableResult
    func copySelectionAsHTML() -> Bool {
        guard let textView else { return false }
        let text = textView.string as NSString
        // R5-05: with nothing selected the whole file is copied.
        var range = textView.selectedRange()
        if range.length == 0 { range = NSRange(location: 0, length: text.length) }
        guard NSMaxRange(range) <= text.length else { return false }
        let markdown = text.substring(with: range)
        guard let html = CopyAsHTML.fragment(from: markdown) else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(html, forType: .html)
        board.setString(markdown, forType: .string)
        return true
    }

    /// Puts today's date (or date and time) at the caret as plain text.
    @discardableResult
    func insertDate(style: DateInserter.Style) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertDate(style: style)
    }

    /// Puts the selected lines between two `$$` lines (or takes the marks away again).
    @discardableResult
    func insertMathBlock() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertMathBlock()
    }

    /// Wraps the selected lines in a collapsible `<details>` block and selects its title.
    @discardableResult
    func insertDetails() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertDetails()
    }

    /// Puts a footnote reference at the caret and its definition at the end of the text.
    @discardableResult
    func insertFootnote() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.insertFootnote()
    }

    /// Turns the selected tab or comma separated lines into a Markdown table.
    @discardableResult
    func convertSelectionToTable() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.convertSelectionToTable()
    }

    /// Turns straight quotes into curly quotes and a double hyphen into an en dash on the selected lines. Only on request.
    @discardableResult
    func convertQuotes() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.convertQuotes()
    }

    /// Changes the links in the selection (or the whole document) between inline and reference style.
    @discardableResult
    func convertLinkStyle(toReference: Bool) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.convertLinkStyle(toReference: toReference)
    }

    /// Copies the table at the caret as CSV or TSV.
    @discardableResult
    func copyTable(as format: TableExportFormat) -> Bool {
        guard let textView else { return false }
        return textView.copyTable(as: format)
    }

    /// Counts the clean-ups of Tidy Document and asks before it changes anything.
    @discardableResult
    func tidyDocument() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.tidyDocument()
    }

    /// Pastes the HTML on the pasteboard as Markdown (or the plain text when there is no HTML).
    @discardableResult
    func pasteAsMarkdown() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.pasteAsMarkdown()
    }

    /// Takes bold, italic, strikethrough and code marks and link addresses out of the selected lines.
    @discardableResult
    func clearFormatting() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.clearFormatting()
    }

    /// Moves the heading lines in the selection one level up (`promote`) or down.
    @discardableResult
    func shiftHeadings(promote: Bool) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.shiftHeadings(promote: promote)
    }

    /// Breaks the plain paragraphs in the selection (or at the caret) at 80 columns, or joins their lines.
    @discardableResult
    func reflowParagraphs(join: Bool) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.reflowParagraphs(join: join)
    }

    /// Turns the list items in the selection into bullets, numbers or tasks, or fixes their numbers.
    @discardableResult
    func convertList(_ conversion: ListConversion) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.convertList(conversion)
    }

    /// Grows the selection one step (word, sentence, line, paragraph, section, document), or takes one step back.
    @discardableResult
    func expandSelection(grow: Bool) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.expandSelection(grow: grow)
    }

    /// Wraps the selected lines in HTML comments, or takes the comment marks away.
    @discardableResult
    func toggleComment() -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        return textView.toggleComment()
    }

    /// Indents or outdents the list items in the selection. Returns false when no list item was changed.
    @discardableResult
    func indent(outdent: Bool) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        if textView.indentList(outdent: outdent) { return true }
        NSSound.beep()
        return false
    }

    /// Moves the caret to the next or previous heading. Returns false when there is none that way.
    @discardableResult
    func goToHeading(next: Bool) -> Bool {
        guard let textView,
              let offset = SmartTyping.heading(next: next, from: textView.selectedRange().location, in: textView.string) else {
            NSSound.beep()
            return false
        }
        textView.moveCaret(to: offset)
        return true
    }

    /// Moves the caret to `line` (and `column`) and shows it. Returns false when the text has no such line.
    @discardableResult
    func goTo(line: Int, column: Int = 1) -> Bool {
        guard let textView, let offset = LineLocator.offset(line: line, column: column, in: textView.string as NSString) else {
            return false
        }
        textView.moveCaret(to: offset)
        return true
    }

    /// Go to Line with what the user typed (R3-UI-1): moves the caret and returns nil, or returns the message to show.
    func goTo(entry: String) -> String? {
        guard let textView else { return GoToLine.hint }
        switch GoToLine.resolve(entry, in: textView.string as NSString, currentLine: max(line, 1)) {
        case .caret(let range):
            textView.moveCaret(to: range.location)
            return nil
        case .refused(let message):
            return message
        }
    }

    /// The size in bytes of the selected text, nil when nothing is selected (the Assistant panel shows what it would send).
    var selectionBytes: Int? {
        _ = selectedCharacters  // read so a change of selection redraws the view that asks
        guard let view = textView else { return nil }
        let range = view.selectedRange()
        guard range.length > 0, NSMaxRange(range) <= (view.string as NSString).length else { return nil }
        return (view.string as NSString).substring(with: range).utf8.count
    }


    /// The number of lines now in the editor (what Go to Line accepts at most).
    var lineCount: Int { DocumentStatistics.lineCount(textView?.string ?? "") }

    // MARK: Status bar

    /// Called by the editor after its text or selection changed. Counting waits `delay` and runs off the main thread;
    /// an older answer that arrives late is dropped (newest wins). Nothing is counted while the bar is hidden.
    func refresh() {
        guard UserDefaults.standard.object(forKey: Self.statusBarKey) as? Bool ?? true, textView != nil else { return }
        generation += 1
        let mine = generation
        pending?.cancel()
        let delay = self.delay
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, mine == self.generation, let view = self.textView else { return }
            let text = view.string
            let selection = view.selectedRange()
            let work = Task.detached(priority: .utility) { Self.measure(text, selection: selection) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled, mine == self.generation else { return }
            self.line = result.line
            self.column = result.column
            self.statistics = result.statistics
            self.selectedWords = result.selectedWords
            self.selectedCharacters = result.selectedCharacters
            self.reading = result.reading
            self.selectedReading = result.selectedReading
        }
    }

    struct Measurement: Equatable, Sendable {
        var line = 1
        var column = 1
        var statistics: DocumentStatistics?
        var selectedWords: Int?
        var selectedCharacters: Int?
        /// R7-05: reading time of the document, and of the selection when there is one (shown as a tooltip on the counts).
        var reading: ReadingTime?
        var selectedReading: ReadingTime?
    }

    /// Selections longer than this are not counted word by word.
    nonisolated static let maxSelectionUnits = 1_000_000

    nonisolated static func measure(_ text: String, selection: NSRange) -> Measurement {
        var result = Measurement()
        let ns = text as NSString
        let place = LineLocator.position(of: selection.location, in: ns)
        result.line = place.line
        result.column = place.column
        result.statistics = DocumentStatistics.count(text)
        result.reading = ReadingTime.measure(text)
        if selection.length > 0, selection.length <= maxSelectionUnits,
           selection.location + selection.length <= ns.length {
            let selected = ns.substring(with: selection)
            result.selectedWords = DocumentStatistics.wordCount(selected)
            result.selectedCharacters = selected.count
            result.selectedReading = ReadingTime.measure(selected)
        }
        return result
    }

    var positionText: String { "Line \(line), Column \(column)" }

    /// The tooltip of the counts: reading time, sentences and paragraphs of the prose (front matter and fenced code left out).
    var readingHelp: String {
        func describe(_ r: ReadingTime) -> String {
            "\(r.summary). \(r.sentences.formatted()) sentences, \(r.paragraphs.formatted()) paragraphs."
        }
        var parts: [String] = []
        if let selectedReading { parts.append("Selection: " + describe(selectedReading)) }
        if let reading { parts.append((selectedReading == nil ? "" : "Document: ") + describe(reading)) }
        return parts.joined(separator: "\n")
    }

    var countsText: String {
        guard let statistics else { return "" }
        let words = statistics.words == 1 ? "1 word" : "\(statistics.words.formatted()) words"
        let characters = statistics.characters == 1 ? "1 character" : "\(statistics.characters.formatted()) characters"
        if let selectedWords, let selectedCharacters {
            return "\(selectedWords.formatted()) of \(words) selected, \(selectedCharacters.formatted()) of \(characters)"
        }
        return "\(words), \(characters)"
    }
}

extension FocusedValues {
    @Entry var editorTools: EditorTools?
}

/// The bar under the editor. The position is a button: it opens Go to Line.
struct EditorStatusBar: View {
    let tools: EditorTools
    /// STATUS-ENC: encoding and line ending of the open file, for example "UTF-8, LF".
    var format: String?

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Button { tools.goToLineShown = true } label: { Text(tools.positionText) }
                    .buttonStyle(.plain)
                    .help("Go to Line\u{2026} (\u{2318}L)")
                    .accessibilityLabel("\(tools.positionText). Go to line")
                Spacer()
                if let format {
                    Text(format)
                        .accessibilityLabel("File format: \(AccessibilityText.fileFormat(format))")
                }
                if let percent = tools.zoomPercentShown {
                    Text("\(percent)%")
                        .accessibilityLabel("Zoom \(percent) percent")
                }
                Text(tools.countsText)
                    .help(tools.readingHelp)
                    .accessibilityLabel(tools.countsText)
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Document status")
        }
    }
}

/// Edit > Go to Line... Accepts `12` or `12:5` (line, then column).
struct GoToLineView: View {
    let tools: EditorTools
    @State private var entry = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Go to Line").font(.headline)
            TextField("Line, line:column or +3", text: $entry)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(go)
                .accessibilityLabel("Line number")
            if let problem {
                Text(problem).font(.callout).foregroundStyle(.red).accessibilityLabel("Problem: \(problem)")
            } else {
                Text("This document has \(tools.lineCount.formatted()) lines.").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { tools.goToLineShown = false }.keyboardShortcut(.cancelAction)
                Button("Go", action: go).keyboardShortcut(.defaultAction).disabled(entry.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { focused = true }
        .onChange(of: entry) { _, _ in problem = nil }
    }

    private func go() {
        if let message = tools.goTo(entry: entry) {
            problem = message
        } else {
            tools.goToLineShown = false
        }
    }
}

/// Format menu, View > Status Bar and Edit > Go to Line. They act on the focused window's editor.
struct EditorCommands: Commands {
    @FocusedValue(\.editorTools) private var tools
    @FocusedValue(\.workspaceModel) private var model
    @AppStorage(EditorTools.statusBarKey) private var showStatusBar = true
    @AppStorage(ChangeGutter.showKey) private var showChangeBars = true
    @AppStorage(SourceTextView.highlightLineKey) private var highlightLine = true
    @AppStorage(EditorPreferences.wrapKey) private var wrapLines = EditorPreferences.defaultWrap

    private var enabled: Bool { tools?.hasEditor == true && model?.selectionIsMarkdown == true }

    var body: some Commands {
        CommandMenu("Format") {
            Button("Bold") { tools?.apply(.bold) }.keyboardShortcut("b", modifiers: .command).disabled(!enabled)
            Button("Italic") { tools?.apply(.italic) }.keyboardShortcut("i", modifiers: .command).disabled(!enabled)
            Button("Strikethrough") { tools?.apply(.strikethrough) }
                .keyboardShortcut("x", modifiers: [.command, .shift]).disabled(!enabled)
            Button("Code") { tools?.apply(.code) }.keyboardShortcut("e", modifiers: [.command, .option]).disabled(!enabled)
            Button("Link") { tools?.apply(.link) }.keyboardShortcut("k", modifiers: [.command, .shift]).disabled(!enabled)
            Divider()
            Button("Heading 1") { tools?.apply(.heading(1)) }.keyboardShortcut("1", modifiers: [.command, .option]).disabled(!enabled)
            Button("Heading 2") { tools?.apply(.heading(2)) }.keyboardShortcut("2", modifiers: [.command, .option]).disabled(!enabled)
            Button("Heading 3") { tools?.apply(.heading(3)) }.keyboardShortcut("3", modifiers: [.command, .option]).disabled(!enabled)
            Button("Body Text") { tools?.apply(.bodyText) }.keyboardShortcut("0", modifiers: [.command, .option]).disabled(!enabled)
            Menu("Lists") {
                Button("Bulleted List") { tools?.convertList(.bullets) }.disabled(!enabled)
                Button("Numbered List") { tools?.convertList(.numbers) }.disabled(!enabled)
                Button("Task List") { tools?.convertList(.tasks) }.disabled(!enabled)
                Button("Renumber List") { tools?.convertList(.renumber) }.disabled(!enabled)
            }
            Button("Promote Heading") { tools?.shiftHeadings(promote: true) }
                .keyboardShortcut(.leftArrow, modifiers: [.control, .command]).disabled(!enabled)
            Button("Demote Heading") { tools?.shiftHeadings(promote: false) }
                .keyboardShortcut(.rightArrow, modifiers: [.control, .command]).disabled(!enabled)
            Button("Clear Formatting") { tools?.clearFormatting() }
                .keyboardShortcut("\\", modifiers: [.control, .command]).disabled(!enabled)
            Button("Convert Quotes") { tools?.convertQuotes() }.disabled(!enabled)
            Divider()
            Button("Bulleted List") { tools?.apply(.bulletList) }.disabled(!enabled)
            Button("Numbered List") { tools?.apply(.numberedList) }.disabled(!enabled)
            Button("Quote") { tools?.apply(.quote) }.disabled(!enabled)
            Button("Toggle Task") { tools?.toggleTasks() }
                .keyboardShortcut("x", modifiers: [.command, .option]).disabled(!enabled)
            Divider()
            Menu("Transformations") {
                Button("Make Upper Case") { tools?.transformSelection(.upperCase) }.disabled(!enabled)
                Button("Make Lower Case") { tools?.transformSelection(.lowerCase) }.disabled(!enabled)
                Button("Capitalize Words") { tools?.transformSelection(.capitalizeWords) }.disabled(!enabled)
            }
            Menu("Lines") {
                Button("Move Line Up") { tools?.perform(.moveUp) }
            Button("Paste as Markdown") { tools?.pasteAsMarkdown() }.disabled(!enabled)
            Button("Tidy Document\u{2026}") { tools?.tidyDocument() }.disabled(!enabled)
            Button("Copy Table as CSV") { tools?.copyTable(as: .csv) }.disabled(!enabled)
            Button("Copy Table as TSV") { tools?.copyTable(as: .tsv) }.disabled(!enabled)
            Button("Inline Links to Reference Style") { tools?.convertLinkStyle(toReference: true) }.disabled(!enabled)
            Button("Reference Links to Inline Style") { tools?.convertLinkStyle(toReference: false) }.disabled(!enabled)
                    .keyboardShortcut(.upArrow, modifiers: [.control, .command]).disabled(!enabled)
                Button("Move Line Down") { tools?.perform(.moveDown) }
                    .keyboardShortcut(.downArrow, modifiers: [.control, .command]).disabled(!enabled)
                Button("Duplicate Line") { tools?.perform(.duplicate) }
                    .keyboardShortcut("d", modifiers: [.command, .shift]).disabled(!enabled)
                Button("Sort Lines") { tools?.perform(.sort) }.disabled(!enabled)
                Button("Sort Lines Descending") { tools?.perform(.sortDescending) }.disabled(!enabled)
                Button("Trim Trailing Spaces") { tools?.perform(.trimTrailingSpaces) }.disabled(!enabled)
                Button("Reverse Lines") { tools?.perform(.reverse) }.disabled(!enabled)
                Button("Remove Duplicate Lines") { tools?.perform(.removeDuplicates) }.disabled(!enabled)
                Button("Join Lines") { tools?.perform(.join) }
                    .keyboardShortcut("j", modifiers: .control).disabled(!enabled)
                Button("Delete Line") { tools?.perform(.delete) }
                    .keyboardShortcut("k", modifiers: [.control, .shift]).disabled(!enabled)
            }
            // R5-07: a soft band behind the caret line; an app setting, drawn only.
            Toggle("Highlight Current Line", isOn: $highlightLine).disabled(!enabled)
            Divider()
            Button("Increase List Indent") { tools?.indent(outdent: false) }
                .keyboardShortcut("]", modifiers: .command).disabled(!enabled)
            Button("Decrease List Indent") { tools?.indent(outdent: true) }
                .keyboardShortcut("[", modifiers: .command).disabled(!enabled)
        }
        CommandMenu("Insert") {
            Button("Code Block") { tools?.insert(.codeBlock) }.disabled(!enabled)
            Button("Mermaid Diagram") { tools?.insert(.mermaid) }.disabled(!enabled)
            Button("Table") { tools?.insert(.table) }.disabled(!enabled)
            Button("Convert Selection to Table") { tools?.convertSelectionToTable() }.disabled(!enabled)
            Button("Table Row Below") { tools?.insertTableRow() }
                .keyboardShortcut(.return, modifiers: [.option, .command]).disabled(!enabled)
            Button("Delete Table Row") { tools?.deleteTableRow() }
                .keyboardShortcut(.delete, modifiers: [.option, .command]).disabled(!enabled)
            Button("Table Column Right") { tools?.editTableColumn(.insert) }.disabled(!enabled)
            Button("Delete Table Column") { tools?.editTableColumn(.delete) }.disabled(!enabled)
            Button("Sort Table by Column, A to Z") { tools?.editTableColumn(.sortAscending) }.disabled(!enabled)
            Button("Sort Table by Column, Z to A") { tools?.editTableColumn(.sortDescending) }.disabled(!enabled)
            Button("Align Table") { tools?.alignTable() }
                .keyboardShortcut("a", modifiers: [.control, .option, .command]).disabled(!enabled)
            Button("Horizontal Rule") { tools?.insert(.rule) }.disabled(!enabled)
            Button("Footnote") { tools?.insertFootnote() }.disabled(!enabled)
            Button("Collapsible Section") { tools?.insertDetails() }.disabled(!enabled)
            Button("Math Block") { tools?.insertMathBlock() }.disabled(!enabled)
            Button("Table of Contents") { tools?.insertTableOfContents() }.disabled(!enabled)
            Button("Date") { tools?.insertDate(style: .date) }.disabled(!enabled)
            Button("Date and Time") { tools?.insertDate(style: .dateTime) }.disabled(!enabled)
            Menu("Callout") {
                ForEach(CalloutInserter.kinds, id: \.self) { kind in
                    Button(kind.capitalized) { tools?.insertCallout(kind: kind) }.disabled(!enabled)
                }
            }
            Button(showChangeBars ? "Hide Change Bars" : "Show Change Bars") { showChangeBars.toggle() }
                .disabled(!enabled)
        }
        CommandGroup(after: .textEditing) {
            Button("Next Heading") { tools?.goToHeading(next: true) }
                .keyboardShortcut(.downArrow, modifiers: [.option, .command]).disabled(!enabled)
            Button("Previous Heading") { tools?.goToHeading(next: false) }
                .keyboardShortcut(.upArrow, modifiers: [.option, .command]).disabled(!enabled)
            Button("Hard Wrap Paragraphs") { tools?.reflowParagraphs(join: false) }.disabled(!enabled)
            Button("Join Paragraph Lines") { tools?.reflowParagraphs(join: true) }.disabled(!enabled)
            Button("Toggle Comment") { tools?.toggleComment() }
                .keyboardShortcut("/", modifiers: .command).disabled(!enabled)
            Button("Expand Selection") { tools?.expandSelection(grow: true) }
                .keyboardShortcut(.upArrow, modifiers: [.control, .option]).disabled(!enabled)
            Button("Shrink Selection") { tools?.expandSelection(grow: false) }
                .keyboardShortcut(.downArrow, modifiers: [.control, .option]).disabled(!enabled)
            Button("Go to Line\u{2026}") { tools?.goToLineShown = true }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(!enabled)
        }
        CommandGroup(after: .toolbar) {
            Button(showStatusBar ? "Hide Status Bar" : "Show Status Bar") {
                showStatusBar.toggle()
                tools?.refresh()
            }
            // R5-02 (FR-DOC-002, AC-DOC-005): the same app setting as Settings > Wrap long lines; the file is not touched.
            // No shortcut: Opt+Cmd+W is the system's Close All (Vignesh, PR 262).
            Toggle("Wrap Lines", isOn: $wrapLines)
                .disabled(!enabled)
            Divider()
            // ZOOM-1: the editor text only; the choice is an app preference.
            Button("Zoom In") { tools?.zoomIn() }.keyboardShortcut("=", modifiers: .command).disabled(!enabled)
            Button("Zoom Out") { tools?.zoomOut() }.keyboardShortcut("-", modifiers: .command).disabled(!enabled)
            Button("Actual Size") { tools?.zoomReset() }.keyboardShortcut("0", modifiers: .command).disabled(!enabled)
        }
    }
}
