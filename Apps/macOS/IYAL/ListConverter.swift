// R7-01 (FR-DOC-002, FR-DOC-001, AC-DOC-009): Format > Lists: Bullets, Numbers, Task List and Renumber. They act on the list items in the
// selected lines (or the caret's line). Pure text in, one edit out (`FormatEdit`), built on `ListEditor.parse`.
//
// Rules:
//   - Bullets and Numbers change the marker of every list item in the selection. A task box is dropped (a bullet or a number is not a task).
//     Task List keeps the marker (a bullet or a number) and gives each item a box `[ ]`; items that have one keep it.
//   - Numbers count each nesting level on its own, from 1. A nested list restarts at 1 under each parent. Renumber changes only items that
//     already have a number, counts from the number the list level starts with (`3. 3. 3.` becomes `3. 4. 5.`), and keeps `.` or `)`.
//   - Nested items keep their place: when a marker gets wider or narrower (`- ` to `1. `), the lines under it move by the same amount, so
//     they stay inside their parent item.
//   - Lines in fenced code or front matter, blank lines and plain text lines are never changed (an indented plain line under an item moves
//     with the item). A plain line with no indent ends the list.
//   - nil when nothing changes (no list items, already in that form).
import Foundation

enum ListConversion: Equatable, Sendable {
    case bullets, numbers, tasks, renumber

    var undoTitle: String {
        switch self {
        case .bullets: return "Bulleted List"
        case .numbers: return "Numbered List"
        case .tasks: return "Task List"
        case .renumber: return "Renumber List"
        }
    }
}

enum ListConverter {
    private typealias F = MarkdownFormatter

    private struct Level {
        var oldIndent: Int
        var counter: Int
        var childShift: Int
    }

