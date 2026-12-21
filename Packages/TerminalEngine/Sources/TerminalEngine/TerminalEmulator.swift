// CORE-T2 screen core: libghostty-vt 1.1.0 (TERM-CORE-001) behind a small Swift API, so the app never sees a
// Ghostty type. The emulator only takes bytes and gives bytes back; it never opens a PTY or starts a process
// (SPK-TERM-02). Main actor only: libghostty-vt objects are not thread-safe.
import Foundation
import GhosttyVt

/// A 24-bit colour.
public struct TerminalRGB: Equatable, Hashable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init(hex: UInt32) {
        self.init(UInt8((hex >> 16) & 0xff), UInt8((hex >> 8) & 0xff), UInt8(hex & 0xff))
    }

    init(_ c: GhosttyColorRgb) { self.init(c.r, c.g, c.b) }
    var ghostty: GhosttyColorRgb { GhosttyColorRgb(r: r, g: g, b: b) }
}

/// Text attributes of one cell.
public struct TerminalCellFlags: OptionSet, Sendable, Hashable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    // Bit positions of GhosttyStyleFlags (style.h); the C macros are casts, which Swift does not import.
    public static let bold = TerminalCellFlags(rawValue: 1 << 0)
    public static let italic = TerminalCellFlags(rawValue: 1 << 1)
    public static let faint = TerminalCellFlags(rawValue: 1 << 2)
    public static let blink = TerminalCellFlags(rawValue: 1 << 3)
    public static let inverse = TerminalCellFlags(rawValue: 1 << 4)
    public static let invisible = TerminalCellFlags(rawValue: 1 << 5)
    public static let strikethrough = TerminalCellFlags(rawValue: 1 << 6)
    public static let overline = TerminalCellFlags(rawValue: 1 << 7)
    /// Any underline style (bits 8..10 in Ghostty are the underline kind).
    public static let underline = TerminalCellFlags(rawValue: 1 << 8)
}

/// One cell of the visible screen, ready to draw.
public struct TerminalCell: Equatable, Sendable {
    /// The whole grapheme cluster ("" for an empty cell and for the second half of a wide character).
    public var text: String
    /// 1 for a normal cell, 2 for a wide character, 0 for the spacer after a wide character.
    public var width: UInt8
    /// Own colours; nil means the default colour.
    public var foreground: TerminalRGB?
    public var background: TerminalRGB?
    public var flags: TerminalCellFlags
    public var selected: Bool

    public static let blank = TerminalCell(text: "", width: 1, foreground: nil, background: nil, flags: [], selected: false)
}

/// Cursor shape (TERM-V02: block by default, not blinking).
public enum TerminalCursorShape: Sendable {
    case block, bar, underline, hollowBlock
}

/// Everything the view needs to draw one frame of the visible screen.
public struct TerminalFrame: Sendable {
    public var cols: Int
    public var rows: Int
    public var cells: [[TerminalCell]]
    public var foreground: TerminalRGB
    public var background: TerminalRGB
    public var cursorColor: TerminalRGB?
    /// Cursor position in the viewport, nil when it is hidden or scrolled out of view.
    public var cursor: (x: Int, y: Int)?
    public var cursorShape: TerminalCursorShape

    /// Plain text of each visible row, trailing spaces removed (VoiceOver text, TERM-X01).
    public var lines: [String] {
        cells.map { row in
            var s = ""
            for cell in row where cell.width != 0 { s += cell.text.isEmpty ? " " : cell.text }
            while s.hasSuffix(" ") { s.removeLast() }
            return s
        }
    }
}

/// Modifier keys for key and mouse encoding.
public struct TerminalModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }
    // GhosttyMods bits (key/event.h).
    public static let shift = TerminalModifiers(rawValue: 1 << 0)
    public static let control = TerminalModifiers(rawValue: 1 << 1)
    public static let option = TerminalModifiers(rawValue: 1 << 2)
    public static let command = TerminalModifiers(rawValue: 1 << 3)
    public static let capsLock = TerminalModifiers(rawValue: 1 << 4)
}

/// Mouse buttons and actions for programs that ask for mouse input (UXC-TERM-01 K04).
public enum TerminalMouseButton: Sendable { case left, right, middle, wheelUp, wheelDown, none }
public enum TerminalMouseAction: Sendable { case press, release, motion }

