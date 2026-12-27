// FR-EXP-005 / profile section 7 point 3 (diagnostics, P1): which parts of the open Markdown file will not look the same
// on GitHub.
//
// It reads the text only and never changes a byte. IYAL keeps these constructs exactly as written (profile section 4);
// the notice only tells the user that GitHub shows them as plain text, or removes them. Fenced code, inline code and
// front matter are skipped.
import Foundation

struct CompatibilityIssue: Equatable, Identifiable, Sendable {
    enum Kind: String, Sendable {
        case wikiLink, obsidianComment, highlight, container, definitionList, headingAttributes, inlineFootnote, unsafeHTML
    }
    let kind: Kind
    /// Line number, counting from 1.
    let line: Int
    /// UTF-16 offset of the first character of the line (what `NSRange` uses).
    let location: Int
    /// The matching text, shortened.
    let excerpt: String

    var id: String { "\(line):\(kind.rawValue)" }

    /// What happens on GitHub, in plain words.
    var message: String {
        switch kind {
        case .wikiLink: return "Wiki link: GitHub shows the double brackets as plain text."
        case .obsidianComment: return "Obsidian comment: GitHub shows it as plain text."
        case .highlight: return "Highlight: GitHub shows the equal signs as plain text."
        case .container: return "Container (:::): GitHub shows the colons as plain text."
        case .definitionList: return "Definition list: GitHub shows the colon as plain text."
        case .headingAttributes: return "Heading attributes: GitHub shows the curly brackets as plain text."
        case .inlineFootnote: return "Inline footnote: GitHub shows it as plain text."
        case .unsafeHTML: return "HTML that GitHub removes (script, iframe, style, form)."
        }
    }
}

enum CompatibilityScanner {
    /// Above this many UTF-16 units nothing is scanned (the same idea as the outline).
    static let maxUnits = 5_000_000
    static let maxIssues = 500

    static func issues(in text: String) -> [CompatibilityIssue] {
        let units = Array(text.utf16)
        guard units.count <= maxUnits else { return [] }
        var result: [CompatibilityIssue] = []

        // Split into lines on LF; a CR before the LF is dropped from the line.
        var lines: [(start: Int, text: String)] = []
        var start = 0
        var i = 0
        while i < units.count {
            let u = units[i]
            // LF ends a line; so does a CR that is not followed by LF (an old Mac file). CR LF is one break.
            if u == 10 || (u == 13 && !(i + 1 < units.count && units[i + 1] == 10)) {
                lines.append((start, string(units, start, i)))
                start = i + 1
            }
            i += 1
        }
        lines.append((start, string(units, start, units.count)))

        var index = 0
        if let first = lines.first, first.text.trimmingCharacters(in: .whitespaces) == "---",
           let close = lines.dropFirst().firstIndex(where: {
               let t = $0.text.trimmingCharacters(in: .whitespaces); return t == "---" || t == "..."
           }) {
            index = close + 1
        }

        var fence: (marker: Character, length: Int)?
        var previousBlank = true
        while index < lines.count, result.count < maxIssues {
            let (location, raw) = lines[index]
            defer { index += 1 }
            if let open = fence {
                if closes(raw, open) { fence = nil; previousBlank = true }  // after a code block a `: text` starts a paragraph
                continue
            }
            if let opened = opens(raw) { fence = opened; previousBlank = false; continue }
            let blank = raw.trimmingCharacters(in: .whitespaces).isEmpty
            defer { previousBlank = blank }
            if blank { continue }

            func add(_ kind: CompatibilityIssue.Kind, _ excerpt: String) {
                result.append(CompatibilityIssue(kind: kind, line: index + 1, location: location,
                                                 excerpt: String(excerpt.prefix(60))))
            }
            let line = blankOutCode(raw)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix(":::") { add(.container, trimmed) }
            if trimmed.hasPrefix(": "), !previousBlank { add(.definitionList, trimmed) }
            if let hit = firstMatch(#"\[\[[^\]\n]+\]\]"#, in: line) { add(.wikiLink, hit) }
            if let hit = firstMatch(#"%%[^%\n]+%%"#, in: line) { add(.obsidianComment, hit) }
            if let hit = firstMatch(#"==[^=\s][^=\n]*[^=\s]==|==[^=\s]=="#, in: line) { add(.highlight, hit) }
            if let hit = firstMatch(#"\^\[[^\]\n]+\]"#, in: line) { add(.inlineFootnote, hit) }
            if trimmed.hasPrefix("#"), let hit = firstMatch(#"\s\{[#.][^}\n]*\}\s*$"#, in: line) {
                add(.headingAttributes, hit.trimmingCharacters(in: .whitespaces))
            }
            if let hit = firstMatch(#"(?i)<\s*(script|iframe|style|form|object|embed)\b"#, in: line) { add(.unsafeHTML, hit) }
        }
        return result
    }

    // MARK: Pieces

    private static func string(_ units: [UInt16], _ from: Int, _ to: Int) -> String {
        var end = to
        if end > from, units[end - 1] == 13 { end -= 1 }
        return String(decoding: units[from..<end], as: UTF16.self)
    }

    private static func opens(_ line: String) -> (marker: Character, length: Int)? {
        let rest = line.drop(while: { $0 == " " })
        guard let marker = rest.first, marker == "`" || marker == "~" else { return nil }
        let run = rest.prefix(while: { $0 == marker })
        guard run.count >= 3 else { return nil }
        if marker == "`", rest.dropFirst(run.count).contains("`") { return nil }
        return (marker, run.count)
    }

    private static func closes(_ line: String, _ open: (marker: Character, length: Int)) -> Bool {
        let rest = line.drop(while: { $0 == " " })
        let run = rest.prefix(while: { $0 == open.marker })
        return run.count >= open.length && rest.dropFirst(run.count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// Replaces the text inside inline code spans with spaces, so `[[x]]` in code is not reported.
    private static func blankOutCode(_ line: String) -> String {
        guard line.contains("`") else { return line }
        var out = ""
        var inCode = false
        for ch in line {
            if ch == "`" { inCode.toggle(); out.append(ch) } else { out.append(inCode ? " " : ch) }
        }
        return out
    }

    /// Compiled once (the patterns are fixed), so a big file does not compile them for every line.
    private static let regexes: [String: NSRegularExpression] = {
        var table: [String: NSRegularExpression] = [:]
        for pattern in patterns { table[pattern] = try? NSRegularExpression(pattern: pattern) }
        return table
    }()

    private static let patterns = [
        #"\[\[[^\]\n]+\]\]"#, #"%%[^%\n]+%%"#, #"==[^=\s][^=\n]*[^=\s]==|==[^=\s]=="#, #"\^\[[^\]\n]+\]"#,
        #"\s\{[#.][^}\n]*\}\s*$"#, #"(?i)<\s*(script|iframe|style|form|object|embed)\b"#,
    ]

    private static func firstMatch(_ pattern: String, in line: String) -> String? {
        guard let regex = regexes[pattern] else { return nil }
        let range = NSRange(line.startIndex..., in: line)
        guard let match = regex.firstMatch(in: line, range: range), let r = Range(match.range, in: line) else { return nil }
        return String(line[r])
    }
}
