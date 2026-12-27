// FR-DOC-002 / AC-DOC-009: three small helpers that make writing faster. All are pure text in, one edit out
// (`FormatEdit`); the editor applies each as an ordinary typed change (undo, Edited mark and autosave see typing).
//   - Surround: with text selected on one line, typing `*`, `_`, a backtick, `~`, `[` or `(` wraps the selection
//     (`[` and `(` add the closing mark) instead of replacing it.
//   - Paste a link: pasting one web address over selected text on one line makes `[text](address)`. The address is
//     never fetched; nothing leaves the Mac.
//   - Next and previous heading: where Opt+Cmd+Down and Opt+Cmd+Up put the caret (the outline's headings).
import Foundation

enum SmartTyping {
    private typealias F = MarkdownFormatter

    private static let pairs: [String: (open: String, close: String)] = [
        "*": ("*", "*"), "_": ("_", "_"), "`": ("`", "`"), "~": ("~", "~"), "[": ("[", "]"), "(": ("(", ")"),
    ]

    private static func isOneLine(_ ns: NSString, _ range: NSRange) -> Bool {
        var i = range.location
        while i < range.location + range.length { if F.isBreak(ns.character(at: i)) { return false }; i += 1 }
        return true
    }

    private static func valid(_ ns: NSString, _ selection: NSRange) -> Bool {
        selection.location != NSNotFound && selection.location >= 0 && selection.length > 0
            && selection.location + selection.length <= ns.length
    }

    /// The edit for typing `typed` over a selection, or nil when typing should replace the selection as usual.
    static func surround(_ typed: String, in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard let pair = pairs[typed], valid(ns, selection), isOneLine(ns, selection),
              !AutomaticTextGuard.isGuarded(ns, caret: selection.location) else { return nil }   // not in code or front matter
        let text = ns.substring(with: selection)
        let replacement = pair.open + text + pair.close
        return FormatEdit(range: selection, replacement: replacement,
                          selection: NSRange(location: selection.location + pair.open.utf16.count, length: selection.length))
            .minimized(in: ns)
    }

    /// True for one web or mail address and nothing else (no blanks, no line break).
    static func isSingleAddress(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("mailto:"),
              !trimmed.hasSuffix("://"), !trimmed.hasSuffix(":"), trimmed.count > 7, !trimmed.contains(where: { $0.isWhitespace || $0 == "(" || $0 == ")" || $0 == "<" || $0 == ">" })
        else { return false }
        return true
    }

    /// The edit for pasting `pasted` over a selection: `[selected text](address)`, or nil for a normal paste.
    static func pasteLink(_ pasted: String, in ns: NSString, selection: NSRange) -> FormatEdit? {
        guard isSingleAddress(pasted), valid(ns, selection), isOneLine(ns, selection),
              !AutomaticTextGuard.isGuarded(ns, caret: selection.location) else { return nil }
        let text = ns.substring(with: selection)
        // Brackets in the text would break the link: paste the address as it is.
        guard !text.contains("["), !text.contains("]"), !isSingleAddress(text), !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let address = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacement = "[\(text)](\(address))"
        return FormatEdit(range: selection, replacement: replacement,
                          selection: NSRange(location: selection.location + replacement.utf16.count, length: 0))
            .minimized(in: ns)
    }

    /// The offset of the next (or previous) heading of `text` from `caret`, or nil when there is none that way.
    static func heading(next: Bool, from caret: Int, in text: String) -> Int? {
        let items = DocumentOutline.items(in: text)
        if next { return items.first { $0.location > caret }?.location }
        return items.last { $0.location < caret }?.location
    }
}
