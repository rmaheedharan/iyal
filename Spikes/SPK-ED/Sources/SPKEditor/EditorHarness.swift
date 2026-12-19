import AppKit

/// A plain-text Markdown source editor on TextKit 2 (NSTextView + NSTextLayoutManager), in a real window,
/// set up the way the product editor would be: no rich text, no automatic text changes, one undo manager.
///
/// The harness never touches `NSTextView.layoutManager`: reading it makes AppKit switch the view to
/// TextKit 1 for good. The switch is detected through `willSwitchToNSLayoutManagerNotification`.
@MainActor
public final class EditorHarness: NSObject, NSTextViewDelegate {
    public let window: NSWindow
    public let scrollView: NSScrollView
    public let textView: NSTextView
    public let undo = UndoManager()
    public private(set) var fellBackToTextKit1 = false

    /// Change notifications seen, split by whether marked (provisional IME) text was present.
    public private(set) var changesWhileMarked = 0
    public private(set) var changesCommitted = 0
    /// Text storage edits seen (NSTextStorage.didProcessEditingNotification), split the same way. A hook at this
    /// level sees provisional input-method text unless it checks `hasMarkedText()` itself.
    public private(set) var storageEditsWhileMarked = 0
    public private(set) var storageEditsCommitted = 0
    /// The last text a didChangeNotification-based hook would see: only taken when there is no marked text.
    public private(set) var lastCommittedText = ""

    private var observers: [NSObjectProtocol] = []

    /// - Parameter manualUndoGroups: true makes every edit its own undo group (`applyEdit`), so undo steps
    ///   are exact; false keeps AppKit's default event grouping.
    public init(size: NSSize = NSSize(width: 900, height: 700), manualUndoGroups: Bool = false) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .resizable, .closable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        scrollView = NSScrollView(frame: NSRect(origin: .zero, size: size))
        textView = NSTextView(usingTextLayoutManager: true)
        super.init()

        scrollView.hasVerticalScroller = true
        scrollView.autoresizingMask = [.width, .height]
        let content = scrollView.contentSize
        textView.frame = NSRect(origin: .zero, size: content)
        textView.minSize = NSSize(width: 0, height: content.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: content.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.font = NSFont.systemFont(ofSize: 14)
        // Source editing: the editor must not change what the user typed on its own.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.delegate = self
        undo.groupsByEvent = !manualUndoGroups

        scrollView.documentView = textView
        window.contentView = scrollView

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSTextView.willSwitchToNSLayoutManagerNotification,
                                            object: textView, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.fellBackToTextKit1 = true }
        })
        observers.append(center.addObserver(forName: NSText.didChangeNotification,
                                            object: textView, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteChange() }
        })

        if let storage = textView.textStorage {
            observers.append(center.addObserver(forName: NSTextStorage.didProcessEditingNotification,
                                                object: storage, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.noteStorageEdit() }
            })
        }

        window.orderFrontRegardless()
        window.makeFirstResponder(textView)
    }

    /// Call when done; removes observers and closes the window.
    public func close() {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        window.close()
    }

    public var usesTextKit2: Bool { textView.textLayoutManager != nil && !fellBackToTextKit1 }

    public var text: String { textView.string }

    public func load(_ text: String) {
        textView.string = text
        undo.removeAllActions()
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        lastCommittedText = text
    }

    public func layoutViewport() {
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    /// Lay out the visible part and draw the window now (stand-in for "the next frame").
    public func display() {
        layoutViewport()
        window.displayIfNeeded()
    }

    /// One user edit through the typing path (NSTextInputClient.insertText), as one undo group when
    /// manual grouping is on.
    public func applyEdit(range: NSRange, replacement: String) {
        textView.breakUndoCoalescing()
        let manual = !undo.groupsByEvent
        if manual { undo.beginUndoGrouping() }
        if replacement.isEmpty {
            textView.setSelectedRange(range)
            if range.length > 0 { textView.deleteBackward(nil) }
        } else {
            textView.insertText(replacement, replacementRange: range)
        }
        if manual { undo.endUndoGrouping() }
    }

    /// Type one string at the caret, like a key press.
    public func type(_ s: String) {
        textView.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    @discardableResult
    public func undoAll(limit: Int = 100_000) -> Int {
        var n = 0
        while undo.canUndo && n < limit { undo.undo(); n += 1 }
        return n
    }

    @discardableResult
    public func redoAll(limit: Int = 100_000) -> Int {
        var n = 0
        while undo.canRedo && n < limit { undo.redo(); n += 1 }
        return n
    }

    private func noteChange() {
        if textView.hasMarkedText() {
            changesWhileMarked += 1
        } else {
            changesCommitted += 1
            lastCommittedText = textView.string
        }
    }

    private func noteStorageEdit() {
        if textView.hasMarkedText() { storageEditsWhileMarked += 1 } else { storageEditsCommitted += 1 }
    }

    // MARK: NSTextViewDelegate

    public func undoManager(for view: NSTextView) -> UndoManager? { undo }
}
