// covers: AC-WORK-002
// Sidebar context menu (SHIP-09), part of browsing the folder (FR-WS-002): UXC-SHELL-01-S23 menu items per row
// kind. UXC-FILEOPS-01 section 3 (SHIP-11, SHIP-12): New items first, Rename and Move To..., the S23 items, and Move to
// Trash last, with separators between the groups.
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
                       [.newMarkdownFile, .newFolder, .rename, .moveTo, .openInNewTab, .openWithDefaultApplication, .revealInFinder,
                        .copyPath, .copyRelativePath, .moveToTrash])
    }

    func testFolderRowHasNoOpenItem() {
        let folder = WorkspaceNode(kind: .folder, name: "notes", relativePath: "notes",
                                   url: root.appendingPathComponent("notes"), children: [])
        XCTAssertEqual(SidebarMenuItem.items(for: folder, hasWorkspace: true),
                       [.newMarkdownFile, .newFolder, .rename, .moveTo, .findInFolder, .revealInFinder, .copyPath,
                        .copyRelativePath, .moveToTrash])
    }

    func testBlankAreaShowsNewAndRevealWorkspace() {
        XCTAssertEqual(SidebarMenuItem.items(for: nil, hasWorkspace: true),
                       [.newMarkdownFile, .newFolder, .revealWorkspaceInFinder])
        XCTAssertEqual(SidebarMenuItem.items(for: nil, hasWorkspace: false), [])
    }

    func testAccessNeededRowHasNoMenu() {
        let row = WorkspaceNode(kind: .accessNeeded, name: "Access Needed", relativePath: "locked",
                                url: root.appendingPathComponent("locked"))
        XCTAssertEqual(SidebarMenuItem.items(for: row, hasWorkspace: true), [])
    }

    func testRenameMoveAndTrashItemsAreOnRowsOnly() {
        // UXC-FILEOPS-01 M03..M05: row menus have them (greyed by the model when they cannot apply); the blank area has none.
        let blank = SidebarMenuItem.items(for: nil, hasWorkspace: true)
        for item in [SidebarMenuItem.rename, .moveTo, .moveToTrash] { XCTAssertFalse(blank.contains(item)) }
        XCTAssertEqual(SidebarMenuItem.items(for: file("a.md"), hasWorkspace: true).last, .moveToTrash)
        XCTAssertEqual(SidebarMenuItem.newMarkdownFile.title, "New Markdown File")
        XCTAssertEqual(SidebarMenuItem.newFolder.title, "New Folder")
        XCTAssertEqual(SidebarMenuItem.moveTo.title, "Move To\u{2026}")
        XCTAssertEqual(SidebarMenuItem.moveToTrash.title, "Move to Trash")
    }

    func testSeparatorAfterNewAndBeforeFinderItems() {
        let items = SidebarMenuItem.items(for: file("a.md"), hasWorkspace: true)
        // After the New items, after Move To..., before the Finder items, and before Move to Trash.
        XCTAssertEqual(items.indices.filter { SidebarMenuItem.hasDivider(before: $0, in: items) }, [2, 4, 6, 9])
        let blank = SidebarMenuItem.items(for: nil, hasWorkspace: true)
        XCTAssertEqual(blank.indices.filter { SidebarMenuItem.hasDivider(before: $0, in: blank) }, [2])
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
