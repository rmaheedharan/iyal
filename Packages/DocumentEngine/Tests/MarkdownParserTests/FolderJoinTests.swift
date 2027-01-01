// covers: AC-IO-004
// Folder as one document, the plan (R7-11, FR-EXP-002). Pure and read only.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FolderJoinTests {
    private func join(_ files: [(String, String)]) -> FolderJoin.Result {
        FolderJoin.join(files.map { FolderJoin.Input(path: $0.0, text: $0.1) })
    }

    @Test func orderIsNaturalSoTwoComesBeforeTen() {
        let r = join([("10.md", "ten\n"), ("2.md", "two\n"), ("1.md", "one\n")])
        #expect(r.files == ["1.md", "2.md", "10.md"])
        #expect(r.text == "# 1\n\none\n\n# 2\n\ntwo\n\n# 10\n\nten\n")
    }

    @Test func aFileWithItsOwnFirstHeadingKeepsIt() {
        let r = join([("a.md", "# Alpha\n\ntext\n"), ("b.md", "plain\n")])
        #expect(r.text == "# Alpha\n\ntext\n\n# b\n\nplain\n")
    }

    @Test func nonMarkdownAndHiddenFilesAreSkipped() {
        let r = join([("a.md", "x"), ("pic.png", "binary"), ("notes.txt", "t"), (".hidden/b.md", "h"), ("sub/.c.md", "c"), ("D.MD", "d")])
        #expect(r.files == ["a.md", "D.MD"])
    }

    @Test func anEmptyFolderGivesAnEmptyResult() {
        let r = join([])
        #expect(r.text.isEmpty && r.files.isEmpty)
        #expect(join([("a.png", "x")]).text.isEmpty)
    }

    @Test func frontMatterIsLeftOut() {
        let r = join([("a.md", "---\ntitle: T\n---\n\nBody\n")])
        #expect(r.text == "# a\n\nBody\n")
    }

    @Test func anEmptyFileStillGetsAHeading() {
        #expect(join([("a.md", ""), ("b.md", "\n\n")]).text == "# a\n\n# b\n")
    }

    @Test func foldersStayTogetherInNameOrder() {
        let r = join([("b/2.md", "x"), ("a.md", "y"), ("b/1.md", "z")])
        #expect(r.files == ["a.md", "b/1.md", "b/2.md"])
    }

    @Test func linksAreNotRewritten() {
        #expect(join([("a.md", "[b](b.md) and ![i](img/p.png)\n")]).text.contains("[b](b.md) and ![i](img/p.png)"))
    }

    @Test func aHashWithoutASpaceIsNotAHeading() {
        #expect(join([("a.md", "#tag line\n")]).text == "# a\n\n#tag line\n")
    }

    @Test func crlfAndTamilNames() {
        let r = join([("குறிப்பு.md", "உரை\r\n")])
        #expect(r.text == "# குறிப்பு\n\nஉரை\n")
    }
}
