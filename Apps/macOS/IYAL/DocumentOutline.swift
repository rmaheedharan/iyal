// FR-DOC-006 (Document outline and section navigation): the list of headings of the open Markdown file.
//
// Reads the text only. It never changes a byte. It finds ATX headings (`# Title` to `###### Title`) in one pass and
// skips front matter and fenced code (so a `# comment` inside a code block or a Mermaid fence is not a heading).
// Not listed on purpose: underlined (setext) headings, and headings inside quotes or list items.
import Foundation

/// One heading of the document.
struct OutlineItem: Equatable, Identifiable, Sendable {
    /// 1 for `#` to 6 for `######`.
    let level: Int
    /// The heading text without the `#` marks and without a closing `#` run.
    let title: String
    /// UTF-16 offset of the first character of the heading line in the text (what `NSRange` uses).
    let location: Int
    /// Line number, counting from 1.
    let line: Int

    var id: Int { location }

    /// What the list shows when the heading has no text (`#` alone).
    var displayTitle: String { title.isEmpty ? "Untitled heading" : title }
}

enum DocumentOutline {
    /// Above this many UTF-16 units the outline is not built (the same idea as the editor's plain-text limit).
    static let maxUnits = 5_000_000

    /// The headings of `text`, in document order. Linear in the text size.
    static func items(in text: String) -> [OutlineItem] {
        let units = Array(text.utf16)
        guard units.count <= maxUnits else { return [] }
        let lines = splitLines(units)
        var result: [OutlineItem] = []
        var index = 0

        // Front matter: the first line is `---` and a later line is `---` or `...`. Without a closer it is not front matter.
        if let first = lines.first, isFrontMatterOpener(units, first) {
            if let close = lines.dropFirst().firstIndex(where: { isFrontMatterCloser(units, $0) }) {
                index = close + 1
            }
        }

        var fence: (marker: UInt16, length: Int)?
        while index < lines.count {
            let line = lines[index]
            defer { index += 1 }
            if let open = fence {
                if closesFence(units, line, marker: open.marker, length: open.length) { fence = nil }
                continue
            }
            if let opened = fenceOpening(units, line) {
                fence = opened
                continue
            }
            if let heading = atxHeading(units, line) {
                result.append(OutlineItem(level: heading.level, title: heading.title,
                                          location: line.start, line: index + 1))
            }
        }
        return result
    }

    // MARK: Lines

    /// A line: its UTF-16 range without the line break.
    private struct Line { let start: Int; let end: Int }

    private static func splitLines(_ units: [UInt16]) -> [Line] {
        var lines: [Line] = []
        var start = 0
        var i = 0
        while i < units.count {
            let u = units[i]
            if u == 0x0A || u == 0x0D {
                lines.append(Line(start: start, end: i))
                if u == 0x0D, i + 1 < units.count, units[i + 1] == 0x0A { i += 1 }
                start = i + 1
            }
            i += 1
        }
        if start < units.count { lines.append(Line(start: start, end: units.count)) }
        return lines
    }

    private static let space: UInt16 = 0x20, tab: UInt16 = 0x09
    private static let hash: UInt16 = 0x23, backtick: UInt16 = 0x60, tilde: UInt16 = 0x7E
    private static let dash: UInt16 = 0x2D, dot: UInt16 = 0x2E

    /// Position after up to three spaces of indent, or nil when the indent is four or more.
    private static func contentStart(_ units: [UInt16], _ line: Line) -> Int? {
        var p = line.start
        while p < line.end, units[p] == space, p - line.start < 4 { p += 1 }
        return p - line.start <= 3 ? p : nil
    }

    private static func onlyBlanks(_ units: [UInt16], from: Int, to: Int) -> Bool {
        var p = from
        while p < to { if units[p] != space && units[p] != tab { return false }; p += 1 }
        return true
    }

    // MARK: Front matter

