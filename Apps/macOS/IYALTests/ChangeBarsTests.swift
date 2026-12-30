// covers: AC-WORK-009
// GIT-GUTTER-2: the step between the line change map (GIT-GUTTER-1) and the bars, and the line starts the ruler uses.
import XCTest
import MarkdownParser
@testable import IYAL

final class ChangeBarsTests: XCTestCase {
    func testRunsOfLinesWithTheSameMarkBecomeOneRegion() {
        let map = LineChangeMap(marks: [2: .added, 3: .added, 4: .changed, 8: .added])
        let regions = ChangeGutter.regions(from: map)
        XCTAssertEqual(regions, [.init(.added, line: 1, lineCount: 2), .init(.changed, line: 3), .init(.added, line: 7)])
    }

    func testRemovedPlacesBecomeRemovedRegionsAtTheLineAfter() {
        let map = LineChangeMap(marks: [:], removedBefore: [5])
        XCTAssertEqual(ChangeGutter.regions(from: map), [.init(.removed, line: 4)])
    }

    func testAnEmptyMapHasNoRegions() {
        XCTAssertEqual(ChangeGutter.regions(from: LineChangeMap()), [])
    }

    func testLineStartsCountUTF16UnitsAndEndAtNewlines() {
        XCTAssertEqual(ChangeGutter.lineStarts(of: ""), [0])
        XCTAssertEqual(ChangeGutter.lineStarts(of: "a\nbb\n\nc"), [0, 2, 5, 6])
        XCTAssertEqual(ChangeGutter.lineStarts(of: "a\n"), [0, 2])
        // A Tamil letter with a vowel sign is two UTF-16 units; an emoji is two.
        XCTAssertEqual(ChangeGutter.lineStarts(of: "கொ\n😀\nx"), [0, 3, 6])
    }
}