    static func edit(in ns: NSString, selection: NSRange, to conversion: ListConversion) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length >= 0,
              selection.location + selection.length <= ns.length, ns.length > 0 else { return nil }
        let selected = F.selectedLines(ns, selection)
        guard let guarded = AutomaticTextGuard.blockGuardedLineStarts(ns, in: NSRange(location: 0, length: ns.length)) else { return nil }
        var range = selected.range
        var lines = selected.lines
        var stack: [Level] = []
        var position = selected.range.location
        var previousGuarded = false
        var blockShift: Int?
        for index in lines.indices {
            let line = lines[index].content
            defer { position += line.count + lines[index].ending.count }
            if guarded.contains(position) {
                // A fenced block (or front matter) under an item moves with it, as a whole; one that is not indented under an item ends the list.
                if !previousGuarded {
                    if let top = stack.last, indentColumns(line, from: 0) > top.oldIndent { blockShift = top.childShift } else { blockShift = nil; stack = [] }
                }
                previousGuarded = true
                if let blockShift { lines[index].content = shifted(line, by: blockShift) }
                continue
            }
            previousGuarded = false
            if F.isEmptyOrBlank(line) { continue }
            guard let prefix = ListEditor.parse(line), let marker = prefix.marker else {
                // A plain line: indented, it belongs to the open item and moves with it; not indented, it ends the list.
                if let top = stack.last, indentColumns(line, from: 0) > top.oldIndent {
                    lines[index].content = shifted(line, by: top.childShift)
                } else {
                    stack = []
                }
                continue
            }
            let oldIndent = indentColumns(line, from: prefix.indentStart, to: prefix.leadEnd)
            while let top = stack.last, top.oldIndent > oldIndent { stack.removeLast() }
            var counter: Int
            var shiftBase: Int
            if let top = stack.last, top.oldIndent == oldIndent {
                counter = top.counter + 1
                stack.removeLast()
                shiftBase = stack.last?.childShift ?? 0
            } else {
                counter = 1
                if conversion == .renumber, case .number(let own, _) = marker { counter = own }
                shiftBase = stack.last?.childShift ?? 0
            }
            // The new marker.
            var newMarker: String
            var keepBox = prefix.task
            switch conversion {
            case .bullets:
                if case .bullet(let unit) = marker { newMarker = String(decoding: [unit], as: UTF16.self) + " " } else { newMarker = "- " }
                keepBox = false
            case .numbers:
                if case .number(_, let delimiter) = marker { newMarker = "\(counter)" + String(decoding: [delimiter], as: UTF16.self) + " " } else { newMarker = "\(counter). " }
                keepBox = false
            case .tasks:
                newMarker = String(decoding: Array(line[prefix.leadEnd..<min(prefix.leadEnd + prefix.markerWidth, line.count)]), as: UTF16.self)
                if !newMarker.hasSuffix(" ") { newMarker += " " }
                keepBox = true
            case .renumber:
                if case .number(_, let delimiter) = marker {
                    newMarker = "\(counter)" + String(decoding: [delimiter], as: UTF16.self) + " "
                } else {
                    newMarker = String(decoding: Array(line[prefix.leadEnd..<min(prefix.leadEnd + prefix.markerWidth, line.count)]), as: UTF16.self)
                }
            }
            let oldWidth = prefix.markerWidth
            var out: [UInt16] = Array(line[0..<prefix.indentStart])
            let indent = Array(line[prefix.indentStart..<prefix.leadEnd])
            if shiftBase == 0 { out += indent } else { out += spaces(max(0, oldIndent + shiftBase)) }
            out += Array(newMarker.utf16)
            let boxStart = prefix.leadEnd + prefix.markerWidth
            if keepBox {
                if prefix.task, boxStart + 3 <= line.count { out += Array(line[boxStart..<(boxStart + 3)]) + [F.space] }
                else { out += [0x5B, F.space, 0x5D, F.space] }
            }
            if prefix.textStart <= line.count { out += Array(line[prefix.textStart...]) }
            // An empty item keeps no trailing blank.
            if prefix.textStart >= line.count, let last = out.last, last == F.space { out.removeLast() }
            lines[index].content = out
            let newWidth = newMarker.utf16.count
            stack.append(Level(oldIndent: oldIndent, counter: counter, childShift: shiftBase + (newWidth - oldWidth)))
        }
        // Children of the last item that lie outside the selection (a caret on a parent item) move with it; their own markers stay.
        var tailEnd = NSMaxRange(range)
        var blockOpen = false
        var blockShiftTail: Int?
        var pending: [F.Line] = []                  // blank lines that belong to the list only when more of it follows
        while tailEnd < ns.length, let top = stack.last, top.childShift != 0 {
            let next = F.selectedLines(ns, NSRange(location: tailEnd, length: 0))
            guard let line = next.lines.first, next.lines.count == 1 else { break }
            let isGuarded = guarded.contains(tailEnd)
            var moved = line
            if isGuarded {
                if !blockOpen {
                    guard indentColumns(line.content, from: 0) > top.oldIndent else { break }
                    blockShiftTail = top.childShift
                }
                blockOpen = true
                moved.content = shifted(line.content, by: blockShiftTail ?? 0)
            } else {
                blockOpen = false
                if F.isEmptyOrBlank(line.content) { pending.append(line); tailEnd += next.range.length; continue }
                guard indentColumns(line.content, from: 0) > top.oldIndent else { break }
                moved.content = shifted(line.content, by: top.childShift)
            }
            lines += pending + [moved]
            pending = []
            tailEnd += next.range.length
            range = NSRange(location: range.location, length: tailEnd - range.location)
        }
        let replacement = String(decoding: lines.flatMap { $0.content + $0.ending }, as: UTF16.self)
        guard replacement != ns.substring(with: range) else { return nil }
        let length = max(0, replacement.utf16.count - (lines.last?.ending.count ?? 0))
        return FormatEdit(range: range, replacement: replacement,
                          selection: NSRange(location: range.location, length: length)).minimized(in: ns)
    }

    // MARK: Helpers

    private static func spaces(_ count: Int) -> [UInt16] { [UInt16](repeating: F.space, count: count) }

    /// The indent width of the blanks between `from` and `to` (default: the first non-blank). A tab counts as 4.
    private static func indentColumns(_ line: [UInt16], from: Int, to end: Int? = nil) -> Int {
        var columns = 0
        var i = from
        let stop = end ?? line.count
        while i < stop, F.isBlank(line[i]) { columns += line[i] == F.tab ? 4 : 1; i += 1 }
        return columns
    }

    private static func shifted(_ line: [UInt16], by amount: Int) -> [UInt16] {
        guard amount != 0 else { return line }
        var i = 0
        var columns = 0
        while i < line.count, F.isBlank(line[i]) { columns += line[i] == F.tab ? 4 : 1; i += 1 }
        return spaces(max(0, columns + amount)) + Array(line[i...])
    }
}