/// The colours the app sets (TERM-V02): default text, background, and the 16 ANSI colours.
public struct TerminalColorScheme: Sendable, Equatable {
    public var foreground: TerminalRGB
    public var background: TerminalRGB
    public var ansi: [TerminalRGB]  // 16 entries

    public init(foreground: TerminalRGB, background: TerminalRGB, ansi: [TerminalRGB]) {
        precondition(ansi.count == 16, "16 ANSI colours")
        self.foreground = foreground
        self.background = background
        self.ansi = ansi
    }
}

@MainActor
public final class TerminalEmulator {
    /// Replies the emulator must send back to the program (cursor position, device attributes, ...).
    public var onWriteBack: (([UInt8]) -> Void)?
    /// The program changed the window title (OSC 0/2) or reported its folder (OSC 7).
    public var onTitleOrFolderChange: (() -> Void)?

    nonisolated(unsafe) private let terminal: GhosttyTerminal
    nonisolated(unsafe) private let renderState: GhosttyRenderState
    nonisolated(unsafe) private let rowIterator: GhosttyRenderStateRowIterator
    nonisolated(unsafe) private let rowCells: GhosttyRenderStateRowCells
    nonisolated(unsafe) private let keyEncoder: GhosttyKeyEncoder
    nonisolated(unsafe) private let keyEvent: GhosttyKeyEvent
    nonisolated(unsafe) private let mouseEncoder: GhosttyMouseEncoder
    nonisolated(unsafe) private let mouseEvent: GhosttyMouseEvent
    nonisolated(unsafe) private let gesture: GhosttySelectionGesture

    public private(set) var cols: Int
    public private(set) var rows: Int
    private var cellWidthPx: UInt32 = 8
    private var cellHeightPx: UInt32 = 16

    /// Scrollback limit (TERM-K08, SPK-TERM-02 flood check): 10 MiB of history per session.
    public static let scrollbackBytes = 10 << 20

