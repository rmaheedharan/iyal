// covers: AC-TERM-002
// FR-TERM-009: Open Terminal Here starts a terminal in the folder of the open document, never outside the workspace.
import XCTest
import TerminalEngine
@testable import IYAL

final class TerminalOpenHereTests: XCTestCase {
    private var root: URL!
    private var outside: URL!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-here-\(UUID().uuidString)")
        root = base.appendingPathComponent("ws")
        outside = base.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("notes/deep"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        root = root.resolvingSymlinksInPath()
        outside = outside.resolvingSymlinksInPath()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }

    @MainActor func testFolderOfADocumentInASubfolder() {
        let file = root.appendingPathComponent("notes/deep/a.md")
        XCTAssertEqual(TerminalPanelModel.folder(containing: file, inside: root)?.path, root.appendingPathComponent("notes/deep").path)
    }

    @MainActor func testDocumentAtTheRootGivesTheRoot() {
        XCTAssertEqual(TerminalPanelModel.folder(containing: root.appendingPathComponent("a.md"), inside: root)?.path, root.path)
    }

    @MainActor func testNothingOpenOrNoWorkspaceGivesNil() {
        XCTAssertNil(TerminalPanelModel.folder(containing: nil, inside: root))
        XCTAssertNil(TerminalPanelModel.folder(containing: root.appendingPathComponent("a.md"), inside: nil))
    }

    @MainActor func testAFolderThatIsGoneGivesNil() {
        XCTAssertNil(TerminalPanelModel.folder(containing: root.appendingPathComponent("gone/a.md"), inside: root))
    }

    @MainActor func testAFileOutsideTheWorkspaceOrOnASiblingPrefixGivesNil() throws {
        XCTAssertNil(TerminalPanelModel.folder(containing: outside.appendingPathComponent("a.md"), inside: root))
        let sibling = root.deletingLastPathComponent().appendingPathComponent("ws-other")   // same prefix as "ws"
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        XCTAssertNil(TerminalPanelModel.folder(containing: sibling.appendingPathComponent("a.md"), inside: root))
    }

    @MainActor func testALinkedFolderLeadingOutsideGivesNil() throws {
        let link = root.appendingPathComponent("notes/out")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        XCTAssertNil(TerminalPanelModel.folder(containing: link.appendingPathComponent("a.md"), inside: root))
    }

    @MainActor func testOpenHereStartsTheSessionInTheDocumentFolder() {
        let panel = TerminalPanelModel()
        var started: [String] = []
        panel.makeLaunch = { folder in
            started.append(folder)
            return ShellLaunch(executable: "/bin/sh", arguments: ["sh", "-c", "exit 0"],
                               environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm-256color"], workingDirectory: folder)
        }
        panel.workspaceRoot = root
        XCTAssertFalse(panel.canOpenHere)                       // no document open yet
        XCTAssertNil(panel.newSessionHere())
        panel.activeDocument = root.appendingPathComponent("notes/a.md")
        XCTAssertTrue(panel.canOpenHere)
        XCTAssertNotNil(panel.newSessionHere())
        XCTAssertEqual(started, [root.appendingPathComponent("notes").path])
        panel.workspaceMissing = true
        XCTAssertFalse(panel.canOpenHere)                       // same rule as New Terminal
        panel.closeAll()
    }

    // TERM-HERE-F1: folder names with blanks, Tamil letters, quotes, a leading dash or a shell mark are used as they are.
    @MainActor func testOddFolderNamesAreUsedAsTheyAre() throws {
        let names = ["My Notes", "\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}", "it's \"quoted\"", "-dash", "a;b $HOME `x`", "tab\tname"]
        for name in names {
            let folder = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let found = TerminalPanelModel.folder(containing: folder.appendingPathComponent("a.md"), inside: root)
            XCTAssertEqual(found?.path, folder.path, name)
            let panel = TerminalPanelModel()
            var started: [String] = []
            panel.makeLaunch = { folder in
                started.append(folder)
                return ShellLaunch(executable: "/bin/sh", arguments: ["sh", "-c", "exit 0"],
                                   environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm-256color"], workingDirectory: folder)
            }
            panel.workspaceRoot = root
            panel.activeDocument = folder.appendingPathComponent("a.md")
            XCTAssertNotNil(panel.newSessionHere(), name)
            XCTAssertEqual(started, [folder.path], name)
            panel.closeAll()
        }
    }
}
