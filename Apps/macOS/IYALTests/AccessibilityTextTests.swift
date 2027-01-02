// covers: AC-UX-002
// covers: AC-UX-001
// A11Y-1: the words VoiceOver reads for sidebar rows and the status bar.
import XCTest
@testable import IYAL

final class AccessibilityTextTests: XCTestCase {
    func testAPlainFileSaysItsNameAndKind() {
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "notes.md", kind: .file), "notes.md, file")
    }

    func testAFolderSaysOpenOrClosed() {
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "docs", kind: .folder, isOpen: true), "docs, folder, open")
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "docs", kind: .folder), "docs, folder, closed")
    }

    func testEveryGitMarkIsSpokenInWordsNotLetters() {
        let marks: [GitMarkIndex.Mark] = [.modified, .added, .untracked, .deleted, .renamed, .conflicted]
        for mark in marks {
            let label = AccessibilityText.sidebarRow(name: "a.md", kind: .file, mark: mark)
            XCTAssertTrue(label.hasPrefix("a.md, file, "), label)
            XCTAssertGreaterThan(label.count, "a.md, file, ".count + 5, label)
            XCTAssertFalse(label.hasSuffix(", \(mark.rawValue)"), label)
        }
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "a.md", kind: .file, mark: .untracked), "a.md, file, new, not yet in Git")
    }

    func testAFolderWithChangesInsideSaysSo() {
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "docs", kind: .folder, folderHasChanges: true), "docs, folder, closed, has changes in Git")
    }

    func testTheFixedOrderWithEveryState() {
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "x", kind: .file, isUnreadable: true, mark: .modified, isEdited: true),
                       "x, file, can\u{2019}t be read, changed in Git, unsaved changes")
    }

    func testALongTamilNameIsKeptWhole() {
        let name = String(repeating: "குறிப்புகள் ", count: 20) + ".md"
        XCTAssertTrue(AccessibilityText.sidebarRow(name: name, kind: .file).hasPrefix(name + ", file"))
    }

    func testNoStateGivesAnEmptyLabel() {
        XCTAssertEqual(AccessibilityText.sidebarRow(name: "", kind: .file), "Unnamed, file")
        XCTAssertFalse(AccessibilityText.sidebarRow(name: "", kind: .folder, isOpen: true, isUnreadable: true, folderHasChanges: true, isEdited: true).isEmpty)
    }

    func testTheFileFormatSpellsOutTheLineEnding() {
        XCTAssertEqual(AccessibilityText.fileFormat("UTF-8, LF"), "UTF-8, line ending line feed")
        XCTAssertEqual(AccessibilityText.fileFormat("UTF-8, CRLF"), "UTF-8, line ending carriage return and line feed")
        XCTAssertEqual(AccessibilityText.fileFormat("UTF-16"), "UTF-16")
        XCTAssertEqual(AccessibilityText.fileFormat("UTF-8, mixed"), "UTF-8, mixed")
    }
}
