// FR-WS-008, AC-WORK-009, GIT-READONLY-001 (GIT-GUTTER-1): which lines of the open file changed against Git HEAD. Made from
// the read-only diff (`UnifiedDiff`), and kept in step while the user types (the map moves with the edits until the next
// real read from git). Pure and bounded: it runs nothing and reads nothing. The marks are only a hint for a gutter, never
// text of the file; a wrong mark can never change a document.
//
// Marks follow the common editor convention: lines that replace other lines are `changed`, lines that are only new are
// `added`, and removed lines leave a `removedBefore` place (a small mark between two lines).

import Foundation

public struct LineChangeMap: Sendable, Equatable {
    public enum Mark: Sendable, Equatable { case added, changed }

    /// Line number in the file as it is now (1-based) to its mark. A line without a mark is as it is in HEAD.
    public private(set) var marks: [Int: Mark]
    /// Lines (1-based, as now) in front of which HEAD had lines that are gone. `lineCount + 1` means after the last line.
    public private(set) var removedBefore: Set<Int>
    /// The diff was cut at its limits: the marks beyond the cut are missing, and the gutter should say so.
    public let truncated: Bool

    public init(marks: [Int: Mark] = [:], removedBefore: Set<Int> = [], truncated: Bool = false) {
        self.marks = marks; self.removedBefore = removedBefore; self.truncated = truncated
    }

    public var isEmpty: Bool { marks.isEmpty && removedBefore.isEmpty }

    /// A binary file has no lines to mark; a diff with no change has no marks.
    public static func make(from diff: UnifiedDiff) -> LineChangeMap {
        guard !diff.isBinary else { return LineChangeMap(truncated: diff.truncated) }
        var marks: [Int: Mark] = [:]
        var removed: Set<Int> = []
        var nextNew = 1
        var removedRun = 0
        var addedRun: [Int] = []
        func closeRun() {
            // The first lines of a run of added lines that sits right after removed lines replace them (`changed`);
            // the rest are new. Removed lines with nothing to replace them leave a place.
            for (i, line) in addedRun.enumerated() { marks[line] = i < removedRun ? .changed : .added }
            if removedRun > addedRun.count { removed.insert(nextNew) }
            removedRun = 0
            addedRun = []
        }
        for l in diff.lines {
            switch l.kind {
            case .hunk:
                closeRun()
                let counts = UnifiedDiff.hunkCounts(l.text)
                // `+N,0` means "after line N".
                nextNew = counts.newCount == 0 ? counts.newStart + 1 : max(1, counts.newStart)
            case .removed:
                if !addedRun.isEmpty { closeRun() }
                removedRun += 1
            case .added:
                addedRun.append(l.newNumber ?? nextNew)
                nextNew = (l.newNumber ?? nextNew) + 1
            case .context:
                closeRun()
                nextNew = (l.newNumber ?? nextNew) + 1
            case .noNewline, .note:
                break
            }
        }
        closeRun()
        return LineChangeMap(marks: marks, removedBefore: removed, truncated: diff.truncated)
    }

    // MARK: moving with edits

    /// The text changed: lines `range` (1-based, in the old text) became `newCount` lines. The marks after the change
    /// move up or down; the lines of the change are marked.
    public mutating func replaceLines(_ range: Range<Int>, withLineCount newCount: Int) {
        let lower = range.lowerBound, upper = range.upperBound, oldCount = range.count
        let delta = newCount - oldCount
        var newMarks: [Int: Mark] = [:]
        for (line, mark) in marks {
            if line < lower { newMarks[line] = mark }
            else if line >= upper { newMarks[line + delta] = mark }
        }
        var originalLinesRemoved = 0
        for k in 0..<max(newCount, oldCount) {
            let old: Mark? = k < oldCount ? marks[lower + k] : nil
            if k < newCount {
                // A line that was new stays new; a line that replaces another is changed.
                newMarks[lower + k] = (k >= oldCount || old == .added) ? .added : .changed
            } else if old != .added {
                originalLinesRemoved += 1   // a removed line that only existed here leaves nothing to mark
            }
        }
        var newRemoved: Set<Int> = []
        for place in removedBefore {
            if place <= lower { newRemoved.insert(place) }
            else if place >= upper { newRemoved.insert(place + delta) }
            // a place inside the changed lines is gone with them
        }
        if originalLinesRemoved > 0 { newRemoved.insert(lower + newCount) }
        marks = newMarks
        removedBefore = newRemoved
    }

    /// The smallest block of whole lines that differs between two texts, and how many lines it has now. Nil when the texts
    /// have the same lines. Lines are split at `\n` (a `\r` before it stays in the line, so a changed line ending is a change).
    public static func lineEdit(from old: String, to new: String) -> (range: Range<Int>, newCount: Int)? {
        guard old != new else { return nil }
        let a = old.split(separator: "\n", omittingEmptySubsequences: false)
        let b = new.split(separator: "\n", omittingEmptySubsequences: false)
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var endA = a.count, endB = b.count
        while endA > start, endB > start, a[endA - 1] == b[endB - 1] { endA -= 1; endB -= 1 }
        return ((start + 1)..<(endA + 1), endB - start)
    }

    /// Moves the map from the text that was shown to the text that is shown now.
    public mutating func textChanged(from old: String, to new: String) {
        guard let edit = Self.lineEdit(from: old, to: new) else { return }
        replaceLines(edit.range, withLineCount: edit.newCount)
    }
}
