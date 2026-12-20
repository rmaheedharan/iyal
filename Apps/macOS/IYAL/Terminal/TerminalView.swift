// CORE-T2 native terminal view (TERM-CORE-001: our own AppKit view on libghostty-vt).
// Draws the screen with AppKit text drawing, sends every key to the shell (UXC-TERM-01 K01..K08), handles input
// methods with NSTextInputClient (K05), mouse selection and mouse reporting (K04), and exposes the visible screen
// as one VoiceOver text area with line navigation (X01).
import AppKit
import TerminalEngine

@MainActor
final class TerminalView: NSView, @preconcurrency NSTextInputClient {
    weak var panel: TerminalPanelModel?
    private(set) var session: TerminalSession?

    // Font and cell metrics (TERM-V01: system monospaced font, 12 pt by default, ligatures off).
    static let defaultFontSize: CGFloat = 12
    private(set) var fontSize: CGFloat = TerminalView.defaultFontSize
    private var font = NSFont.monospacedSystemFont(ofSize: TerminalView.defaultFontSize, weight: .regular)
    private var boldFont = NSFont.monospacedSystemFont(ofSize: TerminalView.defaultFontSize, weight: .bold)
    private(set) var cellSize = CGSize(width: 7, height: 15)
    private var baseline: CGFloat = 12

    // Input method state (K05): nothing is sent until the text is committed.
    private var markedText = NSMutableAttributedString()
    private var keyTexts: [String]?

    // Resize throttle (R02): at most every 50 ms while it changes, and always once more at the end.
    private var lastResize = Date.distantPast
    private var pendingResize: Timer?
    /// "80 × 24" while the divider is dragged (R02), cleared 1 s later.
    private(set) var sizeLabel: String?
    private var sizeLabelTimer: Timer?
    var onSizeLabelChange: ((String?) -> Void)?

    // Mouse
    private var mouseReporting = false
    private var scrollRemainder: CGFloat = 0

