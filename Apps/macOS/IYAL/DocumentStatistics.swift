// PREVIEW-4: words, characters and reading time of the open Markdown file, shown at the bottom of the preview pane.
//
// Reads text only. Front matter, fenced code (Mermaid too) and HTML comments are left out, and the Markdown marks of
// headings, lists, quotes, links and images are not counted as words. Words are runs of letters and digits, so Tamil,
// accented and emoji text count the way a reader sees them.
import Foundation

struct DocumentStatistics: Equatable, Sendable {
    let words: Int
    /// Characters of the prose, without the Markdown marks and without line breaks.
    let characters: Int

    /// Reading time at 200 words a minute, rounded up, at least 1 for any text.
    var readingMinutes: Int { words == 0 ? 0 : max(1, (words + 199) / 200) }

    static let maxUnits = 5_000_000

    static func of(_ text: String) -> DocumentStatistics {
        guard text.utf16.count <= maxUnits else { return DocumentStatistics(words: 0, characters: 0) }
        var words = 0
        var characters = 0
        var inFence: (marker: Character, length: Int)?
        var first = true
        var inFrontMatter = false
        var inComment = false

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            var line = String(rawLine)
            defer { first = false }
            if first, line.trimmingCharacters(in: .whitespaces) == "---" { inFrontMatter = true; continue }
            if inFrontMatter {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t == "---" || t == "..." { inFrontMatter = false }
                continue
            }
            if let open = inFence {
                let rest = line.drop(while: { $0 == " " })
                let run = rest.prefix(while: { $0 == open.marker })
                if run.count >= open.length, rest.dropFirst(run.count).allSatisfy({ $0 == " " || $0 == "\t" }) { inFence = nil }
                continue
            }
            let lead = line.drop(while: { $0 == " " })
            if let marker = lead.first, marker == "`" || marker == "~" {
                let run = lead.prefix(while: { $0 == marker })
                if run.count >= 3, !(marker == "`" && lead.dropFirst(run.count).contains("`")) {
                    inFence = (marker, run.count)
                    continue
                }
            }
            // HTML comments, also over several lines.
            while true {
                if inComment {
                    guard let end = line.range(of: "-->") else { line = ""; break }
                    line = String(line[end.upperBound...])
                    inComment = false
                } else if let start = line.range(of: "<!--") {
                    if let end = line[start.upperBound...].range(of: "-->") {
                        line.removeSubrange(start.lowerBound..<end.upperBound)
                    } else {
                        line = String(line[..<start.lowerBound])
                        inComment = true
                        break
                    }
                } else { break }
            }
            line = strippingMarks(line)
            var inWord = false
            for ch in line {
                if ch.isLetter || ch.isNumber || ch.unicodeScalars.contains(where: { $0.properties.generalCategory == .nonspacingMark || $0.properties.generalCategory == .spacingMark }) {
                    if !inWord { words += 1; inWord = true }
                    characters += 1
                } else {
                    inWord = false
                    if !ch.isWhitespace { characters += 1 }
                }
            }
        }
        return DocumentStatistics(words: words, characters: characters)
    }

    /// Removes the line start marks (`#`, `>`, bullets, numbers, task boxes) and the targets of links and images.
    private static func strippingMarks(_ line: String) -> String {
        var s = Substring(line)
        while let c = s.first, c == " " || c == ">" || c == "\t" { s = s.dropFirst() }
        if s.first == "#" {
            let rest = s.drop(while: { $0 == "#" })
            if rest.isEmpty || rest.first == " " { s = rest }
        } else if let c = s.first, "-*+".contains(c), s.dropFirst().first == " " {
            s = s.dropFirst()
        } else {
            let digits = s.prefix(while: { $0.isASCII && $0.isNumber })
            let after = s.dropFirst(digits.count)
            if (1...9).contains(digits.count), let d = after.first, d == "." || d == ")", after.dropFirst().first == " " {
                s = after.dropFirst()
            }
        }
        var text = String(s.drop(while: { $0 == " " }))
        for box in ["[ ] ", "[x] ", "[X] "] where text.hasPrefix(box) { text = String(text.dropFirst(4)) }
        // `](target)` of a link or image: keep the visible text, drop the target.
        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index...].hasPrefix("]("), let close = text[index...].firstIndex(of: ")") {
                index = text.index(after: close)
                continue
            }
            out.append(text[index])
            index = text.index(after: index)
        }
        return out
    }
}
