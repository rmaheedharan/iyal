// covers: AC-WORK-002
// The notes that no other note links to (R4-WS-1). Pure: documents are given as text.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct UnlinkedDocumentsTests {
    func doc(_ path: String, _ text: String = "") -> DocumentLinks { DocumentLinks(path: path, bytes: Array(text.utf8)) }

    @Test func aNoteThatAnotherNoteLinksToIsNotListed() {
        let result = UnlinkedDocuments.find(summaries: [doc("a.md", "[b](b.md)"), doc("b.md"), doc("c.md")])
        #expect(result.unlinked == ["a.md", "c.md"])
        #expect(!result.incomplete)
    }

    @Test func aNoteLinkedFromASubFolderIsNotListed() {
        let result = UnlinkedDocuments.find(summaries: [doc("notes/deep/n.md", "[x](../../top.md#intro)"), doc("top.md")])
        #expect(result.unlinked == ["notes/deep/n.md"])
    }

    @Test func aLinkToItselfDoesNotCount() {
        let result = UnlinkedDocuments.find(summaries: [doc("a.md", "[me](a.md) [top](#x) [again](./a.md#y)")])
        #expect(result.unlinked == ["a.md"])
    }

    @Test func spacesDotsAndARootSlashResolve() {
        let text = "[a](./my%20note.md) [b](/docs/guide.md) [c](<other note.md>)\n[ref]: ../up.md\n"
        let result = UnlinkedDocuments.find(summaries: [
            doc("x/n.md", text), doc("x/my note.md"), doc("docs/guide.md"), doc("x/other note.md"), doc("up.md"), doc("lonely.md"),
        ])
        #expect(result.unlinked == ["lonely.md", "x/n.md"])
    }

    @Test func nameCaseAndUnicodeFormAreIgnoredLikeOnApfs() {
        let result = UnlinkedDocuments.find(summaries: [doc("a.md", "[x](NOTES/caf\u{65}\u{301}.MD)"), doc("notes/caf\u{E9}.md")])
        #expect(result.unlinked == ["a.md"])
    }

    @Test func excludedNotesAreNotListedButTheirLinksStillCount() {
        let result = UnlinkedDocuments.find(summaries: [doc("README.md", "[n](notes.md)"), doc("notes.md"), doc("other.md")], excluding: ["readme.md"])
        #expect(result.unlinked == ["other.md"])
    }

    @Test func linksToFilesFoldersWebAddressesAndMissingNotesDoNotMakeAnythingLinked() {
        let result = UnlinkedDocuments.find(summaries: [
            doc("a.md", "[f](folder/) [w](https://example.com/b.md) [m](missing.md) ![i](b.png) [o](../../b.md)"), doc("b.md"),
        ])
        #expect(result.unlinked == ["a.md", "b.md"])
    }

    @Test func hiddenNotesAreNotListed() {
        let result = UnlinkedDocuments.find(summaries: [doc(".hidden.md"), doc("a/.git/x.md"), doc("ok.md")])
        #expect(result.unlinked == ["ok.md"])
    }

    @Test func aNoteTooBigToScanMakesTheAnswerIncomplete() {
        let big = DocumentLinks(path: "big.md", bytes: [UInt8](repeating: 0x61, count: LinkScanner.maxBytes + 1))
        let result = UnlinkedDocuments.find(summaries: [big, doc("a.md", "[b](b.md)"), doc("b.md")])
        #expect(big.skipped)
        #expect(result.incomplete)
        #expect(result.unlinked == ["a.md", "big.md"])
    }

    @Test func theResultIsSortedAndTheSameForAnyOrder() {
        let docs = [doc("z.md"), doc("a.md"), doc("m/b.md")]
        #expect(UnlinkedDocuments.find(summaries: docs) == UnlinkedDocuments.find(summaries: docs.reversed()))
        #expect(UnlinkedDocuments.find(summaries: docs).unlinked == ["a.md", "m/b.md", "z.md"])
    }

    // Known limit, pinned so that a later wiki-link reader changes this test on purpose.
    @Test func aNoteLinkedOnlyByAWikiStyleLinkIsStillListed() {
        let result = UnlinkedDocuments.find(summaries: [doc("a.md", "See [[b]] and [[b.md|the note]]."), doc("b.md")])
        #expect(result.unlinked == ["a.md", "b.md"])
    }
}
