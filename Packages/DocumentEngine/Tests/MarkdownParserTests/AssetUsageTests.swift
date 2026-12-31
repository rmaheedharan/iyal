// covers: AC-WORK-005
// The list of files that no Markdown file links to (R3-WS-1). Pure: documents and file names are given as text.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct AssetUsageTests {
    func doc(_ path: String, _ text: String) -> DocumentLinks { DocumentLinks(path: path, bytes: Array(text.utf8)) }

    @Test func aLinkedImageIsNotListedAndAnUnlinkedOneIs() {
        let result = AssetUsage.unused(summaries: [doc("a.md", "![x](img/used.png)\n")], files: ["img/used.png", "img/free.png", "a.md"])
        #expect(result.unused == ["img/free.png"])
        #expect(!result.incomplete)
    }

    @Test func anImageLinkedOnlyFromASubFolderNoteIsNotListed() {
        let result = AssetUsage.unused(summaries: [doc("notes/deep/n.md", "![x](../../img/a.png)\n")], files: ["img/a.png", "img/b.png"])
        #expect(result.unused == ["img/b.png"])
    }

    @Test func spacesDotsAndARootSlashResolveLikeInTheLinkCheck() {
        let text = "![a](./pics/my%20photo.png) [b](/docs/guide.pdf) ![c](<pics/other one.png>)\n[ref]: pics/ref.png\n"
        let result = AssetUsage.unused(summaries: [doc("x/n.md", text), doc("m.md", "[b](/docs/guide.pdf)")],
                                       files: ["x/pics/my photo.png", "docs/guide.pdf", "x/pics/other one.png", "x/pics/ref.png", "x/pics/lost.png"])
        #expect(result.unused == ["x/pics/lost.png"])
    }

    @Test func aLinkToAMissingFileOrOutOfTheWorkspaceIsIgnored() {
        let result = AssetUsage.unused(summaries: [doc("a.md", "![x](gone.png) ![y](../../outside.png) [w](https://example.com/p.png)\n")], files: ["p.png", "gone2.png"])
        #expect(result.unused == ["gone2.png", "p.png"])
    }

    @Test func nameCaseAndUnicodeFormAreIgnoredLikeOnApfs() {
        let composed = "caf\u{E9}.png", decomposed = "cafe\u{301}.png"
        let result = AssetUsage.unused(summaries: [doc("a.md", "![x](IMG/\(decomposed))\n")], files: ["img/\(composed)", "img/other.png"])
        #expect(result.unused == ["img/other.png"])
    }

    @Test func aLinkToAFolderCountsEverythingInsideIt() {
        let result = AssetUsage.unused(summaries: [doc("a.md", "[all](assets/)\n")], files: ["assets/a.png", "assets/sub/b.png", "other/c.png"])
        #expect(result.unused == ["other/c.png"])
    }

    @Test func hiddenFilesMarkdownAndOtherKindsAreNotListed() {
        let result = AssetUsage.unused(summaries: [], files: [".git/x.png", "a/.hidden/y.png", ".z.png", "a.md", "code.swift", "noext", "pic.PNG", "n.markdown"])
        #expect(result.unused == ["pic.PNG"])
        let custom = AssetUsage.unused(summaries: [], files: ["code.swift", "a.png"], extensions: ["swift"])
        #expect(custom.unused == ["code.swift"])
    }

    @Test func aDocumentTooBigToScanMakesTheAnswerIncomplete() {
        let big = DocumentLinks(path: "big.md", bytes: [UInt8](repeating: 0x61, count: LinkScanner.maxBytes + 1))
        #expect(big.skipped)
        let result = AssetUsage.unused(summaries: [big, doc("a.md", "![x](a.png)")], files: ["a.png", "b.png"])
        #expect(result.incomplete)
        #expect(result.unused == ["b.png"])
    }

    @Test func theResultIsSortedAndTheSameForAnyOrderOrDuplicates() {
        let files = ["z.png", "a.png", "m/b.png", "a.png"]
        let one = AssetUsage.unused(summaries: [], files: files)
        let two = AssetUsage.unused(summaries: [], files: files.reversed())
        #expect(one == two)
        #expect(one.unused == ["a.png", "m/b.png", "z.png"])
    }
}
