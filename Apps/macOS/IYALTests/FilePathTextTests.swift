// covers: AC-WORK-008
import XCTest
@testable import IYAL

final class FilePathTextTests: XCTestCase {
    private let root = URL(fileURLWithPath: "/Users/someone/Notes")

    private func rel(_ path: String, root: URL? = nil) -> String? {
        FilePathText.relativePath(of: URL(fileURLWithPath: path), in: root ?? self.root)
    }

    func testTheRelativePathUsesSlashesAndHasNoLeadingSlash() {
        XCTAssertEqual(rel("/Users/someone/Notes/a.md"), "a.md")
        XCTAssertEqual(rel("/Users/someone/Notes/docs/sub/b.md"), "docs/sub/b.md")
    }

    func testTheRelativePathNeverHoldsTheHomeFolder() {
        let text = rel("/Users/someone/Notes/docs/b.md") ?? ""
        XCTAssertFalse(text.contains("someone"))
        XCTAssertFalse(text.hasPrefix("/"))
    }

    func testSpacesTamilAndEmojiNamesStayWhole() {
        XCTAssertEqual(rel("/Users/someone/Notes/my notes/தமிழ் குறிப்பு.md"), "my notes/தமிழ் குறிப்பு.md")
        XCTAssertEqual(rel("/Users/someone/Notes/\u{1F600} day.md"), "\u{1F600} day.md")
    }

    func testAFileOutsideTheWorkspaceIsRefused() {
        XCTAssertNil(rel("/Users/someone/Other/a.md"))
        XCTAssertNil(rel("/Users/someone/NotesExtra/a.md"), "a folder with the same start is not inside")
        XCTAssertNil(rel("/Users/someone/Notes/../Other/a.md"))
        XCTAssertNil(rel("/Users/someone/Notes"), "the folder itself has no relative path")
    }

    func testDotPartsAreSettledBeforeComparing() {
        XCTAssertEqual(rel("/Users/someone/Notes/docs/../a.md"), "a.md")
        XCTAssertEqual(rel("/Users/someone/Notes/./docs/b.md"), "docs/b.md")
    }

    func testTheSystemPrivatePrefixAndSpellingsOfTamilMatch() {
        XCTAssertEqual(rel("/private/var/x/Notes/a.md", root: URL(fileURLWithPath: "/var/x/Notes")), "a.md")
        let combined = "/Users/someone/Notes/\u{0BCA}.md"          // ொ as one letter
        let split = "/Users/someone/Notes/\u{0BC6}\u{0BBE}.md"     // ெ + ா, the same syllable written in two parts
        XCTAssertEqual(rel(combined)?.precomposedStringWithCanonicalMapping, rel(split)?.precomposedStringWithCanonicalMapping)
    }

    func testTheFullPathIsTheSystemPath() {
        XCTAssertEqual(FilePathText.absolutePath(of: URL(fileURLWithPath: "/a/b/../c.md")), "/a/c.md")
    }
}
