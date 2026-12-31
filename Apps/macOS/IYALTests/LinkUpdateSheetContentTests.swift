// covers: AC-WORK-007
// LINKS-UI (UXC-FILEOPS-01 L02, L05 to L12, L20): the words and counts of the "Update links?" sheet.
import XCTest
@testable import IYAL

final class LinkUpdateSheetContentTests: XCTestCase {
    private func change(_ document: String, _ line: Int, _ old: String = "a.md", _ new: String = "b/a.md") -> LinkUpdateInput.Change {
        .init(document: document, line: line, oldLink: old, newLink: new)
    }

    func testNothingToChangeAndNothingUncheckedShowsNoSheet() {
        let content = LinkUpdateSheetContent.make(LinkUpdateInput(), itemName: "a.md")
        XCTAssertFalse(content.showsSheet)
    }

    func testTheTitleAndTheTextCountLinksAndDocuments() {
        let input = LinkUpdateInput(changes: [change("x.md", 1), change("x.md", 4), change("notes/y.md", 2)])
        let content = LinkUpdateSheetContent.make(input, itemName: "a.md")
        XCTAssertTrue(content.showsSheet)
        XCTAssertEqual(content.title, "Update links to \u{201C}a.md\u{201D}?")
        XCTAssertEqual(content.message, "3 links in 2 documents point to this. IYAL can update them now. You can undo this with one Undo.")
        let one = LinkUpdateSheetContent.make(LinkUpdateInput(changes: [change("x.md", 1)]), itemName: "a.md")
        XCTAssertEqual(one.message, "1 link in 1 document points to this. IYAL can update them now. You can undo this with one Undo.")
        XCTAssertEqual(LinkUpdateSheetContent.make(input, itemName: "", itemCount: 4).title, "Update links to 4 items?")
    }

    func testChangesAreGroupedByDocumentInOrderWithTheFolderPartSplitOff() {
        let input = LinkUpdateInput(changes: [change("z.md", 3), change("notes/deep/y.md", 1), change("z.md", 9)])
        let content = LinkUpdateSheetContent.make(input, itemName: "a.md")
        XCTAssertEqual(content.groups.map(\.document), ["z.md", "notes/deep/y.md"])
        XCTAssertEqual(content.groups[0].rows.map(\.line), [3, 9])
        XCTAssertEqual(content.groups[0].folder, "")
        XCTAssertEqual(content.groups[1].folder, "notes/deep/")
        XCTAssertEqual(content.groups[1].name, "y.md")
    }

    func testMoreThanFiveDocumentsStartCollapsed() {
        let five = LinkUpdateInput(changes: (1...5).map { change("d\($0).md", 1) })
        XCTAssertTrue(LinkUpdateSheetContent.make(five, itemName: "a").groups.allSatisfy(\.startsOpen))
        let six = LinkUpdateInput(changes: (1...6).map { change("d\($0).md", 1) })
        XCTAssertTrue(LinkUpdateSheetContent.make(six, itemName: "a").groups.allSatisfy { !$0.startsOpen })
    }

    func testAtMost200RowsShowAndTheTextKeepsTheTrueCount() {
        let input = LinkUpdateInput(changes: (1...150).map { change("a.md", $0) } + (1...100).map { change("b.md", $0) } + [change("c.md", 1)])
        let content = LinkUpdateSheetContent.make(input, itemName: "x.md")
        XCTAssertEqual(content.groups.map(\.rows.count).reduce(0, +), 200)
        XCTAssertEqual(content.moreLine, "and 51 more changes in 2 documents.")
        XCTAssertTrue(content.message.hasPrefix("251 links in 3 documents point to this."))
        XCTAssertEqual(content.changeCount, 251)
        let exact = LinkUpdateSheetContent.make(LinkUpdateInput(changes: (1...200).map { change("a.md", $0) }), itemName: "x.md")
        XCTAssertNil(exact.moreLine)
        let rowIds = content.groups.flatMap(\.rows).map(\.id)
        XCTAssertEqual(Set(rowIds).count, rowIds.count)                   // ids are unique across documents
    }

