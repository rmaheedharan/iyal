// R3-VIS-1 (AC-DIAG-003, AC-DIAG-006): finds every Mermaid fenced block of a Markdown text and can put a new source
// into one of them. It reads the text only; `replacingSource` returns a new text in which every byte outside the body of
// that one block is the same as before.
//
// Fence rules (CommonMark): an opening fence is at most 3 spaces of indent, then 3 or more backticks or tildes, then an
// info string (for a backtick fence the info string has no backtick). A closing fence is at most 3 spaces of indent, the
// same mark, at least as many marks as the opening one, and nothing else on the line but spaces or tabs. A fence that is
// never closed runs to the end of the text. A Mermaid fence written inside another fence is code, not a diagram, and is
// not listed. A fence nested in a list item (indented 4 or more) is not found: it is not a top level fence.
import Foundation

public struct MermaidFence: Sendable, Equatable {
    /// Line numbers, counting from 1: the opening fence line, and the closing fence line (or the last line of the text
    /// when the fence is never closed).
    public let startLine: Int
    public let endLine: Int
    public let isClosed: Bool
    /// The text between the two fence lines, without its last line ending.
    public let source: String
    /// UTF-16 range of the whole block, from the first mark of the opening line to the end of the closing line (without
    /// its line ending).
    public let blockRange: Range<Int>
    /// UTF-16 range of the body: from the start of the first line after the opening fence to the start of the closing
    /// fence line (or the end of the text). It includes the line ending of the last body line.
    public let bodyRange: Range<Int>
    /// The line ending the block uses (`"\n"`, `"\r\n"` or `"\r"`).
    public let lineEnding: String
}

public enum MermaidFenceScanner {
    /// Above this many UTF-16 units nothing is scanned (the same cap as the other readers of one document).
    public static let maxUnits = 20_000_000

    public static func fences(in text: String) -> [MermaidFence] {
        let units = Array(text.utf16)
        guard units.count <= maxUnits else { return [] }
        let lines = splitLines(units)
        var found: [MermaidFence] = []
        var i = 0
        while i < lines.count {
            guard let open = opening(units, lines[i]) else {
                i += 1
                continue
            }
            // Look for the closing fence.
            var close: Int?
            var j = i + 1
            while j < lines.count {
                if closes(units, lines[j], open: open) {
                    close = j
                    break
                }
                j += 1
            }
            if open.isMermaid {
                let bodyStart = i + 1 < lines.count ? lines[i + 1].start : units.count
                let bodyEnd: Int
                let blockEnd: Int
                let endLine: Int
                if let close {
                    bodyEnd = lines[close].start
                    blockEnd = lines[close].end
                    endLine = close + 1
                } else {
                    bodyEnd = units.count
                    blockEnd = lines.last?.end ?? units.count
                    endLine = lines.count
                }
                let body = bodyStart <= bodyEnd ? Array(units[bodyStart..<bodyEnd]) : []
                found.append(MermaidFence(
                    startLine: i + 1, endLine: endLine, isClosed: close != nil,
                    source: String(decoding: stripLastEnding(body), as: UTF16.self),
                    blockRange: lines[i].markStart..<max(blockEnd, lines[i].end),
                    bodyRange: min(bodyStart, bodyEnd)..<bodyEnd,
                    lineEnding: lines[i].terminator))
            }
            i = (close ?? (lines.count - 1)) + 1
        }
        return found
    }

    /// The text with the body of `fence` replaced by `source`. Every other byte is kept. A body that is not empty ends
    /// with the block's line ending; a body that is empty stays empty.
    public static func replacingSource(of fence: MermaidFence, with source: String, in text: String) -> String {
        let units = Array(text.utf16)
        guard fence.bodyRange.upperBound <= units.count else { return text }
        var body = source
        if !body.isEmpty, !(body.hasSuffix("\n") || body.hasSuffix("\r")) { body += fence.lineEnding }
        // A closed fence needs its closing line to start on a new line: the body must end with a line ending.
        var out = Array(units[0..<fence.bodyRange.lowerBound])
        out += Array(body.utf16)
        out += Array(units[fence.bodyRange.upperBound...])
        return String(decoding: out, as: UTF16.self)
    }

    // MARK: Lines

    private struct Line {
        let start: Int       // first unit of the line
        let end: Int         // end of the text of the line, without the line ending
        let terminator: String
        var markStart: Int { start }
    }

    private static func splitLines(_ units: [UInt16]) -> [Line] {
        var lines: [Line] = []
        var start = 0
        var i = 0
        while i < units.count {
            let u = units[i]
            if u == 0x0A || u == 0x0D {
                var terminator = u == 0x0A ? "\n" : "\r"
                var next = i + 1
                if u == 0x0D, next < units.count, units[next] == 0x0A {
                    terminator = "\r\n"
                    next += 1
                }
                lines.append(Line(start: start, end: i, terminator: terminator))
                start = next
                i = next
            } else {
                i += 1
            }
        }
        if start < units.count { lines.append(Line(start: start, end: units.count, terminator: "\n")) }
        return lines
    }

    private static func stripLastEnding(_ body: [UInt16]) -> [UInt16] {
        guard let last = body.last else { return body }
        if last == 0x0A {
            if body.count >= 2, body[body.count - 2] == 0x0D { return Array(body.dropLast(2)) }
            return Array(body.dropLast())
        }
        if last == 0x0D { return Array(body.dropLast()) }
        return body
    }

    // MARK: Fences

    private struct Opening {
        let mark: UInt16
        let length: Int
        let isMermaid: Bool
    }

    private static func opening(_ units: [UInt16], _ line: Line) -> Opening? {
        var p = line.start
        var indent = 0
        while p < line.end, units[p] == 0x20, indent < 4 { p += 1; indent += 1 }
        guard indent <= 3, p < line.end else { return nil }
        let mark = units[p]
        guard mark == 0x60 || mark == 0x7E else { return nil }  // ` or ~
        var q = p
        while q < line.end, units[q] == mark { q += 1 }
        let length = q - p
        guard length >= 3 else { return nil }
        let info = Array(units[q..<line.end])
        if mark == 0x60, info.contains(0x60) { return nil }
        let text = String(decoding: info, as: UTF16.self).trimmingCharacters(in: .whitespaces)
        let language = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        return Opening(mark: mark, length: length, isMermaid: language.lowercased() == "mermaid")
    }

    private static func closes(_ units: [UInt16], _ line: Line, open: Opening) -> Bool {
        var p = line.start
        var indent = 0
        while p < line.end, units[p] == 0x20, indent < 4 { p += 1; indent += 1 }
        guard indent <= 3 else { return false }
        var q = p
        while q < line.end, units[q] == open.mark { q += 1 }
        guard q - p >= open.length else { return false }
        while q < line.end {
            if units[q] != 0x20, units[q] != 0x09 { return false }
            q += 1
        }
        return true
    }
}
