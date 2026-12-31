// R6-09 (FR-WS-007, FR-DOC-005, AC-IO-001): every task box `- [ ]` and `- [x]` in the Markdown files of the workspace, as a
// read only list: file, line, text, and the open and done counts per file. Pure: the caller reads the files and gives their text;
// nothing is written and nothing is kept.
//
// Which lines count (the same lines the preview's task box click can change, so the two lists agree; `NavigationHistory`-style
// plain values, tested on Linux):
//   - A list item (`-`, `*`, `+`, `1.` or `1)`) whose text starts with `[ ]`, `[x]` or `[X]`. `[X]` is done.
//   - Not inside front matter (a leading `---` block), not inside a fenced code block, not in a block quote.
//   - A line indented four or more spaces counts only when it belongs to a list (a nested task); otherwise it is an indented
//     code block and is not counted.
//   - Lines end with LF, CRLF or a lone CR; line numbers start at 1.

import Foundation

public enum TaskIndex {
    public struct Document: Sendable, Equatable {
        public let path: String
        public let text: String
        public init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    public struct Task: Sendable, Equatable {
        public let path: String
        /// 1-based line number.
        public let line: Int
        /// The text after the box, trimmed. May be empty.
        public let text: String
        public let isDone: Bool
    }

    public struct FileCounts: Sendable, Equatable {
        public let path: String
        public let open: Int
        public let done: Int
    }

    public struct Result: Sendable, Equatable {
        /// All tasks, files in the order given, tasks in line order.
        public let tasks: [Task]
        /// Only files that have at least one task, in the order given.
        public let files: [FileCounts]
        public var openTasks: [Task] { tasks.filter { !$0.isDone } }
        public var totalOpen: Int { files.reduce(0) { $0 + $1.open } }
        public var totalDone: Int { files.reduce(0) { $0 + $1.done } }
    }

    public static func index(_ documents: [Document]) -> Result {
        var all: [Task] = []
        var files: [FileCounts] = []
        for doc in documents {
            let found = tasks(in: doc.text, path: doc.path)
            guard !found.isEmpty else { continue }
            all += found
            files.append(FileCounts(path: doc.path, open: found.filter { !$0.isDone }.count, done: found.filter(\.isDone).count))
        }
        return Result(tasks: all, files: files)
    }

    public static func tasks(in text: String, path: String) -> [Task] {
        let units = Array(text.utf16)
        var result: [Task] = []
        var fence: (char: UInt16, length: Int)?
        var inFrontMatter = false
        var inList = false
        var lineNumber = 0
        var start = 0
        while start <= units.count {
            var end = start
            while end < units.count, units[end] != 10, units[end] != 13 { end += 1 }
            lineNumber += 1
            let line = Array(units[start..<end])
            let next = (end + 1 < units.count && units[end] == 13 && units[end + 1] == 10) ? end + 2 : end + 1
            defer { start = next }
            let trimmed = String(decoding: line, as: UTF16.self).trimmingCharacters(in: .whitespaces)
            if lineNumber == 1, trimmed == "---" { inFrontMatter = true; if end >= units.count { break }; continue }
            if inFrontMatter {
                if trimmed == "---" || trimmed == "..." { inFrontMatter = false }
                if end >= units.count { break }
                continue
            }
            let indent = indentWidth(line)
            if indent <= 3, let marker = fenceMarker(line, from: indent) {
                if let open = fence {
                    if marker.char == open.char, marker.length >= open.length, marker.rest.allSatisfy({ $0 == 32 || $0 == 9 }) { fence = nil }
                } else {
                    fence = (marker.char, marker.length)
                }
            } else if fence == nil {
                if let item = taskItem(line) {
                    if indent <= 3 || inList {
                        result.append(Task(path: path, line: lineNumber, text: item.text, isDone: item.isDone))
                    }
                    inList = true
                } else if listMarkerEnd(line) != nil {
                    inList = true
                } else if !trimmed.isEmpty, indent <= 3 {
                    inList = false  // a paragraph, heading or quote ends the list
                }
            }
            if end >= units.count { break }
        }
        return result
    }

    // MARK: lines

    /// Leading width: a space is 1, a tab goes to the next multiple of 4.
    private static func indentWidth(_ line: [UInt16]) -> Int {
        var width = 0
        for unit in line {
            if unit == 32 { width += 1 } else if unit == 9 { width += 4 - width % 4 } else { break }
        }
        return width
    }

    private static func fenceMarker(_ line: [UInt16], from _: Int) -> (char: UInt16, length: Int, rest: ArraySlice<UInt16>)? {
        var start = 0
        while start < line.count, line[start] == 32 { start += 1 }
        guard start < line.count, line[start] == 96 || line[start] == 126 else { return nil }
        let char = line[start]
        var n = start
        while n < line.count, line[n] == char { n += 1 }
        guard n - start >= 3 else { return nil }
        if char == 96, line[n...].contains(96) { return nil }  // a backtick fence's info text has no backtick
        return (char, n - start, line[n...])
    }

    /// The index just after a list marker and its space, or nil when the line is not a list item.
    private static func listMarkerEnd(_ line: [UInt16]) -> Int? {
        var i = 0
        while i < line.count, line[i] == 32 || line[i] == 9 { i += 1 }
        guard i < line.count else { return nil }
        if line[i] == 45 || line[i] == 42 || line[i] == 43 {
            i += 1
        } else if line[i] >= 48, line[i] <= 57 {
            var digits = 0
            while i < line.count, line[i] >= 48, line[i] <= 57 { i += 1; digits += 1 }
            guard digits <= 9, i < line.count, line[i] == 46 || line[i] == 41 else { return nil }
            i += 1
        } else {
            return nil
        }
        guard i < line.count, line[i] == 32 || line[i] == 9 else { return nil }
        while i < line.count, line[i] == 32 || line[i] == 9 { i += 1 }
        return i
    }

    private static func taskItem(_ line: [UInt16]) -> (isDone: Bool, text: String)? {
        // A quote line (and its lazy lines) has no boxes of its own.
        var q = 0
        while q < line.count, line[q] == 32, q < 3 { q += 1 }
        if q < line.count, line[q] == 62 { return nil }
        guard let i = listMarkerEnd(line), i + 2 < line.count, line[i] == 91, line[i + 2] == 93 else { return nil }
        let mark = line[i + 1]
        guard mark == 32 || mark == 120 || mark == 88 else { return nil }
        let after = i + 3
        guard after == line.count || line[after] == 32 || line[after] == 9 else { return nil }
        let rest = String(decoding: line[after...], as: UTF16.self).trimmingCharacters(in: .whitespaces)
        return (mark != 32, rest)
    }
}
