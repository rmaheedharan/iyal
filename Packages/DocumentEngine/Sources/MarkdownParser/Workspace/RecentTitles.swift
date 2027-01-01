// R7-09 (FR-WS-006, AC-WORK-017): menu titles for the recent files that tell two files with the same name apart. Pure.
//
// Rules (checked by `RecentTitlesTests`):
//   - A file whose name is unique in the list shows only the name: `notes.md`.
//   - Files that share a name also show their parent folder: `notes.md — Work` and `notes.md — Home`. If those folder names are the
//     same too, more of the path is added from the right (`a/Work`, `b/Work`) until the titles differ.
//   - A file in the workspace root shows `rootName` as its folder (the app passes the name of the open folder).
//   - The tooltip is always the full workspace-relative path.
//   - Names are compared as canonical text, ignoring case. The titles keep the order of the input.

import Foundation

public enum RecentTitles {
    public struct Title: Sendable, Equatable {
        public let path: String
        public let title: String
        public let tooltip: String
    }

    public static let separator = " \u{2014} "

    public static func titles(for paths: [String], rootName: String) -> [Title] {
        let parts = paths.map { $0.split(separator: "/", omittingEmptySubsequences: true).map(String.init) }
        var groups: [String: [Int]] = [:]
        for (i, p) in parts.enumerated() { groups[fold(p.last ?? ""), default: []].append(i) }
        var depth = [Int](repeating: 0, count: paths.count)  // 0: the name only
        for (_, members) in groups where members.count > 1 {
            var d = 1
            let maxDepth = (members.map { parts[$0].count }.max() ?? 1)
            while d <= maxDepth {
                for m in members { depth[m] = d }
                let labels = members.map { label(parts[$0], depth: d, rootName: rootName) }
                if Set(labels.map(fold)).count == labels.count { break }
                d += 1
            }
        }
        return paths.indices.map { i in
            let name = parts[i].last ?? paths[i]
            let title = depth[i] == 0 ? name : name + separator + label(parts[i], depth: depth[i], rootName: rootName)
            return Title(path: paths[i], title: title, tooltip: paths[i])
        }
    }

    /// The last `depth` folder names above the file, joined with `/`. A path with fewer folders ends at the root name.
    private static func label(_ parts: [String], depth: Int, rootName: String) -> String {
        let folders = Array(parts.dropLast())
        if folders.isEmpty { return rootName }
        var names = Array(folders.suffix(depth))
        if depth > folders.count { names.insert(rootName, at: 0) }
        return names.joined(separator: "/")
    }

    private static func fold(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
}
