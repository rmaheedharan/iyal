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
