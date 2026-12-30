// FR-DIAG-002, FR-DIAG-003, AC-DIAG-006 (MMD-1): reads the text of a Mermaid flowchart block into a `FlowchartModel`.
//
// The text comes from a file the user may not have made, so it is input from an untrusted source:
//   - one pass over the bytes, no backtracking, no regular expressions: the time is linear in the size;
//   - limits: `maxBytes`, `maxLines`, `maxNodes`, `maxEdges`; a longer line than `maxLineBytes` is kept as it is and not
//     read (it stays `unsupported`); more than the limits is refused with an error before any work grows;
//   - the caller can stop the work with `isCancelled`.
// Invalid UTF-8, or text that is not a flowchart, is refused (the caller then shows the block as source).

import Foundation

public enum FlowchartParseError: Error, Sendable, Equatable {
    case notUTF8
    /// No `flowchart` or `graph` line with a direction before the first statement.
    case notAFlowchart
    case tooLarge(bytes: Int)
    case tooManyLines(Int)
    case tooManyNodes(Int)
    case tooManyEdges(Int)
    case cancelled
}

public enum FlowchartParser {
    public static let maxBytes = 2 * 1024 * 1024
    public static let maxLines = 50_000
    public static let maxLineBytes = 8 * 1024
    public static let maxNodes = 10_000
    public static let maxEdges = 20_000

    public static func parse(_ text: String, isCancelled: () -> Bool = { false }) throws -> FlowchartModel {
        try parse(bytes: Array(text.utf8), isCancelled: isCancelled)
    }

    public static func parse(bytes: [UInt8], isCancelled: () -> Bool = { false }) throws -> FlowchartModel {
        guard bytes.count <= maxBytes else { throw FlowchartParseError.tooLarge(bytes: bytes.count) }
        guard String(bytes: bytes, encoding: .utf8) != nil, !bytes.contains(0) else { throw FlowchartParseError.notUTF8 }

        var statements: [FlowStatement] = []
        var direction: FlowDirection?
        var keyword = "flowchart"
        var inFrontMatter = false
        var nodeIds = Set<String>()
        var edgeCount = 0
        var lineStart = 0
        var lineNumber = 0
        let n = bytes.count
        while lineStart < n {
            lineNumber += 1
            if lineNumber > maxLines { throw FlowchartParseError.tooManyLines(lineNumber) }
            if lineNumber % 256 == 0, isCancelled() { throw FlowchartParseError.cancelled }
            // The line and its ending.
            var end = lineStart
            while end < n, bytes[end] != 0x0A { end += 1 }
            var contentEnd = end
            var ending = ""
            if end < n {
                if contentEnd > lineStart, bytes[contentEnd - 1] == 0x0D { contentEnd -= 1; ending = "\r\n" } else { ending = "\n" }
            }
            let next = end < n ? end + 1 : end
            let raw = bytes[lineStart..<contentEnd]
            // The indent: spaces and tabs.
            var s = lineStart
            while s < contentEnd, bytes[s] == 0x20 || bytes[s] == 0x09 { s += 1 }
            let indent = String(decoding: bytes[lineStart..<s], as: UTF8.self)
            let body = String(decoding: bytes[s..<contentEnd], as: UTF8.self)

            func keep(_ source: String? = nil) {
                statements.append(FlowStatement(kind: .unsupported, source: source ?? body, indent: indent, ending: ending))
            }

            if direction == nil {
                // Before the header: front matter, comments and blank lines only.
                if lineNumber == 1, body == "---" { inFrontMatter = true; keep(); lineStart = next; continue }
                if inFrontMatter { if body == "---" { inFrontMatter = false }; keep(); lineStart = next; continue }
                if body.isEmpty || body.hasPrefix("%%") { keep(); lineStart = next; continue }
                guard let d = parseHeader(body) else { throw FlowchartParseError.notAFlowchart }
                direction = d
                keyword = body.hasPrefix("graph") ? "graph" : "flowchart"
                statements.append(FlowStatement(kind: .header(d), source: body, indent: indent, ending: ending))
                lineStart = next
                continue
            }

            if raw.count > maxLineBytes || body.isEmpty || body.hasPrefix("%%") { keep(); lineStart = next; continue }
            if let kind = parseChain(Array(bytes[s..<contentEnd])) {
                if case .chain(let first, let steps) = kind {
                    nodeIds.insert(first.id)
                    for step in steps { nodeIds.insert(step.node.id) }
                    edgeCount += steps.count
                    if nodeIds.count > maxNodes { throw FlowchartParseError.tooManyNodes(nodeIds.count) }
                    if edgeCount > maxEdges { throw FlowchartParseError.tooManyEdges(edgeCount) }
                }
                statements.append(FlowStatement(kind: kind, source: body, indent: indent, ending: ending))
            } else {
                keep()
            }
            lineStart = next
        }
        guard let direction else { throw FlowchartParseError.notAFlowchart }
        return FlowchartModel(direction: direction, statements: statements, keyword: keyword)
    }

