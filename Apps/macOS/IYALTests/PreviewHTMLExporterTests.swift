// covers: AC-DOC-003
// PREVIEW-9: the HTML export escapes all text, keeps only safe links, writes no script or picture data, and keeps the
// shape of the document (headings with anchors, tables, callouts, code, footnotes).
import XCTest
@testable import IYAL

final class PreviewHTMLExporterTests: XCTestCase {
    private func page(_ markdown: String) -> String {
        PreviewHTML.page(for: MarkdownPreviewModel.document(from: markdown), title: "a.md")
    }

    func testTextIsEscapedAndNoScriptCanRun() {
        let html = page("# <script>alert(1)</script>\n\nHello <img src=x onerror=y> & \"q\"\n\n```html\n<b>x</b>\n```\n")
        XCTAssertFalse(html.contains("<script"))
        XCTAssertFalse(html.contains("<img"))
        XCTAssertTrue(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
        XCTAssertTrue(html.contains("&amp; &quot;q&quot;"))
        XCTAssertTrue(html.contains("<code class=\"language-html\">&lt;b&gt;x&lt;/b&gt;\n</code>") || html.contains("&lt;b&gt;x&lt;/b&gt;"))
        XCTAssertTrue(html.contains("default-src 'none'"))
    }

    func testOnlySafeLinksAreKept() {
        XCTAssertEqual(PreviewHTML.inline("[a](https://x.org/p?q=1&r=2)"),
                       "<a href=\"https://x.org/p?q=1&amp;r=2\" rel=\"noopener noreferrer\">a</a>")
        XCTAssertEqual(PreviewHTML.inline("[a](javascript:alert(1))"), "a")
        XCTAssertEqual(PreviewHTML.inline("[a](data:text/html;base64,AAA)"), "a")
        XCTAssertEqual(PreviewHTML.inline("[a](notes/b.md)"), "a")
        XCTAssertEqual(PreviewHTML.inline("[a](//evil.example/x)"), "a")
        XCTAssertEqual(PreviewHTML.inline("[a](#My%20Section)"), "<a href=\"#my-section\" rel=\"noopener noreferrer\">a</a>")
        XCTAssertEqual(PreviewHTML.inline("[a](#my-section)"), "<a href=\"#my-section\" rel=\"noopener noreferrer\">a</a>")
        XCTAssertEqual(PreviewHTML.inline("<mailto:me@x.org>"), "<a href=\"mailto:me@x.org\" rel=\"noopener noreferrer\">mailto:me@x.org</a>")
        XCTAssertEqual(PreviewHTML.inline("<b>"), "&lt;b&gt;")
        XCTAssertEqual(PreviewHTML.inline("[a](\"><x>)"), "a")
    }

    func testInlineMarks() {
        XCTAssertEqual(PreviewHTML.inline("**b** and *i* and ~~s~~ and `c<d`"), "<strong>b</strong> and <em>i</em> and <del>s</del> and <code>c&lt;d</code>")
        XCTAssertEqual(PreviewHTML.inline("snake_case_name and 2*3"), "snake_case_name and 2*3")
        XCTAssertEqual(PreviewHTML.inline("\\*not\\* bold"), "*not* bold")
        XCTAssertEqual(PreviewHTML.inline("**a *b* c**"), "<strong>a <em>b</em> c</strong>")
        XCTAssertEqual(PreviewHTML.inline("`` a`b ``"), "<code>a`b</code>")
        XCTAssertEqual(PreviewHTML.inline("[`x*y*`](https://e.org)"), "<a href=\"https://e.org\" rel=\"noopener noreferrer\"><code>x*y*</code></a>")
        XCTAssertEqual(PreviewHTML.inline("![a *b*](p.png)"), "<em>[Picture: a *b*]</em>")
        XCTAssertEqual(PreviewHTML.inline("open * and ** and ` and [x"), "open * and ** and ` and [x")
    }

    func testBlocksKeepTheirShape() {
        let html = page("# Title\n\n## Title\n\n> [!WARNING]\n> Careful\n\n| A | B |\n|:-:|--:|\n| 1 | 2 |\n\n- [x] done\n- [ ] todo\n\n![logo](a.png)\n\nText[^n]\n\n[^n]: The note.\n")
        XCTAssertTrue(html.contains("<h1 id=\"title\">Title<a class=\"anchor\" href=\"#title\" aria-label=\"Link to this section\">#</a></h1>"))
        XCTAssertTrue(html.contains("<h2 id=\"title-1\">Title<a class=\"anchor\" href=\"#title-1\""))
        XCTAssertTrue(html.contains("class=\"callout warning\""))
        XCTAssertTrue(html.contains("<th style=\"text-align:center\">A</th>"))
        XCTAssertTrue(html.contains("<td style=\"text-align:right\">2</td>"))
        XCTAssertTrue(html.contains("\u{2611}</span> done"))
        XCTAssertTrue(html.contains("\u{2610}</span> todo"))
        XCTAssertTrue(html.contains("[Picture: logo]"))
        XCTAssertFalse(html.contains("a.png"))
        XCTAssertTrue(html.contains("<li value=\"1\">The note.</li>"))
    }

    func testBadLanguageNamesAndLimitsAreSafe() {
        let html = page("```x\" onload=\"y\ncode\n```\n")
        XCTAssertFalse(html.contains("onload"))
        let huge = String(repeating: "a", count: MarkdownPreviewModel.maxUnits + 1)
        XCTAssertTrue(page(huge).contains("longer than the export limit"))
        // A very long run of marks is written as plain escaped text once the work budget is used up, so it stays fast.
        let long = String(repeating: "*a [", count: 50_000)
        let shown = PreviewHTML.inline(long).replacingOccurrences(of: "<em>", with: "*").replacingOccurrences(of: "</em>", with: "*")
        XCTAssertEqual(shown, long)  // nothing is dropped: every mark and letter is still there
        XCTAssertEqual(PreviewHTML.inline(String(repeating: "<", count: 40_000)), String(repeating: "&lt;", count: 40_000))
    }

    func testALongNormalParagraphKeepsItsMarks() {
        let paragraph = String(repeating: "word **bold** and [link](https://e.org) and `code`. ", count: 200)
        let html = PreviewHTML.inline(paragraph)
        XCTAssertEqual(html.components(separatedBy: "<strong>bold</strong>").count - 1, 200)
        XCTAssertEqual(html.components(separatedBy: "<a href=").count - 1, 200)
    }

    func testHeadingLinksAndPrintStylesAreSafe() {
        let html = page("# \"><b>x</b>\n\n## இயல் எழுது\n")
        XCTAssertFalse(html.contains("<b>x"))
        XCTAssertTrue(html.contains("id=\"இயல்-எழுது\""))
        XCTAssertTrue(html.contains("href=\"#இயல்-எழுது\""))
        XCTAssertTrue(html.contains("@media print"))
        // The page still loads nothing from outside and runs no script.
        XCTAssertTrue(html.contains("default-src 'none'"))
        XCTAssertFalse(html.contains("<script"))
        XCTAssertFalse(html.lowercased().contains("url("))
        XCTAssertFalse(html.contains("@import"))
    }

    func testEveryHeadingGetsItsOwnAnchor() {
        let html = page("# x\n\n# x\n\n# x-1\n\n# x\n")
        let ids = html.components(separatedBy: " id=\"").dropFirst().map { String($0.prefix { $0 != "\"" }) }
        XCTAssertEqual(ids, ["x", "x-1", "x-1-1", "x-2"])
        XCTAssertEqual(Set(ids).count, ids.count)
    }

    func testThePageLanguageFollowsTheScript() {
        XCTAssertTrue(page("# இயல்\n\nஇது ஒரு தமிழ் ஆவணம். A few English words.\n").contains("<html lang=\"ta\">"))
        XCTAssertTrue(page("# Title\n\nMostly English with one இயல் word.\n").contains("<html lang=\"en\">"))
        XCTAssertTrue(page("").contains("<html lang=\"en\">"))
    }

    func testAMermaidFenceIsKeptAsTextWithANote() {
        let html = page("```mermaid\ngraph TD; A-->B\n```\n")
        XCTAssertTrue(html.contains("<figcaption>Mermaid diagram (drawn in a later release, text kept as is)</figcaption>"))
        XCTAssertTrue(html.contains("<code class=\"language-mermaid\">graph TD; A--&gt;B</code>"))
        XCTAssertFalse(html.contains("<script"))
    }

    func testATableOfContentsBecomesANavListOfLinksToTheHeadings() {
        let html = PreviewHTML.page(for: MarkdownPreviewModel.document(from: "# Guide\n\n[TOC]\n\n## Setup\n\n### A <b> tag\n"), title: "a.md")
        XCTAssertTrue(html.contains("<nav class=\"toc\" aria-label=\"Table of contents\">"))
        XCTAssertTrue(html.contains("<li class=\"toc-0\"><a href=\"#guide\">Guide</a></li>"))
        XCTAssertTrue(html.contains("<li class=\"toc-1\"><a href=\"#setup\">Setup</a></li>"))
        XCTAssertTrue(html.contains("<li class=\"toc-2\"><a href=\"#a-b-tag\">A &lt;b&gt; tag</a></li>"))
        XCTAssertTrue(html.contains("id=\"setup\""))                 // the target exists
        XCTAssertFalse(html.contains("<b>"))
        XCTAssertFalse(html.contains("[TOC]"))
    }

    func testALongTableOfContentsEndsWithAndMore() {
        let text = "[TOC]\n\n" + (0..<303).map { "## Heading \($0)\n\n" }.joined()
        let html = PreviewHTML.page(for: MarkdownPreviewModel.document(from: text), title: "a.md")
        XCTAssertTrue(html.contains("<li class=\"toc-more\">and 3 more</li>"))
        XCTAssertEqual(html.components(separatedBy: "<li class=\"toc-0\"><a href=").count - 1, 300)
    }
}
