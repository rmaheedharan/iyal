// Non-UI workspace file logic for the walking skeleton.
// Requirements/acceptance: AC-WORK-002 (open existing workspace without rewriting contents),
// AC-WORK-003 (partial: native folder selection, no bookmark persistence; panel lives in the UI layer),
// AC-WORK-004 (partial, not yet evidenced: open/edit/save, no offline check), AC-DOC-006 (partial: save and reopen). Invariant: nothing is ever created in the workspace except the saved file itself.
import Foundation

struct WorkspaceFile: Hashable, Sendable, Identifiable {
    /// Path relative to the workspace root, for display and sorting.
    let relativePath: String
    let url: URL
    var id: URL { url }
}

enum WorkspaceFiles {
    static let markdownExtensions: Set<String> = ["md", "markdown"]

    /// Markdown files below `root`, recursive, hidden files and folders skipped, sorted by relative path.
    static func listMarkdownFiles(in root: URL) -> [WorkspaceFile] {
        let base = root.resolvingSymlinksInPath()
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        var result: [WorkspaceFile] = []
        for case let url as URL in enumerator {
            guard markdownExtensions.contains(url.pathExtension.lowercased()),
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  url.path.hasPrefix(prefix) else { continue }
            result.append(WorkspaceFile(relativePath: String(url.path.dropFirst(prefix.count)), url: url))
        }
        return result.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    static func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// Atomic UTF-8 write to the same file. Foundation writes a temporary sibling and renames it over the target,
    /// so no extra file remains on success or failure.
    static func save(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
