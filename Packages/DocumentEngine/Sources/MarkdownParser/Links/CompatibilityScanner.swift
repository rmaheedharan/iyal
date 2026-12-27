// FR-EXP-005 (first part), Markdown profile section 7 point 3 and AC-DOC-004: finds constructs that IYAL keeps as
// they are but that GitHub does not show the same way, and image paths that only work on one machine.
// It only reads bytes and never changes them. Code (fences, code spans) and front matter are skipped.

/// One construct that may look different outside IYAL.
public struct CompatibilityNote: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable {
        /// `[[Page]]` (wiki link): GitHub shows the brackets as text.
        case wikiLink
        /// `%% comment %%` (Obsidian): GitHub shows the comment.
        case obsidianComment
        /// `==marked==`: GitHub shows the equal signs.
        case highlight
        /// `:::note` and other custom containers: GitHub shows them as plain text.
        case directive
        /// `Term` then `: Definition`: GitHub shows a plain paragraph.
        case definitionList
        /// `# Title {#id .class}`: GitHub shows the braces in the heading.
        case headingAttributes
        /// `^[inline footnote]`: GitHub shows it as text.
        case inlineFootnote
        /// An image with a `file://` address or a path that only exists on one computer.
        case localImagePath
    }
    public let kind: Kind
    public let line: Int
    /// The text of the construct, cut to 80 characters.
    public let snippet: String
    /// Byte offset in the document.
    public let offset: Int
    public var id: String { "\(kind.rawValue):\(offset)" }
}

public enum CompatibilityScanner {
    public static func scan(_ source: [UInt8]) -> [CompatibilityNote] {
        guard source.count <= LinkScanner.maxBytes else { return [] }
        let text = LinkScanner.mask(source)
        var notes: [CompatibilityNote] = []
        var lineStart = 0
        var line = 1
        var previousBlank = true
        func note(_ k: CompatibilityNote.Kind, _ from: Int, _ to: Int) {
            let end = min(to, from + 80)
            notes.append(CompatibilityNote(kind: k, line: line, snippet: String(decoding: source[from..<end], as: UTF8.self), offset: from))
        }
        while lineStart <= text.count {
            var lineEnd = lineStart
            while lineEnd < text.count, text[lineEnd] != 0x0A { lineEnd += 1 }
            var end = lineEnd
            while end > lineStart, text[end - 1] == 0x0D || text[end - 1] == 0x20 || text[end - 1] == 0x09 { end -= 1 }
            let l = Array(text[lineStart..<end])
            let blank = l.allSatisfy { $0 == 0x20 || $0 == 0x09 }
            if !blank, l.count <= 10_000 {  // a longer line is not prose; skipped to keep the scan linear
                var first = 0
                while first < l.count, l[first] == 0x20, first < 3 { first += 1 }
                if l[first...].starts(with: Array(":::".utf8)) { note(.directive, lineStart + first, end) }
                else if l[first...].starts(with: [0x3A, 0x20]), !previousBlank { note(.definitionList, lineStart + first, end) }
                if l[first...].first == 0x23, let brace = trailingAttributes(l) { note(.headingAttributes, lineStart + brace, end) }
                for r in pairs(l, open: [0x5B, 0x5B], close: [0x5D, 0x5D], allowSpaces: true) { note(.wikiLink, lineStart + r.lowerBound, lineStart + r.upperBound) }
                for r in pairs(l, open: [0x25, 0x25], close: [0x25, 0x25], allowSpaces: true) { note(.obsidianComment, lineStart + r.lowerBound, lineStart + r.upperBound) }
                for r in pairs(l, open: [0x3D, 0x3D], close: [0x3D, 0x3D], allowSpaces: false) { note(.highlight, lineStart + r.lowerBound, lineStart + r.upperBound) }
                for r in pairs(l, open: [0x5E, 0x5B], close: [0x5D], allowSpaces: true) { note(.inlineFootnote, lineStart + r.lowerBound, lineStart + r.upperBound) }
            }
            previousBlank = blank
            lineStart = lineEnd + 1
            line += 1
        }
        for ref in LinkScanner.scan(source) where ref.kind == .image && isLocalPath(ref.destination) {
            let l = lineNumber(source, ref.range.lowerBound)
            notes.append(CompatibilityNote(kind: .localImagePath, line: l, snippet: String(ref.destination.prefix(80)), offset: ref.range.lowerBound))
        }
        return notes.sorted { ($0.offset, $0.kind.rawValue) < ($1.offset, $1.kind.rawValue) }
    }

    /// Short text for a kind: what GitHub does with it.
    public static func explanation(_ k: CompatibilityNote.Kind) -> String {
        switch k {
        case .wikiLink: return "Wiki link: GitHub shows the double brackets as text."
        case .obsidianComment: return "%% comment %%: GitHub shows the comment text."
        case .highlight: return "==marked text==: GitHub shows the equal signs."
        case .directive: return "Custom container (:::): GitHub shows it as plain text."
        case .definitionList: return "Definition list: GitHub shows a plain paragraph."
        case .headingAttributes: return "Heading attributes {#id}: GitHub shows the braces."
        case .inlineFootnote: return "Inline footnote ^[...]: GitHub shows it as text."
        case .localImagePath: return "Image path that only works on this computer."
        }
    }

    /// `file://`, a drive letter, or a home or volume path.
    static func isLocalPath(_ d: String) -> Bool {
        let s = d.lowercased()
        if s.hasPrefix("file:") { return true }
        for p in ["/users/", "/home/", "/volumes/", "/private/", "/tmp/"] where s.hasPrefix(p) { return true }
        let u = Array(s.utf8)
        return u.count > 2 && u[1] == 0x3A && (u[2] == 0x5C || u[2] == 0x2F) && u[0] >= 0x61 && u[0] <= 0x7A  // C:\ or C:/
    }

    /// The index of a closing `{#id .class}` at the end of a heading line, or nil.
    static func trailingAttributes(_ l: [UInt8]) -> Int? {
        guard l.last == 0x7D, let open = l.lastIndex(of: 0x7B), open + 2 < l.count else { return nil }
        let c = l[open + 1]
        return (c == 0x23 || c == 0x2E || c == 0x3A) && !l[(open + 1)..<(l.count - 1)].contains(0x7B) ? open : nil
    }

    /// Ranges from `open` to the next `close` on one line, with something inside. Unless `allowSpaces`, the text just
    /// inside both ends is not a space (`==a==`, not `== a ==`).
    static func pairs(_ l: [UInt8], open: [UInt8], close: [UInt8], allowSpaces: Bool) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var i = 0
        while i + open.count <= l.count {
            if l[i..<(i + open.count)].elementsEqual(open) {
                if open == [0x3D, 0x3D], i + 2 < l.count, l[i + 2] == 0x3D { i += 3; continue }  // ===
                let from = i + open.count
                var j = from
                var found: Int?
                while j + close.count <= l.count {
                    if l[j..<(j + close.count)].elementsEqual(close) { found = j; break }
                    j += 1
                }
                if found == nil { break }  // no closing mark: no later opening mark has one either
                if let f = found, f > from, allowSpaces || (l[from] != 0x20 && l[f - 1] != 0x20) {
                    out.append(i..<(f + close.count))
                    i = f + close.count
                    continue
                }
            }
            i += 1
        }
        return out
    }

    private static func lineNumber(_ s: [UInt8], _ offset: Int) -> Int {
        var n = 1
        for b in s[0..<min(offset, s.count)] where b == 0x0A { n += 1 }
        return n
    }
}
