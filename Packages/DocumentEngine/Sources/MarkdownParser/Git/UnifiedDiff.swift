// FR-WS-008, AC-WORK-009 (GIT-1): reads the text of `git diff` (unified format) into lines for a read-only display.
// Pure and bounded: it never runs anything. Input is untrusted (file contents and file names come from a folder the
// user may not have made), so it is cut at fixed limits and every line is only text to show, never interpreted.

import Foundation

public struct UnifiedDiffLine: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// `@@ -1,3 +1,4 @@ section`
        case hunk
        case added, removed, context
        /// `\ No newline at end of file`
        case noNewline
        /// A line git writes about the file: a rename, a new or deleted file, a mode change, or a binary file.
        case note
    }
    public let kind: Kind
    public let text: String
    /// Line numbers in the old and in the new file (nil when the line is not in that file).
    public let oldNumber: Int?
    public let newNumber: Int?
}

public struct UnifiedDiff: Sendable, Equatable {
    public let lines: [UnifiedDiffLine]
    public let isBinary: Bool
    /// More lines or longer lines than the limits: the rest is not shown.
    public let truncated: Bool

    public init(lines: [UnifiedDiffLine], isBinary: Bool, truncated: Bool) {
        self.lines = lines; self.isBinary = isBinary; self.truncated = truncated
    }

    public var added: Int { lines.filter { $0.kind == .added }.count }
    public var removed: Int { lines.filter { $0.kind == .removed }.count }

    public static let maxLines = 5_000
    public static let maxLineCharacters = 2_000

    public static func parse(_ data: Data) -> UnifiedDiff {
        var lines: [UnifiedDiffLine] = []
        var binary = false
        var truncated = false
        var oldLeft = 0, newLeft = 0, oldNo = 0, newNo = 0
        func add(_ kind: UnifiedDiffLine.Kind, text: String? = nil, old: Int? = nil, new: Int? = nil) {
            var t = text ?? ""
            if t.count > maxLineCharacters { t = String(t.prefix(maxLineCharacters)) + "\u{2026}"; truncated = true }
            lines.append(UnifiedDiffLine(kind: kind, text: t, oldNumber: old, newNumber: new))
        }
        let pieces = data.split(separator: 0x0A, omittingEmptySubsequences: false)
        for (n, piece) in pieces.enumerated() {
            if lines.count >= maxLines { truncated = true; break }
            if n == pieces.count - 1, piece.isEmpty { break }
            var bytes = piece
            if bytes.last == 0x0D { bytes = bytes.dropLast() }
            let line = String(decoding: bytes.prefix(maxLineCharacters * 4), as: UTF8.self)
            let first = bytes.first
            if oldLeft > 0 || newLeft > 0 {
                switch first {
                case 0x2B where newLeft > 0:   // +
                    newLeft -= 1; newNo += 1
                    add(.added, text: String(line.dropFirst()), new: newNo)
                    continue
                case 0x2D where oldLeft > 0:   // -
                    oldLeft -= 1; oldNo += 1
                    add(.removed, text: String(line.dropFirst()), old: oldNo)
                    continue
                case 0x20 where oldLeft > 0 && newLeft > 0, 0x20 where bytes.count == 1:
                    oldLeft = max(0, oldLeft - 1); newLeft = max(0, newLeft - 1); oldNo += 1; newNo += 1
                    add(.context, text: String(line.dropFirst()), old: oldNo, new: newNo)
                    continue
                case 0x5C:                     // backslash: "\ No newline at end of file"
                    add(.noNewline, text: String(line.dropFirst(2)))
                    continue
                default: break
                }
            }
            if first == 0x5C, !lines.isEmpty {
                add(.noNewline, text: String(line.dropFirst(2)))
            } else if line.hasPrefix("@@") {
                let counts = hunkCounts(line)
                oldNo = counts.oldStart - 1; newNo = counts.newStart - 1
                oldLeft = counts.oldCount; newLeft = counts.newCount
                add(.hunk, text: line)
            } else if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
                binary = true
                add(.note, text: "Binary file: no text to show.")
            } else if line.hasPrefix("rename from ") || line.hasPrefix("rename to ") || line.hasPrefix("copy from ") || line.hasPrefix("copy to ")
                        || line.hasPrefix("new file mode") || line.hasPrefix("deleted file mode") || line.hasPrefix("old mode") || line.hasPrefix("new mode")
                        || line.hasPrefix("similarity index") {
                add(.note, text: line)
            }
            // Other header lines (`diff --git`, `index`, `---`, `+++`) are dropped; the file is already named by the list.
        }
        return UnifiedDiff(lines: lines, isBinary: binary, truncated: truncated)
    }

    /// `@@ -12,5 +12,7 @@` → (12, 5, 12, 7). A missing count is 1. Bounded so a hostile header cannot make a huge loop.
    static func hunkCounts(_ line: String) -> (oldStart: Int, oldCount: Int, newStart: Int, newCount: Int) {
        let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        func range(_ s: Substring?) -> (Int, Int) {
            guard let s, let sign = s.first, sign == "-" || sign == "+" else { return (1, 0) }
            let nums = s.dropFirst().split(separator: ",", omittingEmptySubsequences: false)
            let start = nums.first.flatMap { Int($0) } ?? 1
            let count = nums.count > 1 ? (Int(nums[1]) ?? 0) : 1
            return (max(0, min(start, 1 << 30)), max(0, min(count, 1 << 20)))
        }
        guard parts.count >= 3 else { return (1, 0, 1, 0) }
        let o = range(parts[1]), n = range(parts[2])
        return (o.0, o.1, n.0, n.1)
    }
}