    public init(cols: Int, rows: Int) {
        self.cols = max(cols, 1)
        self.rows = max(rows, 1)
        var t: GhosttyTerminal?
        var rs: GhosttyRenderState?
        var it: GhosttyRenderStateRowIterator?
        var rc: GhosttyRenderStateRowCells?
        var ke: GhosttyKeyEncoder?
        var kv: GhosttyKeyEvent?
        var me: GhosttyMouseEncoder?
        var mv: GhosttyMouseEvent?
        var g: GhosttySelectionGesture?
        guard ghostty_terminal_new(nil, &t, UInt16(clamping: self.cols), UInt16(clamping: self.rows)) == GHOSTTY_SUCCESS,
              ghostty_render_state_new(nil, &rs) == GHOSTTY_SUCCESS,
              ghostty_render_state_row_iterator_new(nil, &it) == GHOSTTY_SUCCESS,
              ghostty_render_state_row_cells_new(nil, &rc) == GHOSTTY_SUCCESS,
              ghostty_key_encoder_new(nil, &ke) == GHOSTTY_SUCCESS,
              ghostty_key_event_new(nil, &kv) == GHOSTTY_SUCCESS,
              ghostty_mouse_encoder_new(nil, &me) == GHOSTTY_SUCCESS,
              ghostty_mouse_event_new(nil, &mv) == GHOSTTY_SUCCESS,
              ghostty_selection_gesture_new(nil, &g) == GHOSTTY_SUCCESS,
              let t, let rs, let it, let rc, let ke, let kv, let me, let mv, let g
        else {
            fatalError("libghostty-vt: out of memory creating a terminal")
        }
        terminal = t
        renderState = rs
        rowIterator = it
        rowCells = rc
        keyEncoder = ke
        keyEvent = kv
        mouseEncoder = me
        mouseEvent = mv
        gesture = g

        var limit = Self.scrollbackBytes
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &limit)
        // Grapheme clustering (mode 2027) on by default: Tamil clusters get the widths measured in SPK-TERM-02
        // (இயல் = 3 cells, கி = 2, க்ஷ = 2, ஸ்ரீ = 2).
        var cluster = GhosttyTerminalModeConfig(mode: Self.decMode(2027), value: true)
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_MODE_DEFAULT, &cluster)

        let userdata = Unmanaged.passUnretained(self).toOpaque()
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_USERDATA, userdata)
        let write: GhosttyTerminalWritePtyFn = { _, userdata, data, len in
            guard let userdata, let data, len > 0 else { return }
            let bytes = Array(UnsafeBufferPointer(start: data, count: len))
            let emulator = Unmanaged<TerminalEmulator>.fromOpaque(userdata).takeUnretainedValue()
            MainActor.assumeIsolated { emulator.onWriteBack?(bytes) }
        }
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_WRITE_PTY, unsafeBitCast(write, to: UnsafeRawPointer.self))
        let changed: GhosttyTerminalTitleChangedFn = { _, userdata in
            guard let userdata else { return }
            let emulator = Unmanaged<TerminalEmulator>.fromOpaque(userdata).takeUnretainedValue()
            MainActor.assumeIsolated { emulator.onTitleOrFolderChange?() }
        }
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_TITLE_CHANGED, unsafeBitCast(changed, to: UnsafeRawPointer.self))
        let pwd: GhosttyTerminalPwdChangedFn = { _, userdata in
            guard let userdata else { return }
            let emulator = Unmanaged<TerminalEmulator>.fromOpaque(userdata).takeUnretainedValue()
            MainActor.assumeIsolated { emulator.onTitleOrFolderChange?() }
        }
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_PWD_CHANGED, unsafeBitCast(pwd, to: UnsafeRawPointer.self))
        // No clipboard callbacks: a program in the terminal can neither read nor write the clipboard (OSC 52 is
        // ignored), and nothing typed in the terminal is sent anywhere by the app (TERM-AI03).
    }

    deinit {
        ghostty_selection_gesture_free(gesture, terminal)
        ghostty_mouse_event_free(mouseEvent)
        ghostty_mouse_encoder_free(mouseEncoder)
        ghostty_key_event_free(keyEvent)
        ghostty_key_encoder_free(keyEncoder)
        ghostty_render_state_row_cells_free(rowCells)
        ghostty_render_state_row_iterator_free(rowIterator)
        ghostty_render_state_free(renderState)
        ghostty_terminal_free(terminal)
    }

    /// A DEC private mode number as a GhosttyMode (ghostty_mode_new(value, ansi: false) in modes.h).
    static func decMode(_ value: UInt16) -> GhosttyMode { value & 0x7FFF }

    // MARK: Bytes in

    /// Feeds program output into the screen.
    public func feed(_ data: Data) {
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress, raw.count > 0 else { return }
            ghostty_terminal_vt_write(terminal, base, raw.count)
        }
    }

    public func feed(_ text: String) { feed(Data(text.utf8)) }

    /// Clears the screen and the scrollback in the view only (Cmd+K, TERM-A05). The program is not told.
    public func clearScreenAndScrollback() {
        feed("\u{1b}[H\u{1b}[2J\u{1b}[3J")
    }

    // MARK: Size

    /// Grid size in cells and the cell size in pixels (used for pixel-based reports and mouse).
    public func resize(cols: Int, rows: Int, cellWidth: Int, cellHeight: Int) {
        self.cols = max(cols, 1)
        self.rows = max(rows, 1)
        cellWidthPx = UInt32(max(cellWidth, 1))
        cellHeightPx = UInt32(max(cellHeight, 1))
        _ = ghostty_terminal_resize(terminal, UInt16(clamping: self.cols), UInt16(clamping: self.rows), cellWidthPx, cellHeightPx)
    }

    // MARK: State

    public var isAlternateScreen: Bool {
        var screen = GHOSTTY_TERMINAL_SCREEN_PRIMARY
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &screen)
        return screen == GHOSTTY_TERMINAL_SCREEN_ALTERNATE
    }

    public func isModeOn(_ decMode: UInt16) -> Bool {
        var config = GhosttyTerminalModeConfig(mode: Self.decMode(decMode), value: false)
        guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MODE, &config) == GHOSTTY_SUCCESS else { return false }
        return config.value
    }

    public var bracketedPaste: Bool { isModeOn(2004) }

    /// The program asked for mouse input (UXC-TERM-01 K04).
    public var mouseTracking: Bool {
        var on = false
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_MOUSE_TRACKING, &on)
        return on
    }

    public var title: String? { string(GHOSTTY_TERMINAL_DATA_TITLE) }
    /// Folder reported by the shell with OSC 7 (a file:// URL), if it sends one.
    public var reportedFolder: String? {
        guard let raw = string(GHOSTTY_TERMINAL_DATA_PWD) else { return nil }
        if let url = URL(string: raw), url.isFileURL { return url.path }
        return raw.hasPrefix("/") ? raw : nil
    }

    private func string(_ key: GhosttyTerminalData) -> String? {
        var s = GhosttyString(ptr: nil, len: 0)
        guard ghostty_terminal_get(terminal, key, &s) == GHOSTTY_SUCCESS, let p = s.ptr, s.len > 0 else { return nil }
        return String(decoding: UnsafeBufferPointer(start: p, count: s.len), as: UTF8.self)
    }

    public var cursorPosition: (x: Int, y: Int) {
        var x: UInt16 = 0
        var y: UInt16 = 0
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x)
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_CURSOR_Y, &y)
        return (Int(x), Int(y))
    }

    // MARK: Colours (TERM-V02)

    public func apply(_ scheme: TerminalColorScheme) {
        var fg = scheme.foreground.ghostty
        var bg = scheme.background.ghostty
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_FOREGROUND, &fg)
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_BACKGROUND, &bg)
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_CURSOR, &fg)
        var palette = [GhosttyColorRgb](repeating: GhosttyColorRgb(r: 0, g: 0, b: 0), count: 256)
        palette.withUnsafeMutableBufferPointer { ghostty_color_palette_default($0.baseAddress) }
        for (i, c) in scheme.ansi.enumerated() { palette[i] = c.ghostty }
        palette.withUnsafeMutableBufferPointer { buf in
            _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_COLOR_PALETTE, buf.baseAddress)
        }
    }

    // MARK: Frame (drawing and VoiceOver)

    /// Reads the visible screen (the viewport, which may be scrolled back) into a frame.
    public func frame() -> TerminalFrame {
        _ = ghostty_render_state_update(renderState, terminal)
        var colors = GhosttyRenderStateColors()
        colors.size = MemoryLayout<GhosttyRenderStateColors>.size
        _ = ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_COLORS, &colors)
        var cursor = GhosttyRenderStateCursor()
        cursor.size = MemoryLayout<GhosttyRenderStateCursor>.size
        _ = ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_CURSOR, &cursor)
        var frameCols: UInt16 = 0
        var frameRows: UInt16 = 0
        _ = ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_COLS, &frameCols)
        _ = ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_ROWS, &frameRows)

        var iterator: GhosttyRenderStateRowIterator? = rowIterator
        _ = ghostty_render_state_get(renderState, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &iterator)
        var grid: [[TerminalCell]] = []
        grid.reserveCapacity(Int(frameRows))
        var codepoints = [UInt32](repeating: 0, count: 32)
        while ghostty_render_state_row_iterator_next(rowIterator) {
            var cellsHandle: GhosttyRenderStateRowCells? = rowCells
            _ = ghostty_render_state_row_get(rowIterator, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cellsHandle)
            var row: [TerminalCell] = []
            row.reserveCapacity(Int(frameCols))
            while ghostty_render_state_row_cells_next(rowCells) {
                row.append(readCell(&codepoints))
            }
            grid.append(row)
        }
        // Clean the dirty flags so the next update reports only new changes.
        var clean = GHOSTTY_RENDER_STATE_DIRTY_FALSE
        _ = ghostty_render_state_set(renderState, GHOSTTY_RENDER_STATE_OPT_DIRTY, &clean)

        let shape: TerminalCursorShape
        switch cursor.visual_style {
        case GHOSTTY_CURSOR_STYLE_BAR: shape = .bar
        case GHOSTTY_CURSOR_STYLE_UNDERLINE: shape = .underline
        case GHOSTTY_CURSOR_STYLE_BLOCK_HOLLOW: shape = .hollowBlock
        default: shape = .block
        }
        let cursorAt: (x: Int, y: Int)? = (cursor.visible && cursor.viewport_has_value)
            ? (Int(cursor.viewport_x), Int(cursor.viewport_y)) : nil
        return TerminalFrame(cols: Int(frameCols), rows: Int(frameRows), cells: grid,
                             foreground: TerminalRGB(colors.foreground), background: TerminalRGB(colors.background),
                             cursorColor: colors.cursor_has_value ? TerminalRGB(colors.cursor) : nil,
                             cursor: cursorAt, cursorShape: shape)
    }

    private func readCell(_ codepoints: inout [UInt32]) -> TerminalCell {
        var cell = TerminalCell.blank
        var raw: GhosttyCell = 0
        if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_RAW, &raw) == GHOSTTY_SUCCESS {
            var wide = GHOSTTY_CELL_WIDE_NARROW
            _ = ghostty_cell_get(raw, GHOSTTY_CELL_DATA_WIDE, &wide)
            switch wide {
            case GHOSTTY_CELL_WIDE_WIDE: cell.width = 2
            case GHOSTTY_CELL_WIDE_SPACER_TAIL, GHOSTTY_CELL_WIDE_SPACER_HEAD: cell.width = 0
            default: cell.width = 1
            }
        }
        var count: UInt32 = 0
        _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_LEN, &count)
        if count > 0 {
            if Int(count) > codepoints.count { codepoints = [UInt32](repeating: 0, count: Int(count)) }
            let written: Int = codepoints.withUnsafeMutableBufferPointer { buf in
                var b = GhosttyCodepointBuffer(ptr: buf.baseAddress, cap: buf.count, len: 0)
                _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_GRAPHEMES_BUF, &b)
                return min(b.len, buf.count)
            }
            var scalars = String.UnicodeScalarView()
            for i in 0..<written { if let s = Unicode.Scalar(codepoints[i]) { scalars.append(s) } }
            cell.text = String(scalars)
        }
        var fg = GhosttyColorRgb(r: 0, g: 0, b: 0)
        if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_FG_COLOR, &fg) == GHOSTTY_SUCCESS {
            cell.foreground = TerminalRGB(fg)
        }
        var bg = GhosttyColorRgb(r: 0, g: 0, b: 0)
        if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_BG_COLOR, &bg) == GHOSTTY_SUCCESS {
            cell.background = TerminalRGB(bg)
        }
        var styled = false
        _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_HAS_STYLING, &styled)
        if styled {
            var style = GhosttyStyle()
            if ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_STYLE, &style) == GHOSTTY_SUCCESS {
                var flags = TerminalCellFlags(rawValue: style.flags & 0xff)
                if (style.flags >> 8) & 0x7 != 0 { flags.insert(.underline) }
                cell.flags = flags
            }
        }
        var selected = false
        _ = ghostty_render_state_row_cells_get(rowCells, GHOSTTY_RENDER_STATE_ROW_CELLS_DATA_SELECTED, &selected)
        cell.selected = selected
        return cell
    }

    // MARK: Keys (UXC-TERM-01 K01..K03)

    /// Encodes one key press for the program, following the terminal's current modes (cursor keys, keypad, Kitty).
    /// `text` is the committed text of the key (nil for control keys); `unshifted` is the key's character without
    /// modifiers. Option is never turned into Esc (TERM-K02): the text the system typed with Option is sent.
    public func encodeKey(macKeyCode: UInt16, modifiers: TerminalModifiers, text: String?, unshifted: Character?,
                          isRepeat: Bool = false) -> [UInt8] {
        encodeKey(key: TerminalKeyMap.ghosttyKey(macKeyCode: macKeyCode), modifiers: modifiers, text: text,
                  unshifted: unshifted, isRepeat: isRepeat)
    }

    /// Committed text with no key behind it (an input method commit, TERM-K05). Sent as UTF-8.
    public func encodeText(_ text: String) -> [UInt8] {
        encodeKey(key: GHOSTTY_KEY_UNIDENTIFIED, modifiers: [], text: text, unshifted: nil, isRepeat: false)
    }

    func encodeKey(key: GhosttyKey, modifiers: TerminalModifiers, text: String?, unshifted: Character?,
                   isRepeat: Bool) -> [UInt8] {
        _ = ghostty_key_encoder_set_from_terminal(keyEncoder, terminal)
        var optionAsAlt = GHOSTTY_OPTION_AS_ALT_FALSE
        _ = ghostty_key_encoder_set(keyEncoder, GHOSTTY_KEY_ENCODER_OPT_MACOS_OPTION_AS_ALT, &optionAsAlt)
        _ = ghostty_key_event_set_action(keyEvent, isRepeat ? GHOSTTY_KEY_ACTION_REPEAT : GHOSTTY_KEY_ACTION_PRESS)
        _ = ghostty_key_event_set_key(keyEvent, key)
        let mods = modifiers.subtracting(.command).rawValue
        _ = ghostty_key_event_set_mods(keyEvent, mods)
        // Text typed with Option (or Shift) already includes those modifiers: tell the encoder they are used up.
        let consumed: UInt16 = (text?.isEmpty == false) ? (mods & (TerminalModifiers.shift.rawValue | TerminalModifiers.option.rawValue)) : 0
        _ = ghostty_key_event_set_consumed_mods(keyEvent, consumed)
        _ = ghostty_key_event_set_unshifted_codepoint(keyEvent, unshifted?.unicodeScalars.first?.value ?? 0)
        _ = ghostty_key_event_set_composing(keyEvent, false)
        var out = [UInt8](repeating: 0, count: 128)
        var written = 0
        let utf8 = Array((text ?? "").utf8)
        let result: GhosttyResult = utf8.withUnsafeBufferPointer { textBuf in
            _ = ghostty_key_event_set_utf8(keyEvent, GhosttyString(ptr: textBuf.isEmpty ? nil : textBuf.baseAddress,
                                                                   len: textBuf.count))
            let r = out.withUnsafeMutableBufferPointer { o in
                ghostty_key_encoder_encode(keyEncoder, keyEvent, o.baseAddress, o.count, &written)
            }
            // The event does not copy its text: clear it before the buffer goes away.
            _ = ghostty_key_event_set_utf8(keyEvent, GhosttyString(ptr: nil, len: 0))
            return r
        }
        if result == GHOSTTY_OUT_OF_SPACE {
            // Long committed text (an IME commit): send it as is, it needs no encoding.
            return utf8
        }
        guard result == GHOSTTY_SUCCESS else { return [] }
        return Array(out[0..<min(written, out.count)])
    }

    // MARK: Paste (TERM-K03)

    /// Encodes pasted text: unsafe control bytes become spaces, newlines become CR, and the text is wrapped in
    /// bracketed-paste markers when the program asked for them (mode 2004).
    public func encodePaste(_ text: String) -> [UInt8] {
        var data = Array(text.utf8)
        guard !data.isEmpty else { return [] }
        let bracketed = bracketedPaste
        var needed = 0
        _ = data.withUnsafeMutableBufferPointer { d in
            d.withMemoryRebound(to: CChar.self) { c in
                ghostty_paste_encode(c.baseAddress, c.count, bracketed, nil, 0, &needed)
            }
        }
        var out = [UInt8](repeating: 0, count: max(needed, 1))
        var written = 0
        let r: GhosttyResult = data.withUnsafeMutableBufferPointer { d in
            d.withMemoryRebound(to: CChar.self) { c in
                out.withUnsafeMutableBufferPointer { o in
                    ghostty_paste_encode(c.baseAddress, c.count, bracketed, o.baseAddress, o.count, &written)
                }
            }
        }
        guard r == GHOSTTY_SUCCESS else { return [] }
        return Array(out[0..<min(written, out.count)])
    }

    // MARK: Scrollback (TERM-K08)

    public func scroll(rows delta: Int) {
        var behavior = GhosttyTerminalScrollViewport()
        behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_DELTA
        behavior.value.delta = delta
        _ = ghostty_terminal_scroll_viewport(terminal, behavior)
    }

    public func scrollToBottom() {
        var behavior = GhosttyTerminalScrollViewport()
        behavior.tag = GHOSTTY_TERMINAL_SCROLL_VIEWPORT_BOTTOM
        _ = ghostty_terminal_scroll_viewport(terminal, behavior)
    }

    /// True when the view shows the newest lines (new output then keeps it at the bottom).
    public var isAtBottom: Bool {
        var active = true
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_VIEWPORT_ACTIVE, &active)
        return active
    }

    /// Rows in the whole scrollable area and the viewport's offset (for a scroller).
    public var scrollbar: (total: Int, offset: Int, visible: Int) {
        var s = GhosttyTerminalScrollbar(total: 0, offset: 0, len: 0)
        _ = ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SCROLLBAR, &s)
        return (Int(s.total), Int(s.offset), Int(s.len))
    }

    // MARK: Selection (TERM-K03, K04)

    public enum GesturePhase: Sendable { case press, drag, release }

    /// Mouse selection: one click = cells, two = word, three = line (Ghostty's gesture rules). `column` and `row`
    /// are viewport cells; `x`, `y` are view pixels from the top-left. Option makes a rectangle.
    public func selectionGesture(_ phase: GesturePhase, column: Int, row: Int, x: Double, y: Double,
                                 timeNanoseconds: UInt64, rectangle: Bool, viewWidth: Int, viewHeight: Int) {
        let type: GhosttySelectionGestureEventType
        switch phase {
        case .press: type = GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_PRESS
        case .drag: type = GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_DRAG
        case .release: type = GHOSTTY_SELECTION_GESTURE_EVENT_TYPE_RELEASE
        }
        var event: GhosttySelectionGestureEvent?
        guard ghostty_selection_gesture_event_new(nil, &event, type) == GHOSTTY_SUCCESS, let event else { return }
        defer { ghostty_selection_gesture_event_free(event) }
        var ref = GhosttyGridRef()
        var point = GhosttyPoint()
        point.tag = GHOSTTY_POINT_TAG_VIEWPORT
        point.value.coordinate = GhosttyPointCoordinate(x: UInt16(clamping: max(0, min(column, cols - 1))),
                                                        y: UInt32(clamping: max(0, min(row, rows - 1))))
        let haveRef = ghostty_terminal_grid_ref(terminal, point, &ref) == GHOSTTY_SUCCESS
        if haveRef { _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REF, &ref) }
        if phase != .release {
            var position = GhosttySurfacePosition(x: x, y: y)
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_POSITION, &position)
        }
        if phase == .press {
            var time = timeNanoseconds
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_TIME_NS, &time)
            var interval: UInt64 = 500_000_000
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_INTERVAL_NS, &interval)
            var distance: Double = 6
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_REPEAT_DISTANCE, &distance)
        }
        if phase == .drag {
            var geometry = GhosttySelectionGestureGeometry(columns: UInt32(cols), cell_width: cellWidthPx,
                                                           padding_left: 0, screen_height: UInt32(max(viewHeight, 1)))
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_GEOMETRY, &geometry)
            var rect = rectangle
            _ = ghostty_selection_gesture_event_set(event, GHOSTTY_SELECTION_GESTURE_EVENT_OPT_RECTANGLE, &rect)
        }
        if phase != .release && !haveRef { return }
        var selection = GhosttySelection()
        let r = ghostty_selection_gesture_event(gesture, terminal, event, &selection)
        if r == GHOSTTY_SUCCESS {
            _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
        } else if phase == .press {
            _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
        }
    }

    /// Cmd+A: all visible and scrollback text (TERM-K04).
    public func selectAll() {
        var selection = GhosttySelection()
        if ghostty_terminal_select_all(terminal, &selection) == GHOSTTY_SUCCESS {
            _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, &selection)
        }
    }

    public func clearSelection() {
        _ = ghostty_terminal_set(terminal, GHOSTTY_TERMINAL_OPT_SELECTION, nil)
    }

    public var hasSelection: Bool {
        var selection = GhosttySelection()
        return ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS
    }

    /// The selected text as Ghostty copies it (wrapped lines joined, trailing spaces trimmed), or nil.
    public func selectedText() -> String? {
        var selection = GhosttySelection()
        guard ghostty_terminal_get(terminal, GHOSTTY_TERMINAL_DATA_SELECTION, &selection) == GHOSTTY_SUCCESS else { return nil }
        return format(selection: &selection)
    }

    /// The whole screen with scrollback as plain text (tests, and VoiceOver fallback).
    public func allText() -> String { format(selection: nil) ?? "" }

    private func format(selection: UnsafeMutablePointer<GhosttySelection>?) -> String? {
        var formatter: GhosttyFormatter?
        guard ghostty_formatter_terminal_new(nil, &formatter, terminal) == GHOSTTY_SUCCESS, let formatter else { return nil }
        defer { ghostty_formatter_free(formatter) }
        var emit = GHOSTTY_FORMATTER_FORMAT_PLAIN
        _ = ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_EMIT, &emit)
        var unwrap = true
        _ = ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_UNWRAP, &unwrap)
        if let selection {
            _ = ghostty_formatter_set(formatter, GHOSTTY_FORMATTER_OPT_SELECTION, selection)
        }
        var buf: UnsafeMutablePointer<UInt8>?
        var len = 0
        guard ghostty_formatter_format_alloc(formatter, nil, &buf, &len) == GHOSTTY_SUCCESS else { return nil }
        guard let buf else { return "" }
        defer { ghostty_free(nil, buf, len) }
        return String(decoding: UnsafeBufferPointer(start: buf, count: len), as: UTF8.self)
    }

    // MARK: Mouse input for programs (TERM-K04)

    /// Encodes a mouse event for a program that asked for mouse input; empty when it did not.
    public func encodeMouse(_ action: TerminalMouseAction, button: TerminalMouseButton, modifiers: TerminalModifiers,
                            x: Double, y: Double, viewWidth: Int, viewHeight: Int, anyButtonPressed: Bool) -> [UInt8] {
        guard mouseTracking else { return [] }
        _ = ghostty_mouse_encoder_set_from_terminal(mouseEncoder, terminal)
        var size = GhosttyMouseEncoderSize()
        size.size = MemoryLayout<GhosttyMouseEncoderSize>.size
        size.screen_width = UInt32(max(viewWidth, 1))
        size.screen_height = UInt32(max(viewHeight, 1))
        size.cell_width = cellWidthPx
        size.cell_height = cellHeightPx
        _ = ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_SIZE, &size)
        var pressed = anyButtonPressed
        _ = ghostty_mouse_encoder_set(mouseEncoder, GHOSTTY_MOUSE_ENCODER_OPT_ANY_BUTTON_PRESSED, &pressed)
        switch action {
        case .press: _ = ghostty_mouse_event_set_action(mouseEvent, GHOSTTY_MOUSE_ACTION_PRESS)
        case .release: _ = ghostty_mouse_event_set_action(mouseEvent, GHOSTTY_MOUSE_ACTION_RELEASE)
        case .motion: _ = ghostty_mouse_event_set_action(mouseEvent, GHOSTTY_MOUSE_ACTION_MOTION)
        }
        switch button {
        case .left: _ = ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_LEFT)
        case .right: _ = ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_RIGHT)
        case .middle: _ = ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_MIDDLE)
        case .wheelUp: _ = ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_FOUR)
        case .wheelDown: _ = ghostty_mouse_event_set_button(mouseEvent, GHOSTTY_MOUSE_BUTTON_FIVE)
        case .none: _ = ghostty_mouse_event_clear_button(mouseEvent)
        }
        _ = ghostty_mouse_event_set_mods(mouseEvent, modifiers.subtracting(.command).rawValue)
        _ = ghostty_mouse_event_set_position(mouseEvent, GhosttyMousePosition(x: Float(x), y: Float(y)))
        var out = [UInt8](repeating: 0, count: 64)
        var written = 0
        let r = out.withUnsafeMutableBufferPointer { o in
            ghostty_mouse_encoder_encode(mouseEncoder, mouseEvent, o.baseAddress, o.count, &written)
        }
        guard r == GHOSTTY_SUCCESS else { return [] }
        return Array(out[0..<min(written, out.count)])
    }

    /// Cell widths the emulator gives a text (for an IME preedit overlay and the Tamil width checks, V-SPK-T02-N3).
    public static func graphemeWidths(_ text: String) -> [Int] {
        var widths: [Int] = []
        for cluster in text {
            let cps = cluster.unicodeScalars.map(\.value)
            var total = 0
            cps.withUnsafeBufferPointer { buf in
                var i = 0
                while i < buf.count {
                    var w: UInt8 = 0
                    let used = ghostty_unicode_grapheme_width(buf.baseAddress! + i, buf.count - i, &w)
                    if used == 0 { break }
                    i += used
                    total += Int(w)
                }
            }
            widths.append(total)
        }
        return widths
    }

    /// The libghostty-vt runtime version ("1.1.0").
    public static var libraryVersion: String { String(cString: ghostty_version()) }
}
