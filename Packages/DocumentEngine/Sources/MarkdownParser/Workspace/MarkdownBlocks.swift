// Shared by TaskIndex, HeadingChecker and TagIndex (R6 follow-up): one rule for fenced code and for where front matter ends, so the
// three scanners cannot drift apart.

import Foundation

/// Follows fenced code blocks line by line.
struct FenceTracker {
    private var open: (char: Character, length: Int)?

    /// True while inside a fence (the lines between the two marker lines).
    var isInside: Bool { open != nil }

    /// Feed each line in order. Returns true when this line is a fence marker line (opening or closing); such a line is never content.
    mutating func consume(_ line: String) -> Bool {
        guard let marker = Self.marker(line) else { return false }
        if let current = open {
            if marker.char == current.char, marker.length >= current.length, marker.rest.allSatisfy({ $0 == " " || $0 == "\t" }) { open = nil }
        } else {
            open = (marker.char, marker.length)
        }
        return true
    }

    private static func marker(_ line: String) -> (char: Character, length: Int, rest: Substring)? {
        guard line.prefix(while: { $0 == " " }).count <= 3 else { return nil }
        let body = line.drop { $0 == " " }
        guard let char = body.first, char == "`" || char == "~" else { return nil }
        let run = body.prefix { $0 == char }
        guard run.count >= 3 else { return nil }
        let rest = body.dropFirst(run.count)
        if char == "`", rest.contains("`") { return nil }  // a backtick fence's info text has no backtick
        return (char, run.count, rest)
    }
}

enum MarkdownBlocks {
    /// The number of lines that front matter takes at the top (0 when there is none). A leading BOM is ignored. A `---` block that
    /// never closes is NOT front matter, so the rest of the file is still read.
    static func frontMatterLineCount(_ lines: [String]) -> Int {
        guard var first = lines.first else { return 0 }
        if first.hasPrefix("\u{FEFF}") { first.removeFirst() }
        guard first.trimmingCharacters(in: .whitespaces) == "---" else { return 0 }
        for (i, line) in lines.enumerated().dropFirst() where ["---", "..."].contains(line.trimmingCharacters(in: .whitespaces)) {
            return i + 1
        }
        return 0
    }
}

extension MarkdownBlocks {
    /// The lines of a text; `\n`, `\r\n` and a lone `\r` each end a line. A text that ends with a line break has no extra empty line.
    static func lines(of text: String) -> [String] {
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
        if !current.isEmpty || !out.isEmpty && !text.hasSuffix("\n") && !text.hasSuffix("\r") { out.append(String(current)) }
        return out
    }

    /// The line with every inline code span (backticks included) replaced by spaces of the same scalar count, so nothing in code is read.
    static func maskCodeSpans(_ line: String) -> String {
        let scalars = Array(line.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        while i < scalars.count {
            guard scalars[i] == "`" else { out.append(scalars[i]); i += 1; continue }
            var n = 0
            while i + n < scalars.count, scalars[i + n] == "`" { n += 1 }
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
                for _ in i..<(close + n) { out.append(" ") }
                i = close + n
            } else {
                for _ in 0..<n { out.append("`") }
                i += n
            }
        }
        return String(out)
    }
}
