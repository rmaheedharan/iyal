// Non-UI workspace file logic. Folder tree: FR-WS-002, AC-WORK-002; UXC-SHELL-01-S01, S08, S10 (SHIP-04).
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

/// One row of the sidebar tree (UXC-SHELL-01 section 5). Read-only snapshot; never written back to disk.
struct WorkspaceNode: Hashable, Sendable, Identifiable {
    enum Kind: Hashable, Sendable {
        case folder
        case file
        /// Non-selectable child of an unreadable folder (UXC-SHELL-01-S08).
        case accessNeeded
    }

    let kind: Kind
    /// Name as the file system gives it (UXC-SHELL-01-S10).
    let name: String
    /// Path relative to the workspace root; unique per row.
    let relativePath: String
    let url: URL
    /// Folder that the app could not list (UXC-SHELL-01-S08).
    var isUnreadable = false
    /// Folders: children (possibly empty). Files: nil, so the outline shows no disclosure triangle.
    var children: [WorkspaceNode]?

    var id: String { kind == .accessNeeded ? relativePath + "/\u{0}access-needed" : relativePath }
    var isMarkdown: Bool { kind == .file && WorkspaceFiles.markdownExtensions.contains(url.pathExtension.lowercased()) }
    var file: WorkspaceFile? { kind == .file ? WorkspaceFile(relativePath: relativePath, url: url) : nil }
}

/// Result of listing a workspace root.
struct WorkspaceTree: Sendable, Equatable {
    var nodes: [WorkspaceNode]
    /// The root itself could not be listed (UXC-SHELL-01-P15).
    var rootUnreadable: Bool

    /// All file rows, depth first in display order.
    var allFiles: [WorkspaceNode] {
        var out: [WorkspaceNode] = []
        func walk(_ list: [WorkspaceNode]) {
            for n in list {
                if n.kind == .file { out.append(n) }
                if let c = n.children { walk(c) }
            }
        }
        walk(nodes)
        return out
    }
}

enum WorkspaceFiles {
    static let markdownExtensions: Set<String> = ["md", "markdown"]

    /// Full folder tree below `root` (UXC-SHELL-01 5.1): folders first, then files; each group in Finder-like
    /// natural order ("2.md" before "10.md", case-insensitive, locale-aware). Names starting with "." (and so `.git`)
    /// are not shown. A folder that cannot be listed is kept and marked unreadable; its siblings still load.
    /// Symbolic links are listed but never followed into, so a link cycle cannot recurse (full S09 is a follow-up).
    /// Blocking file-system work: call it off the main thread.
    static func listTree(in root: URL) -> WorkspaceTree {
        let base = root.resolvingSymlinksInPath()
        do {
            return WorkspaceTree(nodes: try children(of: base, relative: ""), rootUnreadable: false)
        } catch {
            return WorkspaceTree(nodes: [], rootUnreadable: true)
        }
    }

    private static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]

    private static func children(of dir: URL, relative: String) throws -> [WorkspaceNode] {
        let urls = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [])
        var folders: [WorkspaceNode] = []
        var files: [WorkspaceNode] = []
        for url in urls {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            let rel = relative.isEmpty ? name : relative + "/" + name
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isLink = values?.isSymbolicLink == true
            if values?.isDirectory == true && !isLink {
                var node = WorkspaceNode(kind: .folder, name: name, relativePath: rel, url: url, children: [])
                do {
                    node.children = try children(of: url, relative: rel)
                } catch {
                    node.isUnreadable = true
                    node.children = [WorkspaceNode(kind: .accessNeeded, name: "Access Needed", relativePath: rel, url: url)]
                }
                folders.append(node)
            } else {
                files.append(WorkspaceNode(kind: .file, name: name, relativePath: rel, url: url))
            }
        }
        let order: (WorkspaceNode, WorkspaceNode) -> Bool = {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return folders.sorted(by: order) + files.sorted(by: order)
    }

    /// Markdown files below `root`, recursive, hidden files and folders skipped, sorted by relative path.
    static func listMarkdownFiles(in root: URL) -> [WorkspaceFile] {
        listTree(in: root).allFiles
            .filter(\.isMarkdown)
            .compactMap(\.file)
            .sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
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
