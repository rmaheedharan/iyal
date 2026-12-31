// R5-12 Sort By: puts the rows of the folder tree in the chosen order (FR-WS-002, AC-WORK-002). The order is `SidebarSort`
// (pure). Only the order of the rows on screen changes: the folder, the file list and Open Quickly are not touched.
import Foundation
import MarkdownParser

extension SidebarSortKey {
    /// The app setting (UserDefaults), shared by every window.
    static let storageKey = "IYAL.sidebarSort"
}

extension Array where Element == WorkspaceNode {
    /// These rows and, below each folder, its rows, in the order `key` gives. An "Access Needed" child stays where it is.
    func sortedForSidebar(_ key: SidebarSortKey) -> [WorkspaceNode] {
        SidebarSort.ordered(self, by: key) {
            SidebarSortInfo(name: $0.name, isFolder: $0.kind == .folder, modified: $0.modified)
        }.map { node in
            guard var children = node.children, node.kind == .folder else { return node }
            if !node.isUnreadable { children = children.sortedForSidebar(key) }
            var copy = node
            copy.children = children
            return copy
        }
    }
}