    // MARK: The header

    /// `flowchart TD`, `graph LR`, with an optional `;`. Nothing else on the line.
    static func parseHeader(_ line: String) -> FlowDirection? {
        var parts = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard parts[0] == "flowchart" || parts[0] == "graph" else { return nil }
        if parts.count == 3 { guard parts[2] == ";" else { return nil } ; parts.removeLast() }
        var d = parts[1]
        if d.hasSuffix(";") { d.removeLast() }
        return FlowDirection(rawValue: d)
    }

    // MARK: A chain

    /// Words that are never an id (compared in lower case). The editor uses the same list.
    static let reserved: Set<String> = ["end", "subgraph", "style", "classdef", "class", "click", "linkstyle", "direction", "graph", "flowchart", "default"]

    private static func isIdStart(_ b: UInt8) -> Bool { (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || b == 0x5F }
    private static func isIdChar(_ b: UInt8) -> Bool { isIdStart(b) || (b >= 0x30 && b <= 0x39) }

    /// One statement of a line, or nil when the line is not fully understood (then it is kept as written).
    static func parseChain(_ line: [UInt8]) -> FlowStatement.Kind? {
        var p = 0
        let n = line.count
        func skipSpaces() { while p < n, line[p] == 0x20 || line[p] == 0x09 { p += 1 } }
        guard let first = parseNode(line, &p) else { return nil }
        var steps: [FlowStep] = []
        while true {
            skipSpaces()
            if p >= n { break }
            if line[p] == 0x3B {  // ";"
                p += 1; skipSpaces()
                return p == n ? .chain(first: first, steps: steps) : nil
            }
            guard let link = parseLink(line, &p) else { return nil }
            skipSpaces()
            guard let node = parseNode(line, &p) else { return nil }
            steps.append(FlowStep(link: link, node: node))
        }
        return .chain(first: first, steps: steps)
    }

    private static func parseNode(_ line: [UInt8], _ p: inout Int) -> FlowNodeRef? {
        let n = line.count
        guard p < n, isIdStart(line[p]) else { return nil }
        let start = p
        while p < n, isIdChar(line[p]) { p += 1 }
        let id = String(decoding: line[start..<p], as: UTF8.self)
        if reserved.contains(id.lowercased()) { return nil }
        guard p < n else { return FlowNodeRef(id: id) }
        // Marks that start a shape, longest first.
        let table: [(String, FlowShape)] = [("([", .stadium), ("[[", .subroutine), ("[(", .cylinder), ("((", .circle), ("{{", .hexagon),
                                            ("[", .rectangle), ("(", .rounded), ("{", .diamond)]
        for (open, shape) in table where hasPrefix(line, p, open) {
            let after = p + open.utf8.count
            // A third opening mark ("(((" or "[[[") is a shape that is not supported.
            if (open == "((" || open == "[[" || open == "{{"), after < n, line[after] == line[p] { return nil }
            guard let (text, endIndex, quoted) = readText(line, from: after, closing: shape.marks.close) else { return nil }
            // `[/text/]` and `[\text\]` are other shapes (parallelograms and trapezoids): not supported.
            if shape == .rectangle, !quoted, let f = text.utf8.first, let l = text.utf8.last, f == 0x2F || f == 0x5C || l == 0x2F || l == 0x5C { return nil }
            p = endIndex
            return FlowNodeRef(id: id, label: text, shape: shape)
        }
        // Anything glued to the id that is not a space, a link or `;` (a class `:::`, `@{`, `>`) is not understood.
        let b = line[p]
        if b == 0x20 || b == 0x09 || b == 0x3B || b == 0x2D || b == 0x3D { return FlowNodeRef(id: id) }
        return nil
    }

    private static func hasPrefix(_ line: [UInt8], _ at: Int, _ s: String) -> Bool {
        let u = Array(s.utf8)
        guard at + u.count <= line.count else { return false }
        for i in 0..<u.count where line[at + i] != u[i] { return false }
        return true
    }

    /// The text of a node or a label: in double quotes (then anything up to the closing quote), or plain (up to the closing
    /// marks; it must not hold a quote). Returns the text and the position after the closing marks.
    private static func readText(_ line: [UInt8], from: Int, closing: String) -> (String, Int, Bool)? {
        let n = line.count
        let close = Array(closing.utf8)
        var p = from
        if p < n, line[p] == 0x22 {  // "
            p += 1
            let start = p
            while p < n, line[p] != 0x22 { p += 1 }
            guard p < n else { return nil }
            // `#quot;` is Mermaid's way to write a double quote inside quotes; the writer uses it, so it is read back as one.
            let text = decodeEntities(String(decoding: line[start..<p], as: UTF8.self))
            p += 1
            guard hasPrefix(line, p, closing) else { return nil }
            return (text, p + close.count, true)
        }
        let start = p
        while p < n, !hasPrefix(line, p, closing) {
            if line[p] == 0x22 { return nil }
            p += 1
        }
        guard p < n, p > start else { return nil }
        let text = String(decoding: line[start..<p], as: UTF8.self)
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return (text, p + close.count, false)
    }

    /// `#quot;` is a double quote and `#35;` is a `#` inside quotes (Mermaid entities). The writer uses both, so text
    /// that holds either one as plain text is read back the same (MMD-F2).
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("#") else { return text }
        return text.replacingOccurrences(of: "#quot;", with: "\"").replacingOccurrences(of: "#35;", with: "#")
    }

