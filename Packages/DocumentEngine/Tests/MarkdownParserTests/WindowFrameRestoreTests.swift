// covers: AC-WORK-016
// Safe window frame restore (R7-10, FR-WS-004). Pure.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct WindowFrameRestoreTests {
    typealias F = WindowFrameRestore.Frame
    private let main = F(x: 0, y: 0, width: 1440, height: 900)
    private let second = F(x: 1440, y: 0, width: 1920, height: 1080)
    private let minimum = WindowFrameRestore.Size(width: 400, height: 300)

    private func restore(_ saved: F, screens: [F]? = nil) -> F {
        WindowFrameRestore.restore(saved: saved, screens: screens ?? [main, second], minimum: minimum)
    }

    @Test func aGoodFrameIsReturnedUnchanged() {
        let f = F(x: 100, y: 100, width: 800, height: 600)
        #expect(restore(f) == f)
    }

    @Test func aFrameOnAMissingSecondScreenMovesToTheMainScreen() {
        let f = F(x: 2000, y: 100, width: 800, height: 600)
        #expect(restore(f, screens: [main]) == F(x: 640, y: 100, width: 800, height: 600))
    }

    @Test func aFrameLargerThanTheScreenIsShrunk() {
        let r = restore(F(x: -50, y: -20, width: 3000, height: 2000), screens: [main])
        #expect(r == F(x: 0, y: 0, width: 1440, height: 900))
    }

    @Test func aFrameThatSticksOutIsMovedBackInside() {
        let r = restore(F(x: 1200, y: 700, width: 800, height: 600), screens: [main])
        #expect(r == F(x: 640, y: 300, width: 800, height: 600))
    }

    @Test func aFrameAcrossTwoScreensSideBySideIsGood() {
        let f = F(x: 1000, y: 100, width: 900, height: 600)
        #expect(restore(f) == f)
    }

    @Test func aTooSmallFrameGetsTheMinimumSize() {
        let r = restore(F(x: 10, y: 10, width: 100, height: 100))
        #expect(r == F(x: 10, y: 10, width: 400, height: 300))
    }

    @Test func theMinimumNeverMakesTheFrameLargerThanTheScreen() {
        let tiny = F(x: 0, y: 0, width: 300, height: 200)
        let r = restore(F(x: 0, y: 0, width: 100, height: 100), screens: [tiny])
        #expect(r == tiny)
    }

    @Test func theScreenWithTheMostOverlapIsChosen() {
        let r = restore(F(x: 1300, y: 100, width: 2500, height: 600))
        #expect(r.x >= 1440 && r.x + r.width <= 3360)
        #expect(r.width == 1920)
    }

    @Test func noScreensOnlyEnforcesTheMinimum() {
        #expect(restore(F(x: 5, y: 5, width: 100, height: 800), screens: []) == F(x: 5, y: 5, width: 400, height: 800))
    }

    @Test func nonFiniteNumbersGiveAFrameOnTheMainScreen() {
        let r = restore(F(x: .nan, y: .infinity, width: .nan, height: 500))
        #expect(r.x.isFinite && r.y.isFinite && r.width == 400 && r.height == 500)
        #expect(r.x >= 0 && r.x + r.width <= 1440)
    }

    @Test func aFrameInTheGapBetweenScreensMovesIn() {
        let a = F(x: 0, y: 0, width: 1000, height: 800)
        let b = F(x: 1500, y: 0, width: 1000, height: 800)
        let r = restore(F(x: 1050, y: 100, width: 400, height: 400), screens: [a, b])
        #expect(r == F(x: 600, y: 100, width: 400, height: 400))
    }
}
