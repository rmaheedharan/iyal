// R4-WS-2 (FR-DOC-008, AC-WORK-005): for a link to a file that is not there, which existing files are close to it? Pure: the caller
// gives the missing path and the list of existing files; nothing is read, and no edit is made.
//
// Rules (checked by `LinkSuggestionsTests`):
//   - At most `limit` (default 3) suggestions, best first. Best means: the smallest difference between the file names, then a file
//     in the same folder as the missing one, then the path in sorted order, so the answer is the same for any listing order.
//   - Names are compared as on APFS: canonical Unicode form and letter case are ignored. `notes/Plan.md` missing and
//     `notes/plan.md` present gives that file first (difference 0).
//   - The same file name in another folder counts as a match (a folder moved or misspelled), after the same folder.
//   - Other names count only when they are close: at most one change per four letters (at least 1, at most 3).
//   - Nothing is suggested when nothing is close. Hidden files and the missing path itself are never suggested.
//   - The work is bounded: a name over 255 characters gets no suggestion, and at most 50,000 files are looked at.

import Foundation

public enum LinkSuggestions {
    public static let defaultLimit = 3
    public static let maxFiles = 50_000
    public static let maxNameLength = 255

    /// `missing`: the workspace path the link points at (no `#fragment`). `existing`: workspace paths of the files that exist.
    public static func suggest(for missing: String, existing: [String], limit: Int = LinkSuggestions.defaultLimit) -> [String] {
        guard limit > 0 else { return [] }
        let want = split(missing)
        guard !want.name.isEmpty, want.name.count <= maxNameLength else { return [] }
        let wantName = fold(want.name)
        let wantFolder = fold(want.folder)
        let allowed = threshold(for: wantName.count)
        var scored: [(distance: Int, otherFolder: Int, path: String)] = []
        for path in Array(Set(existing).sorted().prefix(maxFiles)) {
            let parts = path.split(separator: "/", omittingEmptySubsequences: true)
            guard !parts.contains(where: { $0.hasPrefix(".") }), !path.unicodeScalars.elementsEqual(missing.unicodeScalars) else { continue }
            let have = split(path)
            guard have.name.count <= maxNameLength else { continue }
            let haveName = fold(have.name)
            let sameFolder = fold(have.folder) == wantFolder
            if haveName == wantName {
                scored.append((0, sameFolder ? 0 : 1, path)); continue
            }
            guard let d = distance(wantName, haveName, within: allowed) else { continue }
            scored.append((d, sameFolder ? 0 : 1, path))
        }
        scored.sort { ($0.distance, $0.otherFolder, $0.path) < ($1.distance, $1.otherFolder, $1.path) }
        return scored.prefix(limit).map(\.path)
    }

    /// One change per four letters, at least 1 and at most 3.
    static func threshold(for length: Int) -> Int { min(3, max(1, length / 4)) }

    /// The number of single-letter changes (add, remove, replace) between two names, or nil when it is more than `limit`.
    /// Banded, so a long name costs little.
    static func distance(_ a: String, _ b: String, within limit: Int) -> Int? {
        let x = Array(a.unicodeScalars), y = Array(b.unicodeScalars)
        if abs(x.count - y.count) > limit { return nil }
        if x.isEmpty { return y.count <= limit ? y.count : nil }
        var previous = Array(0...y.count)
        for i in 1...x.count {
            var row = [Int](repeating: Int.max / 2, count: y.count + 1)
            row[0] = i
            var best = row[0]
            let lo = max(1, i - limit), hi = min(y.count, i + limit)
            if lo <= hi {
                for j in lo...hi {
                    let cost = x[i - 1] == y[j - 1] ? 0 : 1
                    row[j] = min(previous[j] + 1, row[j - 1] + 1, previous[j - 1] + cost)
                    best = min(best, row[j])
                }
            }
            if best > limit { return nil }
            previous = row
        }
        return previous[y.count] <= limit ? previous[y.count] : nil
    }

    private static func split(_ path: String) -> (folder: String, name: String) {
        guard let slash = path.lastIndex(of: "/") else { return ("", path) }
        return (String(path[..<slash]), String(path[path.index(after: slash)...]))
    }

    private static func fold(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
}
