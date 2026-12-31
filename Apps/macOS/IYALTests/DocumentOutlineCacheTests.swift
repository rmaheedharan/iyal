// covers: AC-DOC-011
// covers: AC-NFR-001
// OUTLINE-F2: the outline of a big file is cheap to build, and the same text always gives the same list, so the view can build it once per
// text version (`.task(id: text)` in OutlineList) without the list changing under the user.
import XCTest
@testable import IYAL

final class DocumentOutlineCacheTests: XCTestCase {
    private func bigText(lines: Int) -> String {
        var out = ""
        out.reserveCapacity(lines * 30)
        for i in 0..<lines {
            if i % 1000 == 0 { out += "## Section \(i / 1000)\n" }
            else if i % 5000 == 1 { out += "### தலைப்பு \(i)\n" }
            else { out += "Line \(i) of text\n" }
        }
        return out
    }

    func testTheSameTextGivesTheSameList() {
        let text = bigText(lines: 20_000)
        XCTAssertEqual(DocumentOutline.items(in: text), DocumentOutline.items(in: text))
    }

    func testAChangedTextGivesANewList() {
        let text = bigText(lines: 2_000)
        let before = DocumentOutline.items(in: text)
        let after = DocumentOutline.items(in: text + "\n# One more\n")
        XCTAssertEqual(after.count, before.count + 1)
        XCTAssertEqual(after.last?.displayTitle, "One more")
    }

    func testATextOverTheLimitGivesNoOutlineInsteadOfASlowScan() {
        let text = String(repeating: "# a\n", count: DocumentOutline.maxUnits / 4 + 10)
        XCTAssertTrue(DocumentOutline.items(in: text).isEmpty)
    }

    func testTwoHundredThousandLinesAreScannedInsideTheBudget() {
        let text = bigText(lines: 200_000)
        let start = Date()
        let items = DocumentOutline.items(in: text)
        let seconds = Date().timeIntervalSince(start)
        XCTAssertEqual(items.filter { $0.level == 2 }.count, 200)
        XCTAssertLessThan(seconds, 5.0, "a 200,000 line scan took \(seconds) s")
    }
}