    // MARK: A link

    private static func parseLink(_ line: [UInt8], _ p: inout Int) -> FlowLink? {
        let n = line.count
        let tokens: [(String, FlowLineStyle, FlowArrowHead)] = [
            ("-.->", .dotted, .arrow), ("-.-", .dotted, .none), ("==>", .thick, .arrow), ("===", .thick, .none),
            ("-->", .solid, .arrow), ("---", .solid, .none),
        ]
        for (token, style, head) in tokens where hasPrefix(line, p, token) {
            let after = p + token.utf8.count
            // A longer line (`---->`, `-.-->`) or a mark glued to it is not understood.
            if after < n, line[after] == 0x2D || line[after] == 0x3E || line[after] == 0x3D || line[after] == 0x2E { return nil }
            var q = after
            var label: String?
            if q < n, line[q] == 0x7C {  // "|"
                guard let (text, end, _) = readText(line, from: q + 1, closing: "|") else { return nil }
                label = text; q = end
            }
            p = q
            return FlowLink(style: style, head: head, label: label)
        }
        // `-- text -->`, `-. text .->`, `== text ==>`
        let forms: [(String, [(String, FlowArrowHead)], FlowLineStyle)] = [
            ("-- ", [("-->", .arrow), ("---", .none)], .solid),
            ("-. ", [(".->", .arrow), (".-", .none)], .dotted),
            ("== ", [("==>", .arrow), ("===", .none)], .thick),
        ]
        for (open, closers, style) in forms where hasPrefix(line, p, open) {
            var q = p + open.utf8.count
            let start = q
            while q < n {
                for (closer, head) in closers where hasPrefix(line, q, closer) {
                    let text = String(decoding: line[start..<q], as: UTF8.self).trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty, !text.contains("\"") else { return nil }
                    // The closing mark must end the link.
                    let after = q + closer.utf8.count
                    if after < n, line[after] == 0x2D || line[after] == 0x3E || line[after] == 0x3D { return nil }
                    p = after
                    return FlowLink(style: style, head: head, label: text)
                }
                q += 1
            }
            return nil
        }
        return nil
    }
}
