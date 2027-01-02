// covers: AC-DOC-004
// The images with no alt text (R6-08, FR-DOC-005, FR-DOC-007). Pure and read only.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct ImageAltScannerTests {
    @Test func twoEmptyAltsAreListedWithTheirLines() {
        let r = ImageAltScanner.scan("# T\n![](a.png)\ntext\n\n![ ](images/b-c.jpg)\n")
        #expect(r.map(\.line) == [2, 5])
        #expect(r.map(\.url) == ["a.png", "images/b-c.jpg"])
        #expect(r.map(\.suggestedAlt) == ["a", "b c"])
    }

    @Test func anImageWithAltAndTitleIsNotListed() {
        #expect(ImageAltScanner.scan("![x](a.png \"t\")\n![x](a.png)\n![](a.png \"only a title\")\n").map(\.line) == [3])
    }

    @Test func anImageInAFenceIsIgnored() {
        let text = "```\n![](in-fence.png)\n```\n~~~\n![](tilde.png)\n~~~\n![](real.png)\n"
        #expect(ImageAltScanner.scan(text).map(\.url) == ["real.png"])
    }

    @Test func frontMatterCodeSpansAndIndentedCodeAreIgnored() {
        let text = "---\nimage: ![](fm.png)\n---\n`![](span.png)` and ![](real.png)\n\n    ![](code.png)\n"
        #expect(ImageAltScanner.scan(text).map(\.url) == ["real.png"])
    }

    @Test func anEscapedMarkIsNotAnImage() {
        #expect(ImageAltScanner.scan("\\![](x.png)\n").isEmpty)
    }

    @Test func aNestedImageInAListIsListed() {
        #expect(ImageAltScanner.scan("- item\n    - ![](deep.png)\n").map(\.url) == ["deep.png"])
    }

    @Test func linkedImagesAndSeveralPerLineAreFound() {
        let r = ImageAltScanner.scan("[![](a.png)](http://x) and ![](b.png) and ![ok](c.png)\n")
        #expect(r.map(\.url) == ["a.png", "b.png"])
    }

    @Test func angleBracketAddressesWithSpacesWork() {
        let r = ImageAltScanner.scan("![](<my file.png>)\n")
        #expect(r.map(\.url) == ["my file.png"] && r.first?.suggestedAlt == "my file")
    }

    @Test func referenceImagesWithoutAltAreListed() {
        let r = ImageAltScanner.scan("![][logo]\n![ok][logo]\n")
        #expect(r.map(\.line) == [1] && r.first?.suggestedAlt == "logo")
    }

    @Test func suggestionsComeFromTheFileName() {
        #expect(ImageAltScanner.suggestedAlt(forURL: "images/My_Photo-1.png") == "My Photo 1")
        #expect(ImageAltScanner.suggestedAlt(forURL: "a%20b.png?raw=1#x") == "a b")
        #expect(ImageAltScanner.suggestedAlt(forURL: "https://x.org/p/pic.JPG") == "pic")
        #expect(ImageAltScanner.suggestedAlt(forURL: "archive.tar.gz") == "archive.tar")
        #expect(ImageAltScanner.suggestedAlt(forURL: ".hidden") == ".hidden")
        #expect(ImageAltScanner.suggestedAlt(forURL: "") == "image")
        #expect(ImageAltScanner.suggestedAlt(forURL: "dir/") == "dir")
        #expect(ImageAltScanner.suggestedAlt(forURL: "---.png") == "image")
    }

    @Test func applyingTheFixesPutsTheAltInAndKeepsEverythingElse() {
        let text = "![](a.png) text ![ ](b_c.png \"t\")\n```\n![](skip.png)\n```\n"
        let fixed = ImageAltScanner.applyingAll(ImageAltScanner.scan(text), to: text)
        #expect(fixed == "![a](a.png) text ![b c](b_c.png \"t\")\n```\n![](skip.png)\n```\n")
        #expect(ImageAltScanner.scan(fixed).isEmpty)
    }

    @Test func rangesAreUtf16AfterEmojiAndTamil() {
        let text = "😀 தமிழ் ![](x.png)"
        let f = ImageAltScanner.scan(text)
        #expect(f.count == 1)
        #expect(ImageAltScanner.applyingAll(f, to: text) == "😀 தமிழ் ![x](x.png)")
    }

    @Test func crlfAndEmpty() {
        #expect(ImageAltScanner.scan("a\r\n![](x.png)\r\n![](y.png)").map(\.line) == [2, 3])
        #expect(ImageAltScanner.scan("").isEmpty)
    }

    @Test func notImages() {
        #expect(ImageAltScanner.scan("![](  )\n[](a.png)\n! [](a.png)\n![unclosed(a.png)\n").isEmpty)
    }

    @Test func suggestionsAreSafeInsideTheBrackets() {
        #expect(ImageAltScanner.suggestedAlt(forURL: "a%5Db%5Bc.png") == "a b c")
        #expect(ImageAltScanner.suggestedAlt(forURL: "a%0Ab.png") == "a b")
        #expect(ImageAltScanner.suggestedAlt(forURL: "a%0D%0Ab%09c.png") == "a b c")
        #expect(ImageAltScanner.suggestedAlt(forURL: "x%5Cy%60z%3Ct%3E.png") == "x y z t")
        #expect(ImageAltScanner.suggestedAlt(forURL: "data:image/png;base64,AAAA") == "image")
        #expect(ImageAltScanner.suggestedAlt(forURL: "DATA:image/png;base64,AAAA") == "image")
        #expect(ImageAltScanner.suggestedAlt(forURL: String(repeating: "a", count: 300) + ".png").count == 80)
    }

    @Test func aFixedImageStillHasOneImage() {
        let text = "![](a%5Db%0Ac.png)\n"
        let fixed = ImageAltScanner.applyingAll(ImageAltScanner.scan(text), to: text)
        #expect(fixed == "![a b c](a%5Db%0Ac.png)\n")
        #expect(ImageAltScanner.scan(fixed).isEmpty)
    }

    @Test func aVeryLongLineIsLeftOutAndTheRestIsStillRead() {
        let long = String(repeating: "![", count: 30_000)
        let r = ImageAltScanner.scan("![](a.png)\n" + long + "\n![](b.png)\n")
        #expect(r.map(\.url) == ["a.png", "b.png"])
        let ok = String(repeating: "x", count: ImageAltScanner.maxLineLength - 12) + "![](c.png)"
        #expect(ImageAltScanner.scan(ok).map(\.url) == ["c.png"])
    }
}

