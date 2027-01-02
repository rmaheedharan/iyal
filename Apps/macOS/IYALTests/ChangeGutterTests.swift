// covers: AC-WORK-009
// GIT-GUTTER-2: the pure part of the editor's change bars (regions and line places to bars).
import XCTest
@testable import IYAL

final class ChangeGutterTests: XCTestCase {
    /// Ten lines, 20 points each, from y = 0.
    private let frame: (Int) -> (y: Double, height: Double)? = { $0 >= 0 && $0 < 10 ? (Double($0) * 20, 20) : nil }
    private let everything = 0.0...1000.0

    private func bars(_ regions: [ChangeGutter.Region], lines: Int = 10, visible: ClosedRange<Double>? = nil) -> [ChangeGutter.Bar] {
        ChangeGutter.bars(for: regions, lineCount: lines, visible: visible ?? everything, frame: frame)
    }

    func testAddedAndChangedRegionsCoverTheirLines() {
        let result = bars([.init(.added, line: 1, lineCount: 2), .init(.changed, line: 5)])
        XCTAssertEqual(result, [.init(kind: .added, y: 20, height: 40), .init(kind: .changed, y: 100, height: 20)])
    }

    func testAdjacentRegionsOfOneKindJoinButDifferentKindsDoNot() {
        let joined = bars([.init(.added, line: 2), .init(.added, line: 3)])
        XCTAssertEqual(joined, [.init(kind: .added, y: 40, height: 40)])
        let apart = bars([.init(.added, line: 2), .init(.changed, line: 3)])
        XCTAssertEqual(apart.count, 2)
    }

    func testRemovedLinesMakeASmallMarkAtTheTopOfTheNextLine() {
        let result = bars([.init(.removed, line: 4, lineCount: 9)])
        XCTAssertEqual(result, [.init(kind: .removed, y: 80 - 1.5, height: 3)])
    }

    func testRemovedAtTheEndOfTheTextMarksTheBottomOfTheLastLine() {
        let result = bars([.init(.removed, line: 10)])
        XCTAssertEqual(result, [.init(kind: .removed, y: 200 - 1.5, height: 3)])
    }

    func testBarsAreCutToTheVisibleBandAndOutsideRegionsAreDropped() {
        let result = bars([.init(.changed, line: 0, lineCount: 4), .init(.added, line: 9)], visible: 30.0...70.0)
        XCTAssertEqual(result, [.init(kind: .changed, y: 30, height: 40)])
    }

    func testRegionsPastTheEndAreCutAndEmptyTextHasNoBars() {
        XCTAssertEqual(bars([.init(.added, line: 8, lineCount: 50)]), [.init(kind: .added, y: 160, height: 40)])
        XCTAssertEqual(bars([.init(.added, line: 12)]), [])
        XCTAssertEqual(bars([.init(.added, line: 0)], lines: 0), [])
    }

    func testLinesThatAreNotLaidOutAreSkippedAndOrderDoesNotMatter() {
        let result = ChangeGutter.bars(for: [.init(.changed, line: 7), .init(.added, line: 1)], lineCount: 10, visible: everything) { line in
            line == 7 ? nil : (Double(line) * 20, 20)
        }
        XCTAssertEqual(result, [.init(kind: .added, y: 20, height: 20)])
    }

    func testRegionsFarFromTheVisibleLinesAreNeverAskedFor() {
        var asked: [Int] = []
        let result = ChangeGutter.bars(for: [.init(.added, line: 0), .init(.changed, line: 4), .init(.added, line: 9)],
                                       lineCount: 10, visible: everything, visibleLines: 3...5) { line in
            asked.append(line)
            return (Double(line) * 20, 20)
        }
        XCTAssertEqual(result, [.init(kind: .changed, y: 80, height: 20)])
        XCTAssertEqual(asked, [4, 4])
    }

    func testTheShowSettingDefaultsToOnAndFollowsTheStoredChoice() {
        let name = "ChangeGutterTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(ChangeGutter.isShown(in: defaults))
        defaults.set(false, forKey: ChangeGutter.showKey)
        XCTAssertFalse(ChangeGutter.isShown(in: defaults))
    }
}
