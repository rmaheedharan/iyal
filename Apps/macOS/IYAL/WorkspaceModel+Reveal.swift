// R5-09 Reveal in Sidebar (FR-WS-002). Only view state changes: nothing is written to the workspace.
import Foundation

extension WorkspaceModel {
    /// A document is open in a folder that is shown.
    var canRevealInSidebar: Bool { root != nil && selection != nil }

    /// Opens every folder above the open document, selects its row and asks the sidebar to scroll to it.
    func revealInSidebar() {
        guard canRevealInSidebar, let file = selection else { return }
        var folder = (file.relativePath as NSString).deletingLastPathComponent
        while !folder.isEmpty {
            expandedFolders.insert(folder)
            folder = (folder as NSString).deletingLastPathComponent
        }
        sidebarSelection = file.relativePath
        revealRequest += 1
    }
}
