// covers: AC-WORK-017
// Recent file menu titles that tell files apart (R7-09, FR-WS-006). Pure.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct RecentTitlesTests {
    private func titles(_ paths: [String], root: String = "Notebook") -> [String] {
        RecentTitles.titles(for: paths, rootName: root).map(\.title)
    }

    @Test func twoFilesWithOneNameGetTheirFolders() {
        #expect(titles(["Work/notes.md", "Home/notes.md"]) == ["notes.md \u{2014} Work", "notes.md \u{2014} Home"])
    }

    @Test func uniqueNamesHaveNoSuffix() {
        #expect(titles(["a/one.md", "b/two.md", "three.md"]) == ["one.md", "two.md", "three.md"])
    }

    @Test func aRootFileShowsTheRootName() {
        #expect(titles(["notes.md", "Work/notes.md"]) == ["notes.md \u{2014} Notebook", "notes.md \u{2014} Work"])
    }

    @Test func sameFolderNamesAddMoreOfThePath() {
        #expect(titles(["a/Work/notes.md", "b/Work/notes.md"]) == ["notes.md \u{2014} a/Work", "notes.md \u{2014} b/Work"])
    }

    @Test func aTamilFolderNameWorks() {
        #expect(titles(["குறிப்புகள்/day.md", "வேலை/day.md"]) == ["day.md \u{2014} குறிப்புகள்", "day.md \u{2014} வேலை"])
    }

    @Test func theTooltipIsTheFullPathAndOrderIsKept() {
        let r = RecentTitles.titles(for: ["x/b.md", "a.md"], rootName: "R")
        #expect(r.map(\.tooltip) == ["x/b.md", "a.md"])
        #expect(r.map(\.path) == ["x/b.md", "a.md"])
    }

    @Test func caseAndCompositionAreIgnoredWhenComparingNames() {
        #expect(titles(["A/Notes.md", "B/notes.md"]) == ["Notes.md \u{2014} A", "notes.md \u{2014} B"])
        #expect(titles(["A/caf\u{E9}.md", "B/cafe\u{301}.md"]).allSatisfy { $0.contains("\u{2014}") })
    }

    @Test func threeFilesWithOneNameAndEmptyList() {
        #expect(titles(["a/n.md", "b/n.md", "c/n.md"]) == ["n.md \u{2014} a", "n.md \u{2014} b", "n.md \u{2014} c"])
        #expect(titles([]).isEmpty)
    }

    @Test func onlyTheClashingNamesGetSuffixes() {
        #expect(titles(["a/n.md", "b/n.md", "c/solo.md"]) == ["n.md \u{2014} a", "n.md \u{2014} b", "solo.md"])
    }
}
