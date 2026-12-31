// covers: AC-WORK-008
// Back and Forward between documents (R5-10, FR-WS-004). Pure.
import Testing
@testable import MarkdownParser

@Suite struct NavigationHistoryTests {
    private func opened(_ names: [String]) -> NavigationHistory {
        var h = NavigationHistory()
        for n in names { h.record(n) }
        return h
    }

    private let all: (String) -> Bool = { _ in true }

    @Test func nothingOpenedMeansNowhereToGo() {
        var h = NavigationHistory()
        #expect(!h.canGoBack && !h.canGoForward)
        #expect(h.goBack(isAvailable: all) == nil)
        #expect(h.goForward(isAvailable: all) == nil)
    }

    @Test func backAndForwardWalkTheList() {
        var h = opened(["a.md", "b.md", "c.md"])
        #expect(h.goBack(isAvailable: all) == .init(path: "b.md", skipped: 0))
        #expect(h.goBack(isAvailable: all) == .init(path: "a.md", skipped: 0))
        #expect(h.goBack(isAvailable: all) == nil)
        #expect(h.goForward(isAvailable: all) == .init(path: "b.md", skipped: 0))
        #expect(h.goForward(isAvailable: all) == .init(path: "c.md", skipped: 0))
        #expect(h.goForward(isAvailable: all) == nil)
    }

    @Test func openingTheCurrentFileAgainAddsNothing() {
        var h = opened(["a.md", "b.md"])
        h.record("b.md")
        #expect(h.paths == ["a.md", "b.md"])
        // The file that Back opens is recorded again by the app; that must not change the list.
        _ = h.goBack(isAvailable: all)
        h.record("a.md")
        #expect(h.paths == ["a.md", "b.md"] && h.currentPath == "a.md")
    }

    @Test func openingAFileAfterBackDropsTheForwardFiles() {
        var h = opened(["a.md", "b.md", "c.md"])
        _ = h.goBack(isAvailable: all)
        h.record("d.md")
        #expect(h.paths == ["a.md", "b.md", "d.md"])
        #expect(!h.canGoForward)
    }

    @Test func onlyTheLastFiftyAreKept() {
        var h = NavigationHistory()
        for n in 1...60 { h.record("f\(n).md") }
        #expect(h.paths.count == 50)
        #expect(h.paths.first == "f11.md" && h.paths.last == "f60.md")
        #expect(h.currentPath == "f60.md")
    }

    @Test func aDeletedFileIsSkippedAndRemoved() {
        var h = opened(["a.md", "gone.md", "also-gone.md", "d.md"])
        let alive: (String) -> Bool = { !$0.contains("gone") }
        #expect(h.goBack(isAvailable: alive) == .init(path: "a.md", skipped: 2))
        #expect(h.paths == ["a.md", "d.md"])
        #expect(h.goForward(isAvailable: alive) == .init(path: "d.md", skipped: 0))
    }

    @Test func forwardSkipsDeletedFilesToo() {
        var h = opened(["a.md", "gone.md", "also-gone.md", "d.md"])
        let alive: (String) -> Bool = { !$0.contains("gone") }
        _ = h.goBack(isAvailable: all); _ = h.goBack(isAvailable: all); _ = h.goBack(isAvailable: all)
        #expect(h.currentPath == "a.md")
        #expect(h.goForward(isAvailable: alive) == .init(path: "d.md", skipped: 2))
        #expect(h.paths == ["a.md", "d.md"])
    }

    @Test func whenNothingEarlierIsAvailableNothingChanges() {
        var h = opened(["gone.md", "b.md"])
        let before = h
        #expect(h.goBack(isAvailable: { $0 == "b.md" }) == nil)
        #expect(h == before)
    }

    @Test func tamilPathsWork() {
        var h = opened(["குறிப்புகள்/ஒன்று.md", "இரண்டு.md"])
        #expect(h.goBack(isAvailable: all)?.path == "குறிப்புகள்/ஒன்று.md")
    }
}
