// R7-07 (FR-DOC-005, FR-DOC-004, AC-DOC-004): checks the footnotes of ONE document. Read only: nothing is changed.
//
// Findings (each has its line):
//   - `undefined`: `[^a]` is used but no `[^a]: ...` defines it. The line is the first use.
//   - `unused`: `[^a]: ...` is defined but never used. The line is the definition.
//   - `duplicate`: `[^a]: ...` is defined again. The line is the later definition; `firstLine` is the first one.
//
// Rules (checked by `FootnoteCheckerTests`):
//   - A definition starts a line (up to 3 spaces) with `[^label]:`. A use is `[^label]` anywhere else, also inside another definition.
//   - Labels are compared without regard to case and width: `[^A]` uses `[^a]`.
//   - Not read: front matter, fenced code, indented code, inline code spans, and an escaped `\[^a]`.
//   - A label has no space and no `]`; `[^]` and `[^ a]` are not footnotes.
//   - Findings are ordered by line, then by label.

import Foundation

public enum FootnoteChecker {
    public enum Kind: Sendable, Equatable { case undefined, unused, duplicate }

    public struct Finding: Sendable, Equatable {
        public let kind: Kind
        /// The label as written (first spelling).
        public let label: String
        /// 1-based line.
        public let line: Int
        /// For `duplicate`: the line of the first definition.
        public let firstLine: Int?
    }

    public static func check(_ text: String) -> [Finding] {
        var lines = MarkdownBlocks.lines(of: text)
        if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }
        let skip = MarkdownBlocks.frontMatterLineCount(lines)
        var fence = FenceTracker()
        var definitions: [String: [Int]] = [:]  // key -> lines
        var spelling: [String: String] = [:]
        var firstUse: [String: Int] = [:]
        var previousBlank = true
        var inDefinition = false  // the lines just above belong to a definition (its body may continue indented)
        for (index, line) in lines.enumerated() where index >= skip {
            let number = index + 1
            if fence.consume(line) || fence.isInside { previousBlank = false; continue }
            let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
            let indent = line.prefix { $0 == " " }.count
            if blank { previousBlank = true; continue }  // a definition may go on after one blank line
            defer { previousBlank = false }
            if indent >= 4, previousBlank, !inDefinition { continue }  // indented code
            var rest = Substring(line)
            if indent <= 3, let def = definitionStart(line) {
                let key = fold(def.label)
                definitions[key, default: []].append(number)
                if spelling[key] == nil { spelling[key] = def.label }
                rest = Substring(line.dropFirst(def.bodyStart))
                inDefinition = true
            } else if indent < 4 || !inDefinition {
                inDefinition = false
            }
            for label in uses(in: String(rest)) {
                let key = fold(label)
                if spelling[key] == nil { spelling[key] = label }
                if firstUse[key] == nil { firstUse[key] = number }
            }
        }
        var findings: [Finding] = []
        for (key, line) in firstUse where definitions[key] == nil {
            findings.append(Finding(kind: .undefined, label: spelling[key] ?? key, line: line, firstLine: nil))
        }
        for (key, defLines) in definitions {
            if firstUse[key] == nil {
                findings.append(Finding(kind: .unused, label: spelling[key] ?? key, line: defLines[0], firstLine: nil))
            }
            for later in defLines.dropFirst() {
                findings.append(Finding(kind: .duplicate, label: spelling[key] ?? key, line: later, firstLine: defLines[0]))
            }
        }
        return findings.sorted { ($0.line, $0.label, $0.kind.order) < ($1.line, $1.label, $1.kind.order) }
    }

    // MARK: one line

    /// `[^label]:` at the start of a line. `bodyStart` is the offset (in scalars) just after the colon.
    private static func definitionStart(_ line: String) -> (label: String, bodyStart: Int)? {
        let s = Array(line.unicodeScalars)
        var i = 0
        while i < s.count, s[i] == " " { i += 1 }
        guard i + 2 < s.count, s[i] == "[", s[i + 1] == "^" else { return nil }
        guard let (name, end) = readLabel(in: s, from: i + 2), end + 1 < s.count, s[end + 1] == ":" else { return nil }
        // `bodyStart` counts Characters of the String, so rebuild it from the scalars before the body.
        var prefix = String.UnicodeScalarView()
        prefix.append(contentsOf: s[0...(end + 1)])
        return (name, String(prefix).count)
    }

    /// The labels used on the line (inline code and escaped marks are not read).
    private static func uses(in line: String) -> [String] {
        let s = Array(MarkdownBlocks.maskCodeSpans(line).unicodeScalars)
        var out: [String] = []
        var i = 0
        while i < s.count {
            if s[i] == "\\" { i += 2; continue }
            if s[i] == "[", i + 1 < s.count, s[i + 1] == "^", let (name, end) = readLabel(in: s, from: i + 2) {
                out.append(name)
                i = end + 1
                continue
            }
            i += 1
        }
        return out
    }

    /// Reads a label that starts at `from` (just after `[^`) up to its `]`. Returns the label and the index of `]`.
    private static func readLabel(in s: [Unicode.Scalar], from: Int) -> (String, Int)? {
        var j = from
        var label = String.UnicodeScalarView()
        while j < s.count, s[j] != "]" {
            if s[j] == " " || s[j] == "\t" || s[j] == "[" || s[j] == "^" { return nil }
            label.append(s[j])
            j += 1
        }
        guard j < s.count, !label.isEmpty else { return nil }
        return (String(label), j)
    }

    private static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil) }
}

private extension FootnoteChecker.Kind {
    var order: Int {
        switch self {
        case .undefined: return 0
        case .unused: return 1
        case .duplicate: return 2
        }
    }
}
