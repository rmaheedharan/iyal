// covers: AC-WORK-002
// The order of the sidebar rows (R5-12, FR-WS-002). Pure.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct SidebarSortTests {
    private struct Row: Equatable {
        let name: String
        var folder = false
        var modified: Date?
    }

    private func sorted(_ rows: [Row], _ key: SidebarSortKey) -> [String] {
        SidebarSort.ordered(rows, by: key) { SidebarSortInfo(name: $0.name, isFolder: $0.folder, modified: $0.modified) }.map(\.name)
    }

    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: Double(n) * 86_400) }

    @Test func nameOrderUsesNumbersTheWayPeopleRead() {
        let rows = [Row(name: "note 10.md"), Row(name: "note 2.md"), Row(name: "Alpha.md")]
        #expect(sorted(rows, .name) == ["Alpha.md", "note 2.md", "note 10.md"])
    }

    @Test func foldersAlwaysComeFirst() {
        let rows = [Row(name: "a.md", modified: day(9)), Row(name: "z", folder: true, modified: day(1)), Row(name: "b", folder: true, modified: day(2))]
        for key in SidebarSortKey.allCases {
            #expect(sorted(rows, key).prefix(2).allSatisfy { $0 == "z" || $0 == "b" })
            #expect(sorted(rows, key).last == "a.md")
        }
    }

    @Test func dateOrderIsNewestFirstAndUnknownDatesGoLast() {
        let rows = [Row(name: "old.md", modified: day(1)), Row(name: "none.md"), Row(name: "new.md", modified: day(5))]
        #expect(sorted(rows, .dateModified) == ["new.md", "old.md", "none.md"])
    }

    @Test func equalDatesFallBackToTheName() {
        let rows = [Row(name: "b.md", modified: day(3)), Row(name: "a.md", modified: day(3))]
        #expect(sorted(rows, .dateModified) == ["a.md", "b.md"])
    }

    @Test func foldersFollowTheDateToo() {
        let rows = [Row(name: "old", folder: true, modified: day(1)), Row(name: "new", folder: true, modified: day(7))]
        #expect(sorted(rows, .dateModified) == ["new", "old"])
        #expect(sorted(rows, .name) == ["new", "old"])
    }

    @Test func kindOrderPutsMarkdownFirstThenOtherKinds() {
        let rows = [Row(name: "b.png"), Row(name: "a.pdf"), Row(name: "README"), Row(name: "z.md"), Row(name: "c.MARKDOWN"), Row(name: "a.md")]
        #expect(sorted(rows, .kind) == ["a.md", "c.MARKDOWN", "z.md", "README", "a.pdf", "b.png"])
    }

    @Test func theAnswerDoesNotDependOnTheInputOrder() {
        let rows = [Row(name: "b.md", modified: day(2)), Row(name: "a.md", modified: day(2)), Row(name: "c", folder: true), Row(name: "d.txt")]
        for key in SidebarSortKey.allCases {
            #expect(sorted(rows, key) == sorted(rows.reversed(), key))
        }
    }

    @Test func theStoredSettingFallsBackToName() {
        #expect(SidebarSortKey(stored: nil) == .name)
        #expect(SidebarSortKey(stored: "nonsense") == .name)
        #expect(SidebarSortKey(stored: "dateModified") == .dateModified)
        #expect(SidebarSortKey(stored: "kind") == .kind)
    }

    @Test func tamilNamesAreOrderedWithoutAFailure() {
        let rows = [Row(name: "இரண்டு.md"), Row(name: "அ.md")]
        #expect(sorted(rows, .name).count == 2)
    }
}