    // VoiceOver snapshot of the visible lines (X01).
    private var accessibilityLines: [String] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityIdentifier("terminal.screen")
        updateMetrics()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }  // TERM-V03: the panel background is always opaque

    func attach(_ session: TerminalSession?) {
        guard session !== self.session else { return }
        self.session?.onScreenChange = nil
        self.session = session
        session?.onScreenChange = { [weak self] in self?.screenChanged() }
        markedText = NSMutableAttributedString()
        applyColors()
        resizeSession(force: true)
        needsDisplay = true
    }

    // MARK: Metrics and size

    func setFontSize(_ size: CGFloat) {
        fontSize = min(max(size, 8), 36)
        updateMetrics()
        resizeSession(force: true)
        needsDisplay = true
    }

    private func updateMetrics() {
        font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        boldFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let scale = window?.backingScaleFactor ?? 2
        let advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        let width = (advance * scale).rounded(.up) / scale
        let height = ((font.ascender - font.descender + font.leading) * scale).rounded(.up) / scale
        cellSize = CGSize(width: max(width, 1), height: max(height, 1))
        baseline = (font.ascender * scale).rounded() / scale
    }

    /// Grid that fits the view in whole cells (R03: the leftover pixels are background).
    var gridSize: (cols: Int, rows: Int) {
        (max(Int(bounds.width / cellSize.width), 2), max(Int(bounds.height / cellSize.height), 1))
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        resizeSession(force: false)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateMetrics()
        resizeSession(force: true)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
        needsDisplay = true
    }

    private func resizeSession(force: Bool) {
        guard let session, bounds.width > 0, bounds.height > 0 else { return }
        let grid = gridSize
        guard force || grid.cols != session.emulator.cols || grid.rows != session.emulator.rows else { return }
        let elapsed = Date().timeIntervalSince(lastResize)
        if force || elapsed >= 0.05 {
            applyResize()
        } else if pendingResize == nil {
            pendingResize = Timer.scheduledTimer(withTimeInterval: 0.05 - elapsed, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pendingResize = nil
                    self?.applyResize()
                }
            }
        }
    }

    private func applyResize() {
        guard let session else { return }
        lastResize = Date()
        let grid = gridSize
        let changed = grid.cols != session.emulator.cols || grid.rows != session.emulator.rows
        session.resize(cols: grid.cols, rows: grid.rows, cellWidth: Int(cellSize.width.rounded()),
                       cellHeight: Int(cellSize.height.rounded()))
        if changed, panel?.isDraggingDivider == true {
            sizeLabel = "\(grid.cols) \u{00D7} \(grid.rows)"
            onSizeLabelChange?(sizeLabel)
            sizeLabelTimer?.invalidate()
            sizeLabelTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.sizeLabel = nil
                    self?.onSizeLabelChange?(nil)
                }
            }
        }
    }

    // MARK: Colours (TERM-V02)

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua, .accessibilityHighContrastDarkAqua,
                                             .accessibilityHighContrastAqua])?.rawValue.lowercased().contains("dark") == true
    }

    private func applyColors() {
        session?.emulator.apply(isDark ? .dark : .light)
    }

    private func color(_ c: TerminalRGB, alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: alpha)
    }

    // MARK: Drawing

    private func screenChanged() {
        needsDisplay = true
        if window?.firstResponder === self { NSAccessibility.post(element: self, notification: .valueChanged) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let session else {
            NSColor.textBackgroundColor.setFill()
            dirtyRect.fill()
            return
        }
        let frame = session.emulator.frame()
        accessibilityLines = frame.lines
        let defaultBG = color(frame.background)
        let defaultFG = color(frame.foreground)
        defaultBG.setFill()
        bounds.fill()
        let selectionColor = NSColor.selectedTextBackgroundColor
        let cw = cellSize.width
        let ch = cellSize.height
        let firstRow = max(0, Int(dirtyRect.minY / ch))
        let lastRow = min(frame.rows - 1, Int(dirtyRect.maxY / ch))
        guard firstRow <= lastRow, !frame.cells.isEmpty else { return }

        for y in firstRow...min(lastRow, frame.cells.count - 1) {
            let row = frame.cells[y]
            let top = CGFloat(y) * ch
            // Backgrounds first.
            for (x, cell) in row.enumerated() where cell.width != 0 {
                var bg = cell.background
                if cell.flags.contains(.inverse) { bg = cell.foreground ?? frame.foreground }
                let width = CGFloat(cell.width) * cw
                let rect = NSRect(x: CGFloat(x) * cw, y: top, width: width, height: ch)
                if cell.selected {
                    selectionColor.setFill()
                    rect.fill()
                } else if let bg {
                    color(bg).setFill()
                    rect.fill()
                }
            }
            // Then text: runs of plain one-cell ASCII with the same look are drawn as one string; every other
            // cluster (Tamil, CJK, emoji) is drawn alone at its own cell, so a fallback font cannot shift later text.
            var x = 0
            while x < row.count {
                let cell = row[x]
                if cell.width == 0 || cell.text.isEmpty || cell.flags.contains(.invisible) {
                    x += 1
                    continue
                }
                let attrs = textAttributes(for: cell, frame: frame, defaultFG: defaultFG)
                if cell.width == 1, cell.text.utf8.count == 1 {
                    var run = cell.text
                    var end = x + 1
                    while end < row.count, row[end].width == 1, row[end].text.utf8.count == 1,
                          row[end].flags == cell.flags, row[end].foreground == cell.foreground,
                          row[end].selected == cell.selected {
                        run += row[end].text
                        end += 1
                    }
                    (run as NSString).draw(at: NSPoint(x: CGFloat(x) * cw, y: top), withAttributes: attrs)
                    x = end
                } else {
                    (cell.text as NSString).draw(at: NSPoint(x: CGFloat(x) * cw, y: top), withAttributes: attrs)
                    x += max(Int(cell.width), 1)
                }
            }
        }
        drawCursor(frame: frame, defaultFG: defaultFG, defaultBG: defaultBG)
        drawMarkedText(frame: frame, defaultFG: defaultFG, defaultBG: defaultBG)
    }

    private func textAttributes(for cell: TerminalCell, frame: TerminalFrame, defaultFG: NSColor) -> [NSAttributedString.Key: Any] {
        var fg = cell.foreground.map { color($0) } ?? defaultFG
        if cell.flags.contains(.inverse) { fg = cell.background.map { color($0) } ?? color(frame.background) }
        if cell.selected { fg = .selectedTextColor }
        if cell.flags.contains(.faint) { fg = fg.withAlphaComponent(0.6) }
        var f = cell.flags.contains(.bold) ? boldFont : font
        if cell.flags.contains(.italic) { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        var attrs: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: fg, .ligature: 0]
        if cell.flags.contains(.underline) { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if cell.flags.contains(.strikethrough) { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        return attrs
    }

    private func drawCursor(frame: TerminalFrame, defaultFG: NSColor, defaultBG: NSColor) {
        guard let cursor = frame.cursor, markedText.length == 0, cursor.y < frame.cells.count else { return }
        let cellWidth = cursor.x < frame.cells[cursor.y].count && frame.cells[cursor.y][cursor.x].width == 2 ? 2 : 1
        let rect = NSRect(x: CGFloat(cursor.x) * cellSize.width, y: CGFloat(cursor.y) * cellSize.height,
                          width: CGFloat(cellWidth) * cellSize.width, height: cellSize.height)
        let cursorColor = frame.cursorColor.map { color($0) } ?? defaultFG
        cursorColor.setFill()
        cursorColor.setStroke()
        let focused = window?.firstResponder === self && window?.isKeyWindow == true
        guard focused else {
            // Unfocused: a hollow box, so the user sees where the cursor is without it looking active.
            let path = NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5))
            path.lineWidth = 1
            path.stroke()
            return
        }
        switch frame.cursorShape {
        case .bar:
            NSRect(x: rect.minX, y: rect.minY, width: 2, height: rect.height).fill()
        case .underline:
            NSRect(x: rect.minX, y: rect.maxY - 2, width: rect.width, height: 2).fill()
        case .hollowBlock:
            NSBezierPath(rect: rect.insetBy(dx: 0.5, dy: 0.5)).stroke()
        case .block:
            rect.fill()
            if cursor.x < frame.cells[cursor.y].count {
                let cell = frame.cells[cursor.y][cursor.x]
                if !cell.text.isEmpty {
                    var attrs = textAttributes(for: cell, frame: frame, defaultFG: defaultFG)
                    attrs[.foregroundColor] = defaultBG
                    (cell.text as NSString).draw(at: rect.origin, withAttributes: attrs)
                }
            }
        }
    }

    /// K05: composition text at the cursor with the marked-text underline.
    private func drawMarkedText(frame: TerminalFrame, defaultFG: NSColor, defaultBG: NSColor) {
        guard markedText.length > 0 else { return }
        let origin = cursorOrigin(frame: frame)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: defaultFG,
                                                    .underlineStyle: NSUnderlineStyle.single.rawValue]
        let text = NSAttributedString(string: markedText.string, attributes: attrs)
        let size = text.size()
        defaultBG.setFill()
        NSRect(origin: origin, size: CGSize(width: max(size.width, cellSize.width), height: cellSize.height)).fill()
        text.draw(at: origin)
    }

    private func cursorOrigin(frame: TerminalFrame? = nil) -> NSPoint {
        var x = 0
        var y = 0
        if let cursor = frame?.cursor {
            x = cursor.x
            y = cursor.y
        } else if let session {
            x = session.emulator.cursorPosition.x
            y = session.emulator.cursorPosition.y
        }
        return NSPoint(x: CGFloat(x) * cellSize.width, y: CGFloat(y) * cellSize.height)
    }

    // MARK: Focus (K06, K07)

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            panel?.terminalHasFocus = true
            needsDisplay = true
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            panel?.terminalHasFocus = false
            needsDisplay = true
        }
        return ok
    }

    /// Takes keyboard focus and remembers where it was before (K07).
    func takeFocus() {
        guard let window, window.firstResponder !== self else { return }
        if let current = window.firstResponder, current !== window { panel?.previousResponder = current }
        window.makeFirstResponder(self)
    }

    // MARK: Keyboard (K01..K03, K05, K06)

    private static let backquoteKeyCode: UInt16 = 0x32
    private static let tabKeyCode: UInt16 = 0x30
    private static let returnKeyCode: UInt16 = 0x24
    private static let f6KeyCode: UInt16 = 0x61
    private static let pageUpKeyCode: UInt16 = 0x74
    private static let pageDownKeyCode: UInt16 = 0x79

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods.contains(.command) {
            let key = event.charactersIgnoringModifiers ?? ""
            let only = mods.subtracting([.capsLock, .numericPad, .function])
            if only == .command {
                switch key {
                case "w":  // A03: Cmd+W closes the terminal while it has focus
                    panel?.requestClose(session?.id)
                    return true
                case "k":  // A05
                    session?.clearScreen()
                    return true
                case "=", "+":  // V01: Text Bigger acts on the focused terminal
                    setFontSize(fontSize + 1)
                    return true
                case "-":
                    setFontSize(fontSize - 1)
                    return true
                case "0":
                    setFontSize(Self.defaultFontSize)
                    return true
                default:
                    break
                }
            }
            return super.performKeyEquivalent(with: event)  // Cmd+C, Cmd+V, Cmd+A, Cmd+Q ... stay menu commands
        }
        if mods.contains(.control) {
            if handlePanelShortcut(event) { return true }
            // K01: no Ctrl+letter shortcut of the app is active while the terminal has focus.
            keyDown(with: event)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Ctrl+` (A01), Shift+Ctrl+` (A02), Ctrl+Tab and Shift+Ctrl+Tab (A04). They never reach the shell.
    private func handlePanelShortcut(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.control, .shift, .option, .command])
        guard mods.contains(.control), !mods.contains(.option), !mods.contains(.command) else { return false }
        switch event.keyCode {
        case Self.backquoteKeyCode:
            if mods.contains(.shift) { panel?.newSession() } else { panel?.toggleFromShortcut() }
            return true
        case Self.tabKeyCode:
            panel?.selectNext(!mods.contains(.shift))
            return true
        default:
            return false
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let session else { return }
        if handlePanelShortcut(event) { return }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // K06: F6 / Shift+F6 move between regions; Esc stays with the program.
        if event.keyCode == Self.f6KeyCode {
            if mods.contains(.shift) { window?.selectKeyView(preceding: self) } else { window?.selectKeyView(following: self) }
            return
        }
        // S04/S05: after the process ended, Return closes the tab.
        if case .exited = session.state {
            if event.keyCode == Self.returnKeyCode { panel?.close(session.id) }
            return
        }
        if case .failed = session.state { return }
        // K08: Shift+PageUp / Shift+PageDown scroll by a page on the normal screen.
        if mods.contains(.shift), !session.emulator.isAlternateScreen,
           event.keyCode == Self.pageUpKeyCode || event.keyCode == Self.pageDownKeyCode {
            let page = max(session.emulator.rows - 1, 1)
            session.scroll(rows: event.keyCode == Self.pageUpKeyCode ? -page : page)
            return
        }

        let hadMarkedText = markedText.length > 0
        keyTexts = []
        interpretKeyEvents([event])
        let texts = keyTexts ?? []
        keyTexts = nil
        // K05: while composing, nothing goes to the PTY.
        if markedText.length > 0 { return }
        let committed = texts.joined()
        if hadMarkedText {
            if !committed.isEmpty { send(session.emulator.encodeText(committed)) }
            return
        }
        let text = Self.printable(committed)
        let unshifted = Self.printable(event.characters(byApplyingModifiers: []) ?? "").first
        let bytes = session.emulator.encodeKey(macKeyCode: event.keyCode, modifiers: Self.modifiers(mods),
                                               text: text.isEmpty ? nil : text, unshifted: unshifted,
                                               isRepeat: event.isARepeat)
        if !bytes.isEmpty {
            send(bytes)
        } else if !text.isEmpty {
            send(session.emulator.encodeText(text))
        }
    }

    private func send(_ bytes: [UInt8]) {
        guard let session, !bytes.isEmpty else { return }
        if session.emulator.hasSelection { session.emulator.clearSelection() }
        session.send(bytes)
    }

    /// Drops control characters and the private-use characters AppKit gives function keys.
    private static func printable(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7f && !(0xF700...0xF8FF).contains($0.value) }))
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> TerminalModifiers {
        var m: TerminalModifiers = []
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.capsLock) { m.insert(.capsLock) }
        return m
    }

    /// Key bindings (insertNewline:, deleteBackward:, moveUp: ...) are not used: the key itself is encoded.
    override func doCommand(by selector: Selector) {}

    // MARK: NSTextInputClient (K05)

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        markedText = NSMutableAttributedString()
        needsDisplay = true
        if keyTexts != nil {
            keyTexts?.append(text)
        } else if let session, !text.isEmpty {
            // Text from outside a key press (Character Viewer, dictation).
            send(session.emulator.encodeText(text))
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let attributed = string as? NSAttributedString {
            markedText = NSMutableAttributedString(attributedString: attributed)
        } else {
            markedText = NSMutableAttributedString(string: (string as? String) ?? "")
        }
        needsDisplay = true
    }

    func unmarkText() {
        markedText = NSMutableAttributedString()
        needsDisplay = true
    }

    func selectedRange() -> NSRange { NSRange(location: markedText.length, length: 0) }

    func markedRange() -> NSRange {
        markedText.length > 0 ? NSRange(location: 0, length: markedText.length) : NSRange(location: NSNotFound, length: 0)
    }

    func hasMarkedText() -> Bool { markedText.length > 0 }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    /// Where the input method puts its candidate window: at the cursor.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let origin = cursorOrigin()
        let rect = NSRect(x: origin.x, y: origin.y, width: cellSize.width, height: cellSize.height)
        guard let window else { return rect }
        return window.convertToScreen(convert(rect, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    // MARK: Mouse (K04)

    private func cellAt(_ event: NSEvent) -> (col: Int, row: Int, point: NSPoint) {
        let p = convert(event.locationInWindow, from: nil)
        return (Int(p.x / cellSize.width), Int(p.y / cellSize.height), p)
    }

    /// The program asked for mouse input and Option is not held (Option keeps selecting text).
    private func reportsMouse(_ event: NSEvent) -> Bool {
        guard let session else { return false }
        return session.emulator.mouseTracking && !event.modifierFlags.contains(.option)
    }

    private func sendMouse(_ action: TerminalMouseAction, _ button: TerminalMouseButton, _ event: NSEvent, pressed: Bool) {
        guard let session else { return }
        let p = convert(event.locationInWindow, from: nil)
        let bytes = session.emulator.encodeMouse(action, button: button,
                                                 modifiers: Self.modifiers(event.modifierFlags.intersection(.deviceIndependentFlagsMask)),
                                                 x: Double(p.x), y: Double(p.y), viewWidth: Int(bounds.width),
                                                 viewHeight: Int(bounds.height), anyButtonPressed: pressed)
        if !bytes.isEmpty { session.send(bytes) }
    }

    private func gesture(_ phase: TerminalEmulator.GesturePhase, _ event: NSEvent) {
        guard let session else { return }
        let c = cellAt(event)
        session.emulator.selectionGesture(phase, column: c.col, row: c.row, x: Double(c.point.x), y: Double(c.point.y),
                                          timeNanoseconds: UInt64(event.timestamp * 1_000_000_000),
                                          rectangle: event.modifierFlags.contains(.option),
                                          viewWidth: Int(bounds.width), viewHeight: Int(bounds.height))
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        takeFocus()
        mouseReporting = reportsMouse(event)
        if mouseReporting { sendMouse(.press, .left, event, pressed: true) } else { gesture(.press, event) }
    }

    override func mouseDragged(with event: NSEvent) {
        if mouseReporting { sendMouse(.motion, .left, event, pressed: true) } else { gesture(.drag, event) }
    }

    override func mouseUp(with event: NSEvent) {
        if mouseReporting { sendMouse(.release, .left, event, pressed: false) } else { gesture(.release, event) }
        mouseReporting = false
    }

    override func rightMouseDown(with event: NSEvent) {
        if reportsMouse(event) { sendMouse(.press, .right, event, pressed: true) } else { super.rightMouseDown(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if reportsMouse(event) { sendMouse(.release, .right, event, pressed: false) } else { super.rightMouseUp(with: event) }
    }

    /// K08: trackpad and wheel scroll the scrollback; a program that asked for the mouse gets wheel events.
    override func scrollWheel(with event: NSEvent) {
        guard let session else { return }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / cellSize.height : event.scrollingDeltaY
        scrollRemainder += delta
        let rows = Int(scrollRemainder.rounded(.towardZero))
        guard rows != 0 else { return }
        scrollRemainder -= CGFloat(rows)
        if reportsMouse(event) {
            for _ in 0..<abs(rows) { sendMouse(.press, rows > 0 ? .wheelUp : .wheelDown, event, pressed: false) }
        } else {
            session.scroll(rows: -rows)
        }
    }

    // MARK: Copy, paste, select all (K03, K04)

    @objc func copy(_ sender: Any?) {
        guard let text = session?.emulator.selectedText(), !text.isEmpty else { return }  // never sends Ctrl+C
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc func paste(_ sender: Any?) {
        guard let session, let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        session.emulator.clearSelection()
        session.paste(text)
    }

    override func selectAll(_ sender: Any?) {
        session?.emulator.selectAll()
        needsDisplay = true
    }

    // MARK: Accessibility (X01, X05)

    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityRoleDescription() -> String? { "terminal" }

    override func accessibilityLabel() -> String? {
        guard let session, let panel else { return "Terminal" }
        return TerminalPanelView.accessibilityLabel(for: session, root: panel.workspaceRoot)
    }

    private var accessibilityText: String {
        if accessibilityLines.isEmpty, let session { accessibilityLines = session.emulator.frame().lines }
        return accessibilityLines.joined(separator: "\n")
    }

    override func accessibilityValue() -> Any? { accessibilityText }
    override func accessibilityNumberOfCharacters() -> Int { (accessibilityText as NSString).length }
    override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: accessibilityNumberOfCharacters()) }

    /// UTF-16 start of each visible line in the accessibility text.
    private var lineStarts: [Int] {
        var starts: [Int] = []
        var offset = 0
        for line in accessibilityLines {
            starts.append(offset)
            offset += (line as NSString).length + 1
        }
        return starts
    }

    override func accessibilityLine(for index: Int) -> Int {
        let starts = lineStarts
        guard !starts.isEmpty else { return 0 }
        return max(0, (starts.lastIndex { $0 <= index }) ?? 0)
    }

    override func accessibilityRange(forLine line: Int) -> NSRange {
        let starts = lineStarts
        guard line >= 0, line < starts.count else { return NSRange(location: NSNotFound, length: 0) }
        return NSRange(location: starts[line], length: (accessibilityLines[line] as NSString).length)
    }

    override func accessibilityString(for range: NSRange) -> String? {
        let text = accessibilityText as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= text.length else { return nil }
        return text.substring(with: range)
    }

    override func accessibilityFrame(for range: NSRange) -> NSRect {
        let line = accessibilityLine(for: range.location)
        let start = range.location - (lineStarts.indices.contains(line) ? lineStarts[line] : 0)
        let rect = NSRect(x: CGFloat(start) * cellSize.width, y: CGFloat(line) * cellSize.height,
                          width: CGFloat(max(range.length, 1)) * cellSize.width, height: cellSize.height)
        guard let window else { return rect }
        return window.convertToScreen(convert(rect, to: nil))
    }

    /// The insertion point is the terminal cursor, so VoiceOver starts reading where the user types.
    override func accessibilitySelectedTextRange() -> NSRange {
        guard let session else { return NSRange(location: 0, length: 0) }
        let cursor = session.emulator.cursorPosition
        let starts = lineStarts
        guard cursor.y < starts.count else { return NSRange(location: 0, length: 0) }
        let lineLength = (accessibilityLines[cursor.y] as NSString).length
        return NSRange(location: starts[cursor.y] + min(cursor.x, lineLength), length: 0)
    }

    override func accessibilityInsertionPointLineNumber() -> Int { session?.emulator.cursorPosition.y ?? 0 }
    override func accessibilitySelectedText() -> String? { session?.emulator.selectedText() ?? "" }
}

extension TerminalView: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copy(_:)): return session?.emulator.hasSelection == true
        case #selector(paste(_:)): return session?.isRunning == true && NSPasteboard.general.string(forType: .string) != nil
        case #selector(selectAll(_:)): return session != nil
        default: return true
        }
    }
}
