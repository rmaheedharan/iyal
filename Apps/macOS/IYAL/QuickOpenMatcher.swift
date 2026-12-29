// Quick Open (P1: search filenames): ranks workspace files for what the user typed. Pure text work, no disk access.
import Foundation

struct QuickOpenMatcher: Sendable {
    /// Most rows the list shows.
    static let maxResults = 50

    struct Match: Equatable, Sendable {
        let file: WorkspaceFile
        let score: Int
    }

    /// Case, accents and width are ignored. Tamil and other scripts compare as the user typed them.
    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Files that match `query`, best first. An empty query lists pinned files first (in the user's order, AC-WORK-017),
    /// then the rest in their given order. With a query, a pinned file comes before an unpinned file of the same score.
    /// `pinned`: workspace-relative paths, in the user's order. `recent`: workspace-relative paths, newest first; with an
    /// empty query they come after the pins.
    static func rank(_ files: [WorkspaceFile], query: String, pinned: [String] = [], recent: [String] = []) -> [Match] {
        let q = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        var pinIndex: [String: Int] = [:]
        for (i, p) in pinned.enumerated() where pinIndex[p.precomposedStringWithCanonicalMapping] == nil { pinIndex[p.precomposedStringWithCanonicalMapping] = i }
        func pin(_ f: WorkspaceFile) -> Int { pinIndex[f.relativePath.precomposedStringWithCanonicalMapping] ?? Int.max }
        if q.isEmpty {
            // QOPEN-2: pinned files, then the recently opened ones (newest first, at most 10), then the rest.
            var recentIndex: [String: Int] = [:]
            for (i, p) in recent.enumerated() where recentIndex[p.precomposedStringWithCanonicalMapping] == nil { recentIndex[p.precomposedStringWithCanonicalMapping] = i }
            if !recentIndex.isEmpty {
                func rec(_ f: WorkspaceFile) -> Int { recentIndex[f.relativePath.precomposedStringWithCanonicalMapping] ?? Int.max }
                let pins = files.filter { pin($0) != Int.max }.sorted { pin($0) < pin($1) }
                let recents = Array(files.filter { pin($0) == Int.max && rec($0) != Int.max }.sorted { rec($0) < rec($1) }.prefix(RecentFiles.maxCount))
                let shown = Set(recents.map(\.id))
                let rest = files.filter { pin($0) == Int.max && !shown.contains($0.id) }
                return (pins + recents + rest).prefix(maxResults).map { Match(file: $0, score: 0) }
            }
            if pinIndex.isEmpty { return files.prefix(maxResults).map { Match(file: $0, score: 0) } }
            let first = files.filter { pin($0) != Int.max }.sorted { pin($0) < pin($1) }
            let rest = files.filter { pin($0) == Int.max }
            return (first + rest).prefix(maxResults).map { Match(file: $0, score: 0) }
        }
        var out: [Match] = []
        for file in files {
            if let s = score(file, query: q) { out.append(Match(file: file, score: s)) }
        }
        out.sort {
            if $0.score != $1.score { return $0.score > $1.score }
            if pin($0.file) != pin($1.file) { return pin($0.file) < pin($1.file) }
            if $0.file.relativePath.count != $1.file.relativePath.count {
                return $0.file.relativePath.count < $1.file.relativePath.count
            }
            return $0.file.relativePath.localizedStandardCompare($1.file.relativePath) == .orderedAscending
        }
        return Array(out.prefix(maxResults))
    }

    /// Score of one file against a folded query, or nil when it does not match.
    /// Name beats folder path: exact name, name prefix, name contains, path contains, then letters in order.
    private static func score(_ file: WorkspaceFile, query q: String) -> Int? {
        let name = fold(file.url.lastPathComponent)
        let stem = fold(file.url.deletingPathExtension().lastPathComponent)
        let path = fold(file.relativePath)
        if name == q || stem == q { return 1000 }
        if name.hasPrefix(q) { return 800 }
        if name.contains(q) { return 600 }
        if path.contains(q) { return 400 }
        if isSubsequence(q, of: name) { return 200 }
        if isSubsequence(q, of: path) { return 100 }
        return nil
    }

    private static func isSubsequence(_ needle: String, of hay: String) -> Bool {
        var i = needle.startIndex
        for c in hay where i < needle.endIndex && c == needle[i] { i = needle.index(after: i) }
        return i == needle.endIndex
    }
}
