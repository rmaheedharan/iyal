// FR-DOC-002 / AC-DOC-009: the Insert menu. Code Block, Mermaid Diagram, Table and Horizontal Rule put a ready
// Markdown block into the document at the caret, on its own lines with a blank line before and after.
//
// Pure text in, one edit out (`FormatEdit`), applied by the editor as an ordinary typed change. The blocks are plain
// Markdown (a fenced block, a pipe table, a rule): no hidden marker and nothing stored outside the text. With text
// selected, Code Block and Mermaid Diagram wrap the selected lines in the fence instead. Line endings follow the file.
import Foundation

enum MarkdownInsert: Equatable, Sendable {
    case codeBlock, mermaid, table, rule

    var undoTitle: String {
        switch self {
        case .codeBlock: return "Insert Code Block"
        case .mermaid: return "Insert Mermaid Diagram"
        case .table: return "Insert Table"
        case .rule: return "Insert Horizontal Rule"
        }
    }
}

enum MarkdownInserter {
    private typealias F = MarkdownFormatter

    static let mermaidStarter = "flowchart TD\n    A[Start] --> B[End]"
    static let tableHeader = "Column 1"

    /// The edit for `insert` at `selection`, with `lineBreak` as the file's line ending, or nil for a bad selection.
    static func edit(_ insert: MarkdownInsert, in ns: NSString, selection: NSRange, lineBreak lb: String) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length else { return nil }
        // Selected text: wrap whole lines in a fence.
        if selection.length > 0, insert == .codeBlock || insert == .mermaid {
            return wrap(insert, ns, selection, lb)
        }
        func fix(_ s: String) -> String { s.replacingOccurrences(of: "\n", with: lb) }
        // The block text, and which part of it ends up selected (UTF-16 offsets inside the block).
        let block: String
        var inner = NSRange(location: 0, length: 0)
        switch insert {
        case .codeBlock:
            block = fix("```\n\n```")
            inner = NSRange(location: 3 + lb.utf16.count, length: 0)
        case .mermaid:
            block = fix("```mermaid\n\(mermaidStarter)\n```")
            inner = NSRange(location: 10 + lb.utf16.count, length: mermaidStarter.replacingOccurrences(of: "\n", with: lb).utf16.count)
        case .table:
            block = fix("| \(tableHeader) | Column 2 | Column 3 |\n| --- | --- | --- |\n|  |  |  |")
            inner = NSRange(location: 2, length: tableHeader.utf16.count)
        case .rule:
            block = "***"   // replaced below when it is not at the start (a `---` there could read as front matter)
            inner = NSRange(location: 3, length: 0)
        }

        // Where the caret's line starts and ends, and whether it and its neighbours are blank.
        var ls = selection.location
        while ls > 0, !F.isBreak(ns.character(at: ls - 1)) { ls -= 1 }
        var le = selection.location
        while le < ns.length, !F.isBreak(ns.character(at: le)) { le += 1 }
        let lineIsBlank = isBlank(ns, ls, le)
        let previousIsBlank: Bool = {
            guard ls > 0 else { return true }
            var end = ls - 1                       // the last unit of the line break before this line
            if ns.character(at: end) == F.lf, end > 0, ns.character(at: end - 1) == F.cr { end -= 1 }
            var start = end
            while start > 0, !F.isBreak(ns.character(at: start - 1)) { start -= 1 }
            return isBlank(ns, start, end)
        }()
        let nextIsBlank: Bool = {
            var p = le
            guard p < ns.length else { return true }
            p += (ns.character(at: p) == F.cr && p + 1 < ns.length && ns.character(at: p + 1) == F.lf) ? 2 : 1
            guard p < ns.length else { return true }
            var e = p
            while e < ns.length, !F.isBreak(ns.character(at: e)) { e += 1 }
            return isBlank(ns, p, e)
        }()

        let range: NSRange
        var prefix = ""
        if lineIsBlank {
            range = NSRange(location: ls, length: le - ls)
            if !previousIsBlank { prefix = lb }
        } else {
            range = NSRange(location: le, length: 0)
            prefix = lb + lb
        }
        let atEnd = le >= ns.length
        let suffix = atEnd ? lb : (nextIsBlank ? "" : lb)
        let atStart = range.location + prefix.utf16.count == 0
        let text = insert == .rule ? (atStart ? "***" : "---") : block
        let replacement = prefix + text + suffix
        let selectionStart = range.location + prefix.utf16.count + inner.location
        return FormatEdit(range: range, replacement: replacement,
                          selection: NSRange(location: selectionStart, length: inner.length)).minimized(in: ns)
    }

    private static func isBlank(_ ns: NSString, _ from: Int, _ to: Int) -> Bool {
        var p = from
        while p < to { if !F.isBlank(ns.character(at: p)) { return false }; p += 1 }
        return true
    }

    /// Code Block or Mermaid Diagram over selected text: the whole lines go inside a fence one longer than any run of
    /// backticks in them (at least three).
    private static func wrap(_ insert: MarkdownInsert, _ ns: NSString, _ selection: NSRange, _ lb: String) -> FormatEdit? {
        let selected = F.selectedLines(ns, selection)
        let units = selected.lines.flatMap { $0.content + $0.ending }
        let body = String(decoding: units, as: UTF16.self)
        var longest = 0, run = 0
        for u in body.utf16 { if u == 0x60 { run += 1; longest = max(longest, run) } else { run = 0 } }
        let fence = String(repeating: "`", count: max(3, longest + 1))
        let info = insert == .mermaid ? "mermaid" : ""
        // Cut by UTF-16 units, not Characters: a CRLF is one Character but two units (Vignesh PR 141, 1).
        let endingUnits = selected.lines.last?.ending ?? []
        let inside = String(decoding: units.dropLast(endingUnits.count), as: UTF16.self)
        let closing = String(decoding: endingUnits, as: UTF16.self)
        let replacement = fence + info + lb + inside + lb + fence + closing
        let start = selected.range.location + (fence + info + lb).utf16.count
        return FormatEdit(range: selected.range, replacement: replacement,
                          selection: NSRange(location: start, length: inside.utf16.count)).minimized(in: ns)
    }
}
