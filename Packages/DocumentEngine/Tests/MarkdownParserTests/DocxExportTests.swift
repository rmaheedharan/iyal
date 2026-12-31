// covers: AC-IO-005
// DOCX export at the structure level (TD018-DOCX-001): the structure reader, the inline reader, and the file that
// is written. Only bytes in, bytes out: nothing here touches the workspace.
import Foundation
import Testing
#if canImport(FoundationXML)
import FoundationXML
#endif
@testable import MarkdownParser

@Suite struct DocxExportTests {
    private func blocks(_ md: String) -> [Block] {
        var r = ExportReport()
        return MarkdownStructure.read(Array(md.utf8), report: &r)
    }

    private func report(_ md: String) -> ExportReport {
        var r = ExportReport()
        _ = MarkdownStructure.read(Array(md.utf8), report: &r)
        return r
    }

    private func inlines(_ s: String) -> [Inline] {
        var r = ExportReport()
        return MarkdownInlines.parse(s, report: &r)
    }

    // MARK: blocks

    @Test func headingsAtxAndSetextAndFrontMatterIsSkipped() {
        let b = blocks("---\ntitle: x\n---\n# One\n\n## Two ##\n\nThree\n=====\n\nFour\n----\n\n####### seven\n")
        #expect(b == [.heading(level: 1, [.text("One")]), .heading(level: 2, [.text("Two")]),
                      .heading(level: 1, [.text("Three")]), .heading(level: 2, [.text("Four")]),
                      .paragraph([.text("####### seven")])])
    }

    @Test func fencesKeepTheirTextAndALongerFenceIsNotClosedByAShorterOne() {
        let b = blocks("```swift\nlet a = 1\n```\n\n````\n```\ninside\n```\n````\n\n~~~mermaid\ngraph TD\n~~~\n")
        #expect(b == [.code(language: "swift", text: "let a = 1"), .code(language: nil, text: "```\ninside\n```"),
                      .code(language: "mermaid", text: "graph TD")])
        #expect(report("~~~mermaid\ngraph TD\n~~~\n").diagrams == 1)
    }

    @Test func anUnclosedFenceRunsToTheEnd() {
        #expect(blocks("```\nabc\ndef") == [.code(language: nil, text: "abc\ndef")])
    }

    @Test func nestedAndMixedLists() {
        let b = blocks("- a\n  - b\n    - c\n- d\n\n1. one\n2. two\n   - x\n\n3) three\n")
        guard case .list(let o1, _, let items) = b[0] else { Issue.record("no list"); return }
        #expect(!o1)
        #expect(items.count == 2)
        guard case .list(_, _, let l2) = items[0].blocks[1], case .list(_, _, let l3) = l2[0].blocks[1] else { Issue.record("not nested"); return }
        #expect(l3.count == 1)
        guard case .list(let ordered, let start, let nums) = b[1] else { Issue.record("no ordered list"); return }
        #expect(ordered && start == 1 && nums.count == 2)
        guard case .list(let o3, let s3, _) = b[2] else { Issue.record("no third list"); return }
        #expect(o3 && s3 == 3)
    }

    @Test func orderedListKeepsItsStartNumber() {
        guard case .list(_, let start, _) = blocks("7. a\n8. b\n")[0] else { Issue.record("no list"); return }
        #expect(start == 7)
    }

    @Test func taskItemsAndRulesAreNotMixedUp() {
        let b = blocks("- [ ] open\n- [x] done\n\n---\n\n* * *\n")
        guard case .list(_, _, let items) = b[0] else { Issue.record("no list"); return }
        #expect(items.map(\.checked) == [false, true])
        #expect(b[1] == .rule && b[2] == .rule)
    }

    @Test func quotesNestAndContinueLazily() {
        let b = blocks("> one\ntwo\n> > deep\n\nafter\n")
        guard case .quote(let inner) = b[0] else { Issue.record("no quote"); return }
        #expect(inner.count == 2)
        guard case .quote = inner[1] else { Issue.record("no nested quote"); return }
        #expect(b[1] == .paragraph([.text("after")]))
    }

    @Test func tablesHaveAlignmentRaggedRowsAndEscapedPipes() {
        let b = blocks("| a | b | c |\n|:--|:-:|--:|\n| 1 | 2 |\n| x \\| y | `p|q` | 3 | extra |\n\nnext\n")
        guard case .table(let aligns, let head, let rows) = b[0] else { Issue.record("no table"); return }
        #expect(aligns == [.left, .center, .right])
        #expect(head.count == 3 && rows.count == 2)
        #expect(rows[0].count == 3 && rows[0][2].isEmpty)
        #expect(rows[1][0] == [.text("x | y")])
        #expect(rows[1].count == 3)
        #expect(b[1] == .paragraph([.text("next")]))
    }

    @Test func aPipeLineWithoutADelimiterRowIsAParagraph() {
        #expect(blocks("a | b\nc | d\n") == [.paragraph([.text("a | b c | d")])])
    }

    @Test func htmlMathAndFootnotesStayTextAndAreCounted() {
        let r = report("<div>\nhello\n</div>\n\n$$\nx^2\n$$\n\nText[^1]\n\n[^1]: the note\n\n<!-- c -->\n")
        #expect(r.html == 2 && r.math == 1 && r.footnotes == 1)
        #expect(r.lines.count == 3)
    }

    @Test func indentedCodeAndCrlfAndBom() {
        let md = "\u{FEFF}para\r\n\r\n    code line\r\n    more\r\n"
        #expect(blocks(md) == [.paragraph([.text("para")]), .code(language: nil, text: "code line\nmore")])
    }

    // MARK: inlines

    @Test func emphasisStrongStrikeAndCode() {
        #expect(inlines("a *b* **c** ~~d~~ `e`") == [.text("a "), .emphasis([.text("b")]), .text(" "), .strong([.text("c")]),
                                                    .text(" "), .strike([.text("d")]), .text(" "), .code("e")])
        #expect(inlines("***x***") == [.emphasis([.strong([.text("x")])])])
        #expect(inlines("``a ` b``") == [.code("a ` b")])
    }

    @Test func unclosedMarksAndIntrawordUnderscoresStayText() {
        #expect(inlines("2 * 3 and snake_case_name and **open") == [.text("2 * 3 and snake_case_name and **open")])
        #expect(inlines("a_b_c") == [.text("a_b_c")])
        #expect(inlines("_x_") == [.emphasis([.text("x")])])
    }

    // MARK: reference links and images (definitions)

    private func paragraph(_ md: String) -> [Inline]? {
        if case .paragraph(let p)? = blocks(md).first { return p }
        return nil
    }

    @Test func referenceLinksAndImagesUseTheirDefinitionsAndTheDefinitionLinesLeaveTheText() {
        let md = "See [the site][Home], [home] and [text][] and ![pic][img].\n\n[home]: https://example.com/h \"Title\"\n[img]: <pics/a b.png>\n[text]: other.md\n"
        let b = blocks(md)
        #expect(b.count == 1, "the definition lines are not shown")
        let p = paragraph(md) ?? []
        #expect(p.contains(.link([.text("the site")], destination: "https://example.com/h")))
        #expect(p.contains(.link([.text("home")], destination: "https://example.com/h")))
        #expect(p.contains(.link([.text("text")], destination: "other.md")))
        #expect(p.contains(.image(alt: "pic", destination: "pics/a b.png")))
    }

    @Test func aReferenceWithoutADefinitionStaysText() {
        let p = paragraph("[a][nope] and [b]\n\n[c]: x.md") ?? []
        #expect(p == [.text("[a][nope] and [b]")])
    }

    @Test func theFirstDefinitionWinsAndLabelsIgnoreCaseAndSpacing() {
        let md = "[Two  Words]\n\n[two words]: first.md\n[TWO WORDS]: second.md"
        #expect(paragraph(md) == [.link([.text("Two  Words")], destination: "first.md")])
    }

    @Test func aDefinitionInsideACodeFenceOrAfterAParagraphLineIsNotADefinition() {
        let fenced = blocks("```\n[a]: x.md\n```\n\n[a]")
        #expect(fenced.count == 2)
        let runOn = blocks("text\n[a]: x.md\n\n[a]")
        #expect(runOn.count == 2)
        if case .paragraph(let p) = runOn[1] { #expect(p == [.text("[a]")]) }
    }

    @Test func aDefinitionLookingLineInAMathBlockOrIndentedCodeStaysWhereItIs() {
        let math = blocks("$$\n[a]: x.md\n$$\n\n[a]")
        #expect(math.count == 2)
        if case .code(_, let text) = math[0] { #expect(text.contains("[a]: x.md")) } else { Issue.record("expected the math block as code") }
        if case .paragraph(let p) = math[1] { #expect(p == [.text("[a]")]) } else { Issue.record("expected a paragraph") }

        let indented = blocks("    [a]: x.md\n\n[a]")
        #expect(indented.count == 2)
        if case .code(_, let text) = indented[0] { #expect(text.contains("[a]: x.md")) } else { Issue.record("expected indented code") }
        if case .paragraph(let p) = indented[1] { #expect(p == [.text("[a]")]) } else { Issue.record("expected a paragraph") }
    }

    @Test func footnoteDefinitionsAndBadTitlesAreNotLinkDefinitions() {
        #expect(blocks("[^1]: note\n").count == 1)
        #expect(blocks("[a]: x.md extra words\n").count == 1)
        #expect(paragraph("[a]\n\n[a]: x.md \"unclosed") == [.text("[a]")])
    }

    @Test func manyDefinitionsAndLongLabelsStayFast() {
        var md = ""
        for i in 0..<20_000 { md += "[l\(i)]: u\(i).md\n" }
        md += "\n" + String(repeating: "[a][", count: 20_000)
        let start = threadCPUTime()
        _ = blocks(md)
        #expect(threadCPUTime() - start < .seconds(5))
    }

    @Test func linksImagesAutolinksAndBareUrls() {
        #expect(inlines("[t](https://a.b/c \"title\")") == [.link([.text("t")], destination: "https://a.b/c")])
        #expect(inlines("[t](<a b.md>)") == [.link([.text("t")], destination: "a b.md")])
        #expect(inlines("![alt *x*](img/p.png)") == [.image(alt: "alt x", destination: "img/p.png")])
        #expect(inlines("<https://x.y>") == [.link([.text("https://x.y")], destination: "https://x.y")])
        #expect(inlines("see https://x.y/z, ok") == [.text("see "), .link([.text("https://x.y/z")], destination: "https://x.y/z"), .text(", ok")])
        #expect(inlines("[a [b] c](d(e).md)") == [.link([.text("a [b] c")], destination: "d(e).md")])
        #expect(inlines("[no](") == [.text("[no](")])
    }

    @Test func escapesAndLineBreaks() {
        #expect(inlines("\\*not\\* \\# x") == [.text("*not* # x")])
        #expect(inlines("a  \nb") == [.text("a"), .lineBreak, .text("b")])
        #expect(inlines("a\nb") == [.text("a b")])
        #expect(inlines("a\\\nb") == [.text("a"), .lineBreak, .text("b")])
    }

    @Test func tamilTextAndEmphasisAroundIt() {
        let t = "\u{0B95}\u{0BCA}\u{0BB2}\u{0BCD}"
        #expect(inlines("**\(t)** \(t)") == [.strong([.text(t)]), .text(" \(t)")])
    }

    // MARK: hostile input

    @Test func hostileInputStaysFast() {
        let start = threadCPUTime()
        let cases: [String] = [
            String(repeating: "[", count: 200_000), String(repeating: "*a", count: 100_000), String(repeating: "> ", count: 5000) + "x",
            String(repeating: "- ", count: 5000) + "x", String(repeating: "`", count: 200_001), String(repeating: "![a](", count: 40_000),
            (0..<3000).map { String(repeating: "  ", count: $0 % 20) + "- item\n" }.joined(), String(repeating: "|a", count: 50_000) + "\n" + String(repeating: "|-", count: 50_000) + "\n",
        ]
        for c in cases { _ = try? DocxExport.export(markdown: Array(c.utf8)) }
        #expect(threadCPUTime() - start < .seconds(60))
    }

    // MARK: the file

    private func unzip(_ zip: [UInt8]) -> [String: [UInt8]]? {
        func u16(_ i: Int) -> Int { Int(zip[i]) | Int(zip[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard zip.count >= 22, u32(zip.count - 22) == 0x0605_4B50 else { return nil }
        var at = u32(zip.count - 22 + 16)
        var out: [String: [UInt8]] = [:]
        for _ in 0..<u16(zip.count - 22 + 10) {
            let size = u32(at + 24), nameLen = u16(at + 28), local = u32(at + 42)
            let name = String(decoding: zip[(at + 46)..<(at + 46 + nameLen)], as: UTF8.self)
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            out[name] = Array(zip[start..<(start + size)])
            at += 46 + nameLen + u16(at + 30) + u16(at + 32)
        }
        return out
    }

    private final class Checker: NSObject, XMLParserDelegate {
        var ok = true
        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { ok = false }
    }

    private func wellFormed(_ bytes: [UInt8]) -> Bool {
        let p = XMLParser(data: Data(bytes))
        let c = Checker()
        p.delegate = c
        return p.parse() && c.ok
    }

    private let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0, 40, 0, 0, 0, 20, 8, 6, 0, 0, 0]

    private let sample = """
    ---
    title: hidden
    ---
    # Title \u{0B95}\u{0BCA}

    Para with **bold**, *italic*, ~~gone~~, `code` & <tags> and [site](https://example.com/a?x=1&y=2).
    A [local](notes/other.md) link and a [bad](javascript:alert(1)) one.

    - one
      1. nested one
      2. nested two
    - [x] done

    > quoted *text*

    ```swift
    let a = "x" < 1 && true
    ```

    | A | B |
    |---|--:|
    | 1 | 2 |

    ![pic](img/p.png) ![remote](https://example.com/i.png) ![gone](img/none.png)

    ---

    $$
    x
    $$
    """

    @Test func theFileHasAllPartsAndEveryPartIsWellFormedXML() throws {
        let r = try DocxExport.export(markdown: Array(sample.utf8), imageLoader: { $0 == "img/p.png" ? self.png : nil })
        let parts = try #require(unzip(r.bytes))
        for name in ["[Content_Types].xml", "_rels/.rels", "word/document.xml", "word/styles.xml", "word/numbering.xml",
                     "word/_rels/document.xml.rels", "word/media/image1.png"] { #expect(parts[name] != nil, "\(name)") }
        for (name, data) in parts where name.hasSuffix(".xml") || name.hasSuffix(".rels") { #expect(wellFormed(data), "\(name) is not well formed") }
        let doc = String(decoding: parts["word/document.xml"] ?? [], as: UTF8.self)
        #expect(doc.contains("w:val=\"Heading1\""))
        #expect(doc.contains("\u{0B95}\u{0BCA}"))
        #expect(!doc.contains("hidden"))
        #expect(doc.contains("<w:tbl>") && doc.contains("w:tblHeader"))
        #expect(doc.contains("<w:strike/>") && doc.contains("<w:b/>") && doc.contains("<w:i/>"))
        #expect(doc.contains("a &lt; 1 &amp;&amp; true") || doc.contains("&lt; 1 &amp;&amp; true"))
        #expect(doc.contains("<w:drawing>"))
        #expect(doc.contains("cx=\"381000\" cy=\"190500\""))      // 40 x 20 pixels at 96 per inch
    }

    @Test func onlyWebLinksBecomeHyperlinksAndTheReportSaysWhatWasLost() throws {
        let r = try DocxExport.export(markdown: Array(sample.utf8), imageLoader: { $0 == "img/p.png" ? self.png : nil })
        let parts = try #require(unzip(r.bytes))
        let rels = String(decoding: parts["word/_rels/document.xml.rels"] ?? [], as: UTF8.self)
        #expect(rels.contains("https://example.com/a?x=1&amp;y=2"))
        #expect(!rels.contains("javascript"))
        #expect(!rels.contains("other.md"))
        let doc = String(decoding: parts["word/document.xml"] ?? [], as: UTF8.self)
        #expect(doc.contains("(notes/other.md)"))
        #expect(r.report.relativeLinks == 2)
        #expect(r.report.remoteImages == 1 && r.report.missingImages == 1 && r.report.math == 1)
    }

    @Test func orderedListsRestartAtTheirOwnNumbers() throws {
        let r = try DocxExport.export(markdown: Array("5. a\n6. b\n\ntext\n\n1. c\n".utf8))
        let parts = try #require(unzip(r.bytes))
        let num = String(decoding: parts["word/numbering.xml"] ?? [], as: UTF8.self)
        #expect(num.contains("w:startOverride w:val=\"5\"") && num.contains("w:startOverride w:val=\"1\""))
        #expect(wellFormed(parts["word/numbering.xml"] ?? []))
    }

    @Test func theSameInputGivesTheSameBytes() throws {
        let a = try DocxExport.export(markdown: Array(sample.utf8)).bytes
        let b = try DocxExport.export(markdown: Array(sample.utf8)).bytes
        #expect(a == b)
    }

    @Test func controlCharactersCannotBreakTheXML() throws {
        let r = try DocxExport.export(markdown: Array("a\u{1}b\u{0}c \u{FFFE} <&> \"q\"\n".utf8))
        let parts = try #require(unzip(r.bytes))
        #expect(wellFormed(parts["word/document.xml"] ?? []))
    }

    @Test func imagesAreRecognisedByTheirBytesNotTheirNames() {
        #expect(ImageInfo.read(png) == ImageInfo(ext: "png", width: 40, height: 20))
        #expect(ImageInfo.read(Array("GIF89a".utf8) + [3, 0, 2, 0]) == ImageInfo(ext: "gif", width: 3, height: 2))
        let jpeg: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 0, 0, 0xFF, 0xC0, 0, 11, 8, 0, 7, 0, 9, 3, 1, 0x22, 0]
        #expect(ImageInfo.read(jpeg) == ImageInfo(ext: "jpeg", width: 9, height: 7))
        #expect(ImageInfo.read(Array("<svg></svg>".utf8)) == nil)
        #expect(ImageInfo.read([]) == nil)
    }

    @Test func anImageThatIsReallyAScriptIsNotEmbedded() throws {
        let r = try DocxExport.export(markdown: Array("![x](evil.png)".utf8), imageLoader: { _ in Array("<script>".utf8) })
        #expect(r.report.missingImages == 1)
        let parts = try #require(unzip(r.bytes))
        #expect(parts.keys.filter { $0.hasPrefix("word/media/") }.isEmpty)
    }

    @Test func anEmptyDocumentIsAValidFile() throws {
        let r = try DocxExport.export(markdown: [])
        let parts = try #require(unzip(r.bytes))
        #expect(wellFormed(parts["word/document.xml"] ?? []))
        #expect(r.report.lines.isEmpty)
    }

    @Test func aLongRunOfAnglesDoesNotHang() {
        let start = threadCPUTime()
        for c in [String(repeating: "<a ", count: 200_000), String(repeating: "<", count: 200_000), "<" + String(repeating: "x", count: 190_000)] {
            _ = try? DocxExport.export(markdown: Array(c.utf8))
        }
        #expect(threadCPUTime() - start < .seconds(20))
    }

    @Test func anAutolinkAtTheStartOfALineIsALinkNotHtml() {
        #expect(report("<https://x.y> is here\n").html == 0)
        #expect(blocks("<https://x.y> is here") == [.paragraph([.link([.text("https://x.y")], destination: "https://x.y"), .text(" is here")])])
        #expect(report("<div>x</div>\n").html == 1)
    }

    @Test func marksAreWrittenInSchemaOrder() throws {
        let r = try DocxExport.export(markdown: Array("*a **b** c* [**x** `y`](https://e.com)\n\n| h |\n|:-:|\n| c |\n".utf8))
        let doc = String(decoding: try #require(unzip(r.bytes))["word/document.xml"] ?? [], as: UTF8.self)
        #expect(!doc.contains("<w:i/><w:b/>"))
        #expect(!doc.contains("<w:b/><w:rStyle"))
        #expect(!doc.contains("<w:i/><w:rStyle"))
        #expect(doc.contains("<w:spacing w:after=\"0\"/><w:jc w:val=\"center\"/>"))
    }
}
