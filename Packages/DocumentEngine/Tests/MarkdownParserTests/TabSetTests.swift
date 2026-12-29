// covers: AC-WORK-016
// covers: AC-WORK-006
// The model of the open tabs (TABS-1, UXC-TABS-01): open once per file, order, selected tab, neighbour on close, restore.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct TabSetTests {
    func set(_ ids: [String], selected: String? = nil) -> TabSet {
        var t = TabSet()
        for id in ids { t.openInNewTab(id) }
        if let selected { t.select(selected) }
        return t
    }

    @Test func aClickShowsTheFileInTheCurrentTabAndAnOpenFileIsNeverOpenedTwice() {
        var t = TabSet()
        #expect(t.show("a.md") == .addedTab(index: 0))
        #expect(t.show("b.md") == .replacedCurrent(old: "a.md"))
        #expect(t.tabs == ["b.md"])
        t.openInNewTab("c.md")
        #expect(t.show("b.md") == .selectedExisting)
        #expect(t.selected == "b.md" && t.tabs == ["b.md", "c.md"])
        #expect(t.openInNewTab("c.md") == .selectedExisting)
        #expect(t.tabs == ["b.md", "c.md"] && t.selected == "c.md")
    }

    @Test func aNewTabOpensNextToTheCurrentOne() {
        var t = set(["a", "b", "c"], selected: "a")
        #expect(t.openInNewTab("d") == .addedTab(index: 1))
        #expect(t.tabs == ["a", "d", "b", "c"] && t.selected == "d")
    }

    @Test func closingSelectsTheNeighbourOnTheRightElseTheLeft() {
        var t = set(["a", "b", "c"], selected: "b")
        #expect(t.close("b") == "c")
        #expect(t.close("c") == "a")
        #expect(t.close("a") == nil && t.isEmpty && t.selected == nil)
        var u = set(["a", "b", "c"], selected: "c")
        u.close("a")
        #expect(u.selected == "c" && u.tabs == ["b", "c"])   // a tab that is not selected keeps the selection
        #expect(u.close("zzz") == "c")
    }

    @Test func renameKeepsPlaceAndSelectionAndRefusesAClash() {
        var t = set(["a", "b", "c"], selected: "b")
        #expect(t.rename("b", to: "x") == .renamed)
        #expect(t.tabs == ["a", "x", "c"] && t.selected == "x")
        #expect(t.rename("a", to: "c") == .nameInUse)
        #expect(t.rename("nope", to: "q") == .notOpen)
        #expect(t.rename("a", to: "a") == .renamed)
        #expect(t.tabs == ["a", "x", "c"])
    }

    @Test func aRenamedFolderMovesEveryOpenFileBelowIt() {
        var t = set(["docs/a.md", "docs/sub/b.md", "docsx/c.md", "top.md"], selected: "docs/sub/b.md")
        let moved = t.renameFolder("docs", to: "notes")
        #expect(moved.map(\.new).sorted() == ["notes/a.md", "notes/sub/b.md"])
        #expect(t.tabs == ["notes/a.md", "notes/sub/b.md", "docsx/c.md", "top.md"] && t.selected == "notes/sub/b.md")
        // A clash with an open tab changes nothing.
        var u = set(["a/x.md", "b/x.md"])
        #expect(u.renameFolder("a", to: "b").isEmpty)
        #expect(u.tabs == ["a/x.md", "b/x.md"])
    }

    @Test func tabKeys() {
        var t = set((1...10).map { "f\($0)" }, selected: "f10")
        #expect(t.selectNext() == "f1")
        #expect(t.selectPrevious() == "f10")
        #expect(t.selectNumber(3) == "f3")
        #expect(t.selectNumber(9) == nil && t.selectNumber(0) == nil && t.selected == "f3")
        #expect(t.selectLast() == "f10")
        var small = set(["a", "b"])
        #expect(small.selectNumber(5) == nil)
        var none = TabSet()
        #expect(none.selectNext() == nil && none.selectLast() == nil)
    }

    @Test func equalFileNamesShowTheirFolder() {
        let t = set(["a/notes.md", "b/notes.md", "top.md", "notes.md"])
        let titles = t.titles()
        #expect(titles.map(\.subtitle) == ["a", "b", nil, "Top folder"])
        #expect(titles.map(\.name) == ["notes.md", "notes.md", "top.md", "notes.md"])
        #expect(set(["x/one.md", "y/two.md"]).titles().allSatisfy { $0.subtitle == nil })
    }

    @Test func restoreKeepsOrderAndSelectionAndSkipsMissingFiles() throws {
        let t = set(["a", "gone", "b", "c", "b"], selected: "b")
        let data = try JSONEncoder().encode(t.record)
        let record = try JSONDecoder().decode(TabSet.Record.self, from: data)
        let r = TabSet(restoring: record, exists: { $0 != "gone" })
        #expect(r.tabs == ["a", "b", "c"] && r.selected == "b")
        // The selected file is gone: the one that took its place is selected.
        let s = TabSet(restoring: TabSet.Record(tabs: ["a", "sel", "c"], selected: "sel"), exists: { $0 != "sel" })
        #expect(s.tabs == ["a", "c"] && s.selected == "c")
        let last = TabSet(restoring: TabSet.Record(tabs: ["a", "sel"], selected: "sel"), exists: { $0 != "sel" })
        #expect(last.selected == "a")
        let none = TabSet(restoring: TabSet.Record(tabs: ["x"], selected: "x"), exists: { _ in false })
        #expect(none.isEmpty && none.selected == nil)
        let noSel = TabSet(restoring: TabSet.Record(tabs: ["a", "b"], selected: nil), exists: { _ in true })
        #expect(noSel.selected == "a")
    }

    @Test func restoreIsBoundedAndIgnoresEmptyNames() {
        let many = (0..<(TabSet.maxRestoredTabs + 50)).map { "f\($0)" }
        let r = TabSet(restoring: TabSet.Record(tabs: many, selected: "f5"), exists: { _ in true })
        #expect(r.tabs.count == TabSet.maxRestoredTabs && r.selected == "f5")
        let e = TabSet(restoring: TabSet.Record(tabs: ["", "a"], selected: ""), exists: { _ in true })
        #expect(e.tabs == ["a"])
    }

    @Test func aRecordWithHostileTextIsOnlyData() throws {
        let json = #"{"tabs":["../../etc/passwd","a\u0000b"],"selected":"../../etc/passwd"}"#
        let record = try JSONDecoder().decode(TabSet.Record.self, from: Data(json.utf8))
        // The model only gives names back; whether a name is a file inside the workspace is the caller's `exists` check.
        let r = TabSet(restoring: record, exists: { !$0.contains("..") && !$0.contains("\0") })
        #expect(r.isEmpty)
    }
}
