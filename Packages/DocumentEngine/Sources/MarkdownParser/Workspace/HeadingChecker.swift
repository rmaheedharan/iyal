// R6-10 (FR-DOC-006, FR-DOC-008, AC-DOC-011): the headings of one document with their level and line, and two kinds of warning:
//   - Two headings that make the same link anchor (`#setup`), so a link to one of them is ambiguous.
//   - A heading level that jumps down by more than one step (`#` then `###`).
// Read only and pure: the caller gives the text. Nothing is rewritten.
//
// Rules (checked by `HeadingCheckerTests`):
//   - ATX headings (`#` to `######`, up to three spaces before, a space after, an optional closing run of `#`) and setext headings
//     (a text line followed by `===` or `---`). Not inside front matter or fenced code.
//   - The anchor is the GitHub form: lower case, letters, marks (so Tamil signs stay), numbers, `-` and `_` kept, spaces become `-`,
//     other characters dropped. Two headings with the same anchor give one warning that lists all their lines. An empty anchor is
//     never a duplicate.
//   - A level jump is a heading that is more than one level deeper than the heading before it. The first heading never jumps.
//     Going back up (`###` then `#`) is fine.

import Foundation

public enum HeadingChecker {
    public struct Heading: Sendable, Equatable {
        public let level: Int
        /// 1-based line number of the heading text.
        public let line: Int
        public let text: String
        public let anchor: String
    }

    public enum Warning: Sendable, Equatable {
        /// All headings that make this anchor, in document order (two or more).
        case duplicateAnchor(anchor: String, lines: [Int])
        case levelJump(line: Int, from: Int, to: Int)
    }

    public struct Report: Sendable, Equatable {
        public let headings: [Heading]
        public let warnings: [Warning]
    }

    public static func check(_ text: String) -> Report {
        let headings = headings(in: text)
        var warnings: [Warning] = []
        var byAnchor: [String: [Int]] = [:]
        var order: [String] = []
        for h in headings where !h.anchor.isEmpty {
            if byAnchor[h.anchor] == nil { order.append(h.anchor) }
            byAnchor[h.anchor, default: []].append(h.line)
        }
        for anchor in order {
            if let lines = byAnchor[anchor], lines.count > 1 { warnings.append(.duplicateAnchor(anchor: anchor, lines: lines)) }
        }
        var previous: Int?
        for h in headings {
            if let p = previous, h.level > p + 1 { warnings.append(.levelJump(line: h.line, from: p, to: h.level)) }
            previous = h.level
        }
        return Report(headings: headings, warnings: warnings)
    }

    public static func headings(in text: String) -> [Heading] {
        let lines = splitLines(text)
        var result: [Heading] = []
        var fence: (char: Character, length: Int)?
        var index = 0
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" {
            // Front matter: up to the closing line. An unterminated block is not front matter.
            if let close = lines.dropFirst().firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }) {
                index = close + 1
            }
        }
        while index < lines.count {
            let line = lines[index]
            let number = index + 1
            defer { index += 1 }
            if let marker = fenceMarker(line) {
                if let open = fence {
                    if marker.char == open.char, marker.length >= open.length, marker.rest.allSatisfy({ $0 == " " || $0 == "\t" }) { fence = nil }
                } else {
                    fence = (marker.char, marker.length)
                }
                continue
            }
            if fence != nil { continue }
            if let atx = atxHeading(line) {
                result.append(Heading(level: atx.level, line: number, text: atx.text, anchor: anchor(of: atx.text)))
            } else if index + 1 < lines.count, let level = setextLevel(lines[index + 1]), isSetextText(line) {
                let text = line.trimmingCharacters(in: .whitespaces)
                result.append(Heading(level: level, line: number, text: text, anchor: anchor(of: text)))
                index += 1  // the underline
            }
        }
        return result
    }

    /// The GitHub form of a heading's link anchor.
    public static func anchor(of text: String) -> String {
        var out = ""
        for scalar in text.lowercased().unicodeScalars {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber:
                out.unicodeScalars.append(scalar)
            case .connectorPunctuation where scalar == "_":
                out.unicodeScalars.append(scalar)
            case .dashPunctuation where scalar == "-":
                out.unicodeScalars.append(scalar)
            case .spaceSeparator:
                out.append("-")
            default:
                if scalar == " " || scalar == "\t" { out.append("-") }
            }
        }
        return out
    }

    // MARK: lines

    private static func splitLines(_ text: String) -> [String] {
        var lines: [String] = []
        var current = String.UnicodeScalarView()
        var previousWasCR = false
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                if !previousWasCR { lines.append(String(current)); current = .init() }
                previousWasCR = false
            } else if scalar == "\r" {
                lines.append(String(current)); current = .init()
                previousWasCR = true
            } else {
                current.append(scalar)
                previousWasCR = false
            }
        }
        lines.append(String(current))
        return lines
    }

    private static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    private static func fenceMarker(_ line: String) -> (char: Character, length: Int, rest: Substring)? {
        guard indent(line) <= 3 else { return nil }
        let body = line.drop { $0 == " " }
        guard let char = body.first, char == "`" || char == "~" else { return nil }
        let run = body.prefix { $0 == char }
        guard run.count >= 3 else { return nil }
        let rest = body.dropFirst(run.count)
        if char == "`", rest.contains("`") { return nil }
        return (char, run.count, rest)
    }

    private static func atxHeading(_ line: String) -> (level: Int, text: String)? {
        guard indent(line) <= 3 else { return nil }
        let body = line.drop { $0 == " " }
        let hashes = body.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return nil }
        let rest = body.dropFirst(hashes.count)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // An optional closing run of `#`, separated from the text by a space.
        if let closing = text.range(of: #"(^|[ \t])#+$"#, options: .regularExpression) {
            text = String(text[..<closing.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return (hashes.count, text)
    }

    private static func setextLevel(_ line: String) -> Int? {
        guard indent(line) <= 3 else { return nil }
        let body = line.trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty else { return nil }
        if body.allSatisfy({ $0 == "=" }) { return 1 }
        if body.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    /// A line that can be the text of a setext heading: not blank, not a list item, quote or other block start.
    private static func isSetextText(_ line: String) -> Bool {
        let body = line.trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty, indent(line) <= 3 else { return false }
        if body.hasPrefix(">") || body.hasPrefix("- ") || body.hasPrefix("* ") || body.hasPrefix("+ ") || body.hasPrefix("|") { return false }
        if body.allSatisfy({ $0 == "-" || $0 == "=" || $0 == "*" || $0 == "_" }) { return false }
        return true
    }
}
