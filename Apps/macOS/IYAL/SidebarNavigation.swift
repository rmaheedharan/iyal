// Sidebar navigation (SIDEBAR-NAV-1, FR-WS-002, AC-WORK-010, AC-WORK-011, AC-UX-001): the pure part of View > Reveal
// Current Document in Sidebar and Collapse All Folders, and of remembering which folders are open. Paths are
// workspace-relative with "/" (the same ids as the sidebar rows). Nothing here reads or writes a file; the list of
// open folders is kept in the app's own storage by `OpenFoldersStore`, never inside a workspace.
import Foundation

enum SidebarNavigation {
    /// The folders above a path, outermost first: `a/b/c.md` gives `["a", "a/b"]`; a file in the root gives `[]`.
    static func ancestors(of path: String) -> [String] {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).dropLast()
        var result: [String] = []
        var current = ""
        for part in parts {
            current = current.isEmpty ? String(part) : current + "/" + part
            result.append(current)
        }
        return result
    }

    /// The open folders after Reveal: the folders above `path` are added to `current`. Nil when `path` no longer
    /// exists (nothing changes). `exists` says whether a path is a row of the tree now.
    static func revealed(_ path: String, opening current: Set<String>, exists: (String) -> Bool) -> Set<String>? {
        guard !path.isEmpty, exists(path) else { return nil }
        return current.union(ancestors(of: path))
    }

    /// The saved open folders that are still folders of the tree (a folder that was deleted or renamed is dropped).
    static func restored(_ saved: [String], exists: (String) -> Bool) -> Set<String> {
        var result = Set<String>()
        for path in saved.prefix(OpenFoldersLibrary.maxPaths) where exists(path) && !result.contains(path) {
            result.insert(path)
        }
        return result
    }
}

/// The saved open folders of every workspace (app storage, `OpenFolders.json`). Same rules as the open-tabs file:
/// a version, a limit on workspaces and on paths, and a file that cannot be read is dropped (the list is rebuilt)
/// but a file from a newer version is never written over.
struct OpenFoldersLibrary: Codable, Equatable, Sendable {
    static let currentVersion = 1
    static let maxWorkspaces = 200
    static let maxPaths = 2_000
    var version = OpenFoldersLibrary.currentVersion
    var workspaces: [String: [String]] = [:]
    /// Keys of `workspaces`, oldest change first.
    var order: [String] = []

    /// False for a file of a newer version (it is kept as it is).
    static func isNewer(_ data: Data) -> Bool {
        guard let probe = try? JSONDecoder().decode(VersionProbe.self, from: data) else { return false }
        return probe.version > currentVersion
    }

    /// The library in `data`; damaged or newer data gives an empty one (the next save rebuilds it, unless newer).
    static func decoded(from data: Data) -> OpenFoldersLibrary {
        guard !isNewer(data), let lib = try? JSONDecoder().decode(OpenFoldersLibrary.self, from: data) else { return OpenFoldersLibrary() }
        return lib
    }

    func folders(for key: String) -> [String] { workspaces[key] ?? [] }

    mutating func set(_ paths: Set<String>, for key: String) {
        order.removeAll { $0 == key }
        guard !paths.isEmpty else { workspaces[key] = nil; return }
        workspaces[key] = Array(paths.sorted().prefix(Self.maxPaths))
        order.append(key)
        while order.count > Self.maxWorkspaces { workspaces[order.removeFirst()] = nil }
    }

    func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try enc.encode(self)
    }

    private struct VersionProbe: Decodable { let version: Int }
}
