// Recently opened documents (FR-WS-006, QOPEN-2, AC-WORK-010): the pure rules. The list of one folder holds at most
// 10 workspace-relative paths, newest first. Where it is kept is `RecentFilesStore` (the app's own storage, never the folder).
import Foundation

struct RecentFiles: Codable, Equatable, Sendable {
    static let maxCount = 10
    private(set) var paths: [String] = []

    init(paths: [String] = []) {
        var out: [String] = []
        for p in paths where !p.isEmpty && !out.contains(where: { Self.same($0, p) }) { out.append(p) }
        self.paths = Array(out.prefix(Self.maxCount))
    }

    /// A file was opened: it moves to the top (no copy of it stays below) and the list keeps its newest 10.
    mutating func opened(_ path: String) {
        guard !path.isEmpty else { return }
        paths.removeAll { Self.same($0, path) }
        paths.insert(path, at: 0)
        if paths.count > Self.maxCount { paths.removeLast(paths.count - Self.maxCount) }
    }

    /// A file moved or was renamed: its place in the list follows it. A folder move changes every path under it.
    mutating func renamed(from old: String, to new: String) {
        guard !old.isEmpty, !new.isEmpty else { return }
        paths = RecentFiles(paths: paths.map { p in
            if Self.same(p, old) { return new }
            let prefix = old + "/"
            return p.precomposedStringWithCanonicalMapping.hasPrefix(prefix.precomposedStringWithCanonicalMapping)
                ? new + "/" + String(p.dropFirst(prefix.count)) : p
        }).paths
    }

    /// The list without files that are not in `existing`. Used when the list is shown: a deleted file does not appear.
    func present(existing: Set<String>) -> [String] {
        let known = Set(existing.map { $0.precomposedStringWithCanonicalMapping })
        return paths.filter { known.contains($0.precomposedStringWithCanonicalMapping) }
    }

    /// Paths are the same when they are the same text after canonical composition (Tamil and accents typed in two ways).
    private static func same(_ a: String, _ b: String) -> Bool {
        a.precomposedStringWithCanonicalMapping == b.precomposedStringWithCanonicalMapping
    }
}

/// All lists of the app, by folder key. One JSON file. A file that is damaged or from a newer version is read as empty
/// and never written over.
struct RecentFilesLibrary: Codable, Equatable, Sendable {
    static let currentVersion = 1
    var version = RecentFilesLibrary.currentVersion
    var lists: [String: RecentFiles] = [:]

    static func isReadable(_ data: Data) -> Bool {
        guard let lib = try? JSONDecoder().decode(RecentFilesLibrary.self, from: data) else { return false }
        return lib.version <= currentVersion
    }

    static func decoded(from data: Data) -> RecentFilesLibrary {
        guard isReadable(data), let lib = try? JSONDecoder().decode(RecentFilesLibrary.self, from: data) else { return RecentFilesLibrary() }
        return lib
    }

    func list(for key: String) -> RecentFiles { lists[key] ?? RecentFiles() }

    mutating func set(_ list: RecentFiles, for key: String) {
        if list.paths.isEmpty { lists[key] = nil } else { lists[key] = list }
    }

    func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(self)
    }
}
