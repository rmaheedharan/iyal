// R6-12 (FR-WS-007, AC-IO-001): a map from tag to the files that have it, built from the `tags` of the front matter (R6-11) and from
// `#tag` words in the text. Read only and pure: the caller gives the texts; no tag file is written and nothing is kept.
//
// What counts as an inline tag (checked by `TagIndexTests`):
//   - `#` at the start of a line's text or after a space, a tab or an opening bracket `(` `[` (but not the `(` of a link target), then
//     letters, marks (so Tamil signs stay), numbers, `_`, `-` or `/`. A tag of only digits (`#12`) is not a tag.
//   - Not a heading (`# Title`, `## Title`), not inside a fenced code block or an inline code span, not in front matter,
//     not a URL fragment (`http://x/#top`, `a.md#section`, `[x](#anchor)`), not an HTML entity (`&#39;`).
//   - Tags are the same ignoring case; the spelling of the first one found is shown. A leading `#` in a front matter tag is dropped.
//   - Files are listed in the order given, once each, however many times a file has the tag.

import Foundation

public enum TagIndex {
    public struct Document: Sendable, Equatable {
        public let path: String
        public let text: String
        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    public struct Entry: Sendable, Equatable {
        /// The tag as first written, without `#`.
        public let tag: String
        public let files: [String]
    }

    /// All tags, sorted by tag name (ignoring case), each with the files that have it.
    public static func index(_ documents: [Document]) -> [Entry] {
        var display: [String: String] = [:]
        var files: [String: [String]] = [:]
        for doc in documents {
            for tag in tags(in: doc.text) {
                let key = fold(tag)
                if display[key] == nil { display[key] = tag }
                if files[key]?.contains(doc.path) != true { files[key, default: []].append(doc.path) }
            }
        }
        return display.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { Entry(tag: display[$0]!, files: files[$0]!) }
    }

    /// The files that have `tag` (any case), in the order of `index`.
    public static func files(for tag: String, in entries: [Entry]) -> [String] {
        entries.first { fold($0.tag) == fold(tag.hasPrefix("#") ? String(tag.dropFirst()) : tag) }?.files ?? []
    }

    /// The tags of one document, in order of appearance, front matter first. May repeat.
    public static func tags(in text: String) -> [String] {
        var result: [String] = []
        var body = text
        if let fm = FrontMatterReader.read(text) {
            result += fm.tags.map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }.filter { !$0.isEmpty }
            body = bodyAfter(line: fm.endLine, in: text)
        }
        var fence: (char: Character, length: Int)?
        for line in lines(of: body) {
            if let marker = fenceMarker(line) {
                if let open = fence {
                    if marker.char == open.char, marker.length >= open.length, marker.rest.allSatisfy({ $0 == " " || $0 == "\t" }) { fence = nil }
                } else {
                    fence = (marker.char, marker.length)
                }
                continue
            }
            if fence != nil || isHeading(line) { continue }
            result += inlineTags(in: line)
        }
        return result
    }

    // MARK: inline tags

    private static func inlineTags(in line: String) -> [String] {
        let scalars = Array(maskCodeSpans(line).unicodeScalars)
        var found: [String] = []
        var i = 0
        while i < scalars.count {
            guard scalars[i] == "#", startsATag(scalars, at: i) else { i += 1; continue }
            var j = i + 1
            while j < scalars.count, isTagScalar(scalars[j]) { j += 1 }
            var tag = String.UnicodeScalarView()
            tag.append(contentsOf: scalars[(i + 1)..<j])
            let text = String(tag)
            // A trailing `-` or `/` is punctuation, not part of the tag.
            let trimmed = String(text.reversed().drop { $0 == "-" || $0 == "/" }.reversed())
            if !trimmed.isEmpty, !trimmed.allSatisfy(\.isNumber) { found.append(trimmed) }
            i = j
        }
        return found
    }

    private static func startsATag(_ s: [Unicode.Scalar], at i: Int) -> Bool {
        guard i + 1 < s.count, isTagScalar(s[i + 1]) else { return false }
        if i == 0 { return true }
        let before = s[i - 1]
        if before == " " || before == "\t" { return true }
        if before == "[" { return true }
        if before == "(" { return !(i >= 2 && s[i - 2] == "]") }  // `](#anchor)` is a link target
        return false
    }

    private static func isTagScalar(_ s: Unicode.Scalar) -> Bool {
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return s == "_" || s == "-" || s == "/"
        }
    }

    /// Replaces the inside of inline code spans (and the backticks) with spaces of one scalar each, so a `#word` in code is not seen.
    private static func maskCodeSpans(_ line: String) -> String {
        var out = String.UnicodeScalarView()
        let scalars = Array(line.unicodeScalars)
        var i = 0
        while i < scalars.count {
            if scalars[i] == "`" {
                var n = 0
                while i + n < scalars.count, scalars[i + n] == "`" { n += 1 }
                // The closing run must have the same length.
                var k = i + n
                var close: Int?
                while k < scalars.count {
                    if scalars[k] == "`" {
                        var m = 0
                        while k + m < scalars.count, scalars[k + m] == "`" { m += 1 }
                        if m == n { close = k; break }
                        k += m
                    } else { k += 1 }
                }
                if let close {
                    for _ in i..<(close + n) { out.append("\u{1}") }  // not a tag scalar, not a space
                    i = close + n
                    continue
                }
                for _ in 0..<n { out.append("`") }
                i += n
                continue
            }
            out.append(scalars[i])
            i += 1
        }
        return String(out)
    }

    // MARK: lines

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil) }

    private static func bodyAfter(line endLine: Int, in text: String) -> String {
        Array(lines(of: text).dropFirst(endLine)).joined(separator: "\n")
    }

    private static func lines(of text: String) -> [String] {
        var out: [String] = []
        var current = String.UnicodeScalarView()
        var previousWasCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                if !previousWasCR { out.append(String(current)); current = .init() }
                previousWasCR = false
            } else if scalar == "\r" {
                out.append(String(current)); current = .init()
                previousWasCR = true
            } else {
                current.append(scalar)
                previousWasCR = false
            }
        }
        out.append(String(current))
        return out
    }

    private static func isHeading(_ line: String) -> Bool {
        guard line.prefix(while: { $0 == " " }).count <= 3 else { return false }
        let body = line.drop { $0 == " " }
        let hashes = body.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return false }
        let rest = body.dropFirst(hashes.count)
        return rest.isEmpty || rest.first == " " || rest.first == "\t"
    }

    private static func fenceMarker(_ line: String) -> (char: Character, length: Int, rest: Substring)? {
        guard line.prefix(while: { $0 == " " }).count <= 3 else { return nil }
        let body = line.drop { $0 == " " }
        guard let char = body.first, char == "`" || char == "~" else { return nil }
        let run = body.prefix { $0 == char }
        guard run.count >= 3 else { return nil }
        let rest = body.dropFirst(run.count)
        if char == "`", rest.contains("`") { return nil }
        return (char, run.count, rest)
    }
}
