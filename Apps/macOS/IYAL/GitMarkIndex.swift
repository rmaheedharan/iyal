// Git marks for the sidebar (GITMARK-1, FR-WS-008, AC-WORK-009). A pure lookup built from the changes that `GitStatus`
// already read: path to mark, and a roll-up so a folder shows a dot when something inside it changed. It reads and
// draws only; it never stages or writes (GIT-READONLY-001). Paths are matched in a canonical spelling (Unicode
// canonical form, lower case), so a Tamil name typed in either spelling, or a name that differs only in case on a
// case-insensitive disk, finds its mark.
import Foundation

struct GitMarkIndex: Equatable, Sendable {
    /// What the sidebar shows beside a file.
    enum Mark: Character, Sendable, Equatable {
        case modified = "M", added = "A", untracked = "?", deleted = "D", renamed = "R", conflicted = "!"

        var help: String {
            switch self {
            case .modified: return "Changed"
            case .added: return "Added"
            case .untracked: return "New, not yet in Git"
            case .deleted: return "Deleted"
            case .renamed: return "Renamed"
            case .conflicted: return "Has a merge conflict"
            }
        }
    }

    /// The most entries the index keeps (the same cap as `GitStatus`).
    static let maxEntries = GitStatus.maxEntries

    private var marks: [String: Mark] = [:]
    private var foldersWithChanges: Set<String> = []
    /// On a case-sensitive disk two names that differ only by letter case are two files (and keep their own marks).
    private let caseSensitive: Bool

    static let empty = GitMarkIndex(changes: [])

    init(changes: [GitChange], caseSensitive: Bool = false) {
        self.caseSensitive = caseSensitive
        for change in changes.prefix(Self.maxEntries) {
            let path = key(change.path)
            guard !path.isEmpty else { continue }
            let mark = Self.mark(of: change)
            // Two entries for one path (an index change and a working-tree change) show the stronger mark.
            if let old = marks[path], Self.rank(old) >= Self.rank(mark) {} else { marks[path] = mark }
            var parent = Self.parent(of: path)
            while let folder = parent, foldersWithChanges.insert(folder).inserted {
                parent = Self.parent(of: folder)
            }
        }
    }

    var isEmpty: Bool { marks.isEmpty }

    /// The mark of a file, or nil when it has none.
    func mark(forFile relativePath: String) -> Mark? { marks[key(relativePath)] }

    /// True when a file inside the folder (at any depth) has a change.
    func folderHasChanges(_ relativePath: String) -> Bool { foldersWithChanges.contains(key(relativePath)) }

    // MARK: private

    private static func mark(of change: GitChange) -> Mark {
        switch change.group {
        case .conflicted: return .conflicted
        case .untracked: return .untracked
        case .changed:
            let kind = change.workingTree != .none ? change.workingTree : change.index
            switch kind {
            case .added: return .added
            case .deleted: return .deleted
            case .renamed, .copied: return .renamed
            default: return change.index == .added ? .added : .modified
            }
        }
    }

    private static func rank(_ m: Mark) -> Int {
        switch m {
        case .conflicted: return 5
        case .deleted: return 4
        case .modified: return 3
        case .renamed: return 2
        case .added: return 1
        case .untracked: return 0
        }
    }

    private func key(_ path: String) -> String {
        var p = path
        while p.hasSuffix("/") { p.removeLast() }
        let canonical = p.precomposedStringWithCanonicalMapping
        return caseSensitive ? canonical : canonical.lowercased()
    }

    private static func parent(of key: String) -> String? {
        guard let slash = key.lastIndex(of: "/") else { return nil }
        return String(key[..<slash])
    }
}
