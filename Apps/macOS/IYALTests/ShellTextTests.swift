// covers: AC-WORK-001
// covers: AC-UX-006
import XCTest
@testable import IYAL

final class ShellTextTests: XCTestCase {
    func testTheWelcomeStateHasOneActionNamedOpenFolder() {
        XCTAssertEqual(ShellText.openFolderTitle, "Open Folder\u{2026}", "the same name as File > Open Folder")
        XCTAssertFalse(ShellText.welcomeTitle.isEmpty)
        XCTAssertTrue(ShellText.welcomeMessage.hasSuffix("."))
    }

    func testThePlaceholderSaysWhatToDoNext() {
        XCTAssertEqual(ShellText.noDocumentTitle, "No Document Selected")
        XCTAssertEqual(ShellText.noDocumentMessage, "Select a Markdown file in the sidebar.")
    }

    func testTheDefaultWindowSizeIsTheContractSize() {
        XCTAssertEqual(ShellText.defaultWidth, 1180)
        XCTAssertEqual(ShellText.defaultHeight, 760)
    }
}