    private static func isFrontMatterOpener(_ units: [UInt16], _ line: Line) -> Bool {
        var start = line.start
        if start < line.end, units[start] == 0xFEFF { start += 1 }   // a byte order mark in front of the first line
        guard line.end - start >= 3, units[start] == dash, units[start + 1] == dash, units[start + 2] == dash else { return false }
        return onlyBlanks(units, from: start + 3, to: line.end)
    }

    private static func isFrontMatterCloser(_ units: [UInt16], _ line: Line) -> Bool {
        guard line.end - line.start >= 3 else { return false }
        let a = units[line.start]
        guard (a == dash || a == dot), units[line.start + 1] == a, units[line.start + 2] == a else { return false }
        return onlyBlanks(units, from: line.start + 3, to: line.end)
    }

    // MARK: Fences

    private static func fenceOpening(_ units: [UInt16], _ line: Line) -> (marker: UInt16, length: Int)? {
        guard let p = contentStart(units, line), p < line.end else { return nil }
        let marker = units[p]
        guard marker == backtick || marker == tilde else { return nil }
        var q = p
        while q < line.end, units[q] == marker { q += 1 }
        let length = q - p
        guard length >= 3 else { return nil }
        // A backtick fence's info string cannot hold a backtick (then it is inline code, not a fence).
        if marker == backtick {
            var r = q
            while r < line.end { if units[r] == backtick { return nil }; r += 1 }
        }
        return (marker, length)
    }

    private static func closesFence(_ units: [UInt16], _ line: Line, marker: UInt16, length: Int) -> Bool {
        guard let p = contentStart(units, line), p < line.end, units[p] == marker else { return false }
        var q = p
        while q < line.end, units[q] == marker { q += 1 }
        return q - p >= length && onlyBlanks(units, from: q, to: line.end)
    }

    // MARK: Headings

    private static func atxHeading(_ units: [UInt16], _ line: Line) -> (level: Int, title: String)? {
        guard var p = contentStart(units, line), p < line.end, units[p] == hash else { return nil }
        var level = 0
        while p < line.end, units[p] == hash { level += 1; p += 1 }
        guard level <= 6 else { return nil }
        // After the marks comes a space or tab, or the line ends (`#` alone is an empty heading).
        if p < line.end, units[p] != space, units[p] != tab { return nil }
        var start = p
        var end = line.end
        while start < end, units[start] == space || units[start] == tab { start += 1 }
        while end > start, units[end - 1] == space || units[end - 1] == tab { end -= 1 }
        // A closing run of `#` counts only when it follows a space or tab, or is the whole text.
        var closeStart = end
        while closeStart > start, units[closeStart - 1] == hash { closeStart -= 1 }
        if closeStart < end, closeStart == start || units[closeStart - 1] == space || units[closeStart - 1] == tab {
            end = closeStart
            while end > start, units[end - 1] == space || units[end - 1] == tab { end -= 1 }
        }
        let title = String(decoding: units[start..<end], as: UTF16.self)
        return (level, title)
    }
}

/// Lets the outline ask the editor to move to a place. The editor sets `reveal` when its view is made.
@MainActor
final class OutlineController {
    /// Moves the caret to the UTF-16 offset, scrolls it into view and gives the editor the keyboard focus.
    var reveal: (@MainActor (Int) -> Void)?

    /// A caret place that waits for the editor to load the text of a file that was just opened (FINDWS-F4).
    private var pending: Int?
    private var pendingGeneration = 0

    /// Moves the caret to `offset` as soon as the editor has loaded the new text (`textLoaded`). When no load comes (a file
    /// with the same text as the one shown), it moves after `fallback`, so the request is never lost or kept for a later file.
    func revealWhenLoaded(_ offset: Int, fallback: Duration = .milliseconds(500)) {
        pending = offset
        pendingGeneration += 1
        let generation = pendingGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: fallback)
            guard let self, self.pending != nil, self.pendingGeneration == generation else { return }
            self.textLoaded()
        }
    }

    /// The editor has put a new text into its view: a waiting request is carried out now.
    func textLoaded() {
        guard let offset = pending else { return }
        pending = nil
        reveal?(offset)
    }
}
