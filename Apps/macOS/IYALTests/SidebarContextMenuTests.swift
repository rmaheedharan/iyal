// covers: AC-WORK-002
// Sidebar context menu (SHIP-09), part of browsing the folder (FR-WS-002): UXC-SHELL-01-S23 menu items per row
// kind, S12 (no rename/delete/new items).
import AppKit
import XCTest
@testable import IYAL

final class SidebarContextMenuTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/tmp/ws", isDirectory: true)

    private func file(_ rel: String) -> WorkspaceNode {
        WorkspaceNode(kind: .file, name: (rel as NSString).lastPathComponent, relativePath: rel,
                      url: root.appendingPathComponent(rel))
    }

    func testFileRowOffersOpenRevealAndBothCopyPaths() {
        XCTAssertEqual(SidebarMenuItem.items(for: file("notes/a.md"), hasWorkspace: true),
                       [.openWithDefaultApplication, .revealInFinder, .copyPath, .copyRelativePath])
    }

    func testFolderRowHasNoOpenItem() {
        let folder = WorkspaceNode(kind: .folder, name: "notes", relativePath: "notes",
                                   url: root.appendingPathComponent("notes"), children: [])
        XCTAssertEqual(SidebarMenuItem.items(for: folder, hasWorkspace: true),
                       [.revealInFinder, .copyPath, .copyRelativePath])
    }

    func testBlankAreaShowsOnlyRevealWorkspace() {
        XCTAssertEqual(SidebarMenuItem.items(for: nil, hasWorkspace: true), [.revealWorkspaceInFinder])
        XCTAssertEqual(SidebarMenuItem.items(for: nil, hasWorkspace: false), [])
    }

    func testAccessNeededRowHasNoMenu() {
        let row = WorkspaceNode(kind: .accessNeeded, name: "Access Needed", relativePath: "locked",
                                url: root.appendingPathComponent("locked"))
        XCTAssertEqual(SidebarMenuItem.items(for: row, hasWorkspace: true), [])
    }

    func testNoRenameDeleteOrNewItems() {
        // UXC-SHELL-01-S12: these arrive with UX-21; no disabled stubs.
        let all = [file("a.md")].flatMap { SidebarMenuItem.items(for: $0, hasWorkspace: true) }
            + SidebarMenuItem.items(for: nil, hasWorkspace: true)
        for item in all {
            for word in ["Rename", "Delete", "Trash", "New"] {
                XCTAssertFalse(item.title.contains(word), item.title)
            }
        }
    }

    func testNodeLookupFindsNestedRowsById() {
        let tamil = file("\u{0B95}\u{0BC1}\u{0BB1}\u{0BBF}\u{0BAA}\u{0BCD}\u{0BAA}\u{0BC1}/b.md")
        let folder = WorkspaceNode(kind: .folder, name: "x", relativePath: "x", url: root, children: [tamil])
        XCTAssertEqual(SidebarMenuItem.node(withID: tamil.id, in: [folder]), tamil)
        XCTAssertNil(SidebarMenuItem.node(withID: "missing.md", in: [folder]))
    }

    func testCopyPutsPlainUnquotedPathOnPasteboard() {
        let board = NSPasteboard(name: NSPasteboard.Name("iyal-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let node = file("My Notes/\u{0B87}\u{0BAF}\u{0BB2}\u{0BCD} 1.md")
        SidebarMenuItem.copy(node.url.path, to: board)
        XCTAssertEqual(board.string(forType: .string), "/tmp/ws/My Notes/\u{0B87}\u{0BAF}\u{0BB2}\u{0BCD} 1.md")
        SidebarMenuItem.copy(node.relativePath, to: board)
        XCTAssertEqual(board.string(forType: .string), "My Notes/\u{0B87}\u{0BAF}\u{0BB2}\u{0BCD} 1.md")
        XCTAssertEqual(board.pasteboardItems?.count, 1)
    }
}