    func testLongLinksAreCutInTheMiddleAndSpeakInFull() {
        let long = "../" + String(repeating: "folder/", count: 20) + "file.md"
        let row = LinkUpdateSheetContent.make(LinkUpdateInput(changes: [change("a.md", 12, long, "x.md")]), itemName: "f").groups[0].rows[0]
        XCTAssertEqual(row.shownOld.count, LinkUpdateSheetContent.linkLimit)
        XCTAssertTrue(row.shownOld.hasPrefix("../folder/"))
        XCTAssertTrue(row.shownOld.hasSuffix("file.md"))
        XCTAssertTrue(row.shownOld.contains("\u{2026}"))
        XCTAssertEqual(row.oldLink, long)
        XCTAssertEqual(row.spoken, "Line 12. Was \(long). Now x.md.")
        XCTAssertEqual(LinkUpdateSheetContent.shortened("short.md"), "short.md")
    }

    func testCuttingCountsLettersSoATamilLetterOrEmojiIsNeverSplit() {
        let text = String(repeating: "\u{0B95}\u{0BCA}", count: 40) + "\u{1F600}" + String(repeating: "x", count: 40)
        let cut = LinkUpdateSheetContent.shortened(text, limit: 20)
        XCTAssertEqual(cut.count, 20)
        XCTAssertNotNil(cut.data(using: .utf8))
        XCTAssertTrue(cut.unicodeScalars.allSatisfy { $0.value != 0xFFFD })
    }

    func testLinksLeftAloneAreCountedAndGetAPlainReason() {
        let input = LinkUpdateInput(
            changes: [change("a.md", 1)],
            unchanged: [.init(document: "n.md", line: 5, link: "x.md", reason: .indentedLine),
                        .init(document: "n.md", line: 6, link: "y%20.md", reason: .oddEscape)],
            unchangedCount: 7)
        let content = LinkUpdateSheetContent.make(input, itemName: "x")
        XCTAssertEqual(content.leftAloneTitle, "7 links will stay as they are.")
        XCTAssertEqual(content.leftAlone.map(\.reason), ["It is in an indented block.", "It uses a special character form."])
        let one = LinkUpdateSheetContent.make(LinkUpdateInput(changes: [change("a.md", 1)], unchangedCount: 1), itemName: "x")
        XCTAssertEqual(one.leftAloneTitle, "1 link will stay as it is.")
        XCTAssertNil(LinkUpdateSheetContent.make(LinkUpdateInput(changes: [change("a.md", 1)]), itemName: "x").leftAloneTitle)
    }

    func testItemsThatWereNotCheckedShowTheWarningWithReasonsEvenWhenNothingChanges() {
        let input = LinkUpdateInput(
            notChecked: [.init(path: "big", reason: .folderUnreadable), .init(path: "deep/x", reason: .folderTooDeep),
                         .init(path: "a.md", reason: .fileUnreadable)],
            notRead: ["huge.md"])
        let content = LinkUpdateSheetContent.make(input, itemName: "x")
        XCTAssertTrue(content.showsSheet)
        XCTAssertEqual(content.message, "")
        XCTAssertEqual(content.warning, "IYAL could not check 4 items. Some links may not be updated.")
        XCTAssertEqual(content.problems.map(\.reason), ["The folder can\u{2019}t be read.", "The folder is nested too deeply.",
                                                        "The file can\u{2019}t be read.", "The file is too big to check."])
        XCTAssertEqual(content.problems.last?.path, "huge.md")
        let one = LinkUpdateSheetContent.make(LinkUpdateInput(notChecked: [.init(path: "p", reason: .fileTooBig)]), itemName: "x")
        XCTAssertEqual(one.warning, "IYAL could not check 1 item. Some links may not be updated.")
    }

    func testLinksWrittenAsHTMLGetOneGreyLine() {
        let input = LinkUpdateInput(changes: [change("a.md", 1)], unseenLinkCount: 3)
        XCTAssertEqual(LinkUpdateSheetContent.make(input, itemName: "x").unseenLine, "3 links written as HTML are not checked.")
        let one = LinkUpdateInput(changes: [change("a.md", 1)], unseenLinkCount: 1)
        XCTAssertEqual(LinkUpdateSheetContent.make(one, itemName: "x").unseenLine, "1 link written as HTML is not checked.")
        XCTAssertNil(LinkUpdateSheetContent.make(LinkUpdateInput(changes: [change("a.md", 1)]), itemName: "x").unseenLine)
    }
}
