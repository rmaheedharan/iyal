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

    // A to B file switch (Vignesh, PR 209): the old file's map is never moved onto the new file's text.
    @MainActor
    func testSwitchingFilesDropsTheOldMapAndDoesNotMoveItOntoTheNewText() async {
        let bars = ChangeBars()
        let tools = EditorTools()
        bars.pause = .milliseconds(10)
        let root = URL(fileURLWithPath: "/tmp/iyal-changebars-test")
        bars.read = { path, _ in path == "a.md" ? LineChangeMap(marks: [1: .added]) : nil }
        bars.reload(path: "a.md", root: root, tools: tools) { ("one\ntwo\n", true) }
        await bars.readTask?.value
        XCTAssertNotNil(bars.map)
        bars.reload(path: "b.md", root: root, tools: tools) { ("other\n", true) }
        XCTAssertNil(bars.map, "the old file's map is cleared at once")
        bars.textChanged(to: "other text\n", tools: tools)
        await bars.moveTask?.value
        await bars.readTask?.value
        XCTAssertNil(bars.map)
    }

    @MainActor
    func testTypingDoesNotCancelAPendingReadForTheSameFile() async {
        let bars = ChangeBars()
        let tools = EditorTools()
        bars.pause = .milliseconds(10)
        let root = URL(fileURLWithPath: "/tmp/iyal-changebars-test")
        bars.read = { _, _ in LineChangeMap(marks: [1: .changed]) }
        bars.reload(path: "a.md", root: root, tools: tools) { ("one\n", true) }
        bars.textChanged(to: "one!\n", tools: tools)  // no map yet: nothing to move, the read goes on
        await bars.readTask?.value
        XCTAssertEqual(bars.map?.marks[1], .changed)
    }
}
