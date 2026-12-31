// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class HTMLToMarkdownTests: XCTestCase {
    private func md(_ html: String) -> String { HTMLToMarkdown.convert(html) ?? "<nil>" }

    func testHeadingsParagraphsAndInlineMarks() {
        XCTAssertEqual(md("<h1>Title</h1><p>Hello <b>bold</b> and <em>it</em> and <del>x</del> and <code>c</code>.</p>"),
                       "# Title\n\nHello **bold** and *it* and ~~x~~ and `c`.")
        XCTAssertEqual(md("<p>a<br>b</p>"), "a\\\nb")
    }

    func testScriptAndStyleAreDroppedWithTheirContent() {
        XCTAssertEqual(md("<p>Hi</p><script>alert('x')</script><style>p{color:red}</style><p>Bye</p>"), "Hi\n\nBye")
        XCTAssertEqual(md("<p>a</p><SCRIPT >evil()</SCRIPT><p>b</p>"), "a\n\nb")
        XCTAssertEqual(md("<iframe src=\"https://x\">text</iframe><p>ok</p>"), "ok")
        XCTAssertEqual(md("<!-- hidden <b>x</b> --><p>shown</p>"), "shown")
    }

    func testLinksKeepOnlySafeAddresses() {
        XCTAssertEqual(md("<a href=\"https://x.org/a b\">site</a>"), "[site](https://x.org/a%20b)")
        XCTAssertEqual(md("<a href=\"javascript:alert(1)\">bad</a>"), "bad")
        XCTAssertEqual(md("<a href=\"java\tscript:alert(1)\">bad</a>"), "bad")
        XCTAssertEqual(md("<a href=\"  JaVaScRiPt:x\">bad</a>"), "bad")
        XCTAssertEqual(md("<a href=\"data:text/html;base64,AAAA\">bad</a>"), "bad")
        XCTAssertEqual(md("<a href=\"file:///etc/passwd\">bad</a>"), "bad")
        XCTAssertEqual(md("<a>no href</a>"), "no href")
        XCTAssertEqual(md("<a href=\"mailto:a@b.org\">mail</a> <a href=\"/rel/path\">rel</a>"), "[mail](mailto:a@b.org) [rel](/rel/path)")
        XCTAssertEqual(md("<a href=\"https://x.org/a)b\">t</a>"), "[t](https://x.org/a%29b)")
    }

    func testImagesKeepOnlySafeSources() {
        XCTAssertEqual(md("<img src=\"https://x.org/a.png\" alt=\"A pic\">"), "![A pic](https://x.org/a.png)")
        XCTAssertEqual(md("<img src=\"data:image/png;base64,AAAA\" alt=\"inline\">"), "inline")
        XCTAssertEqual(md("<img src=\"javascript:x\">"), "")
    }

    func testListsNestedTwoLevelsAndNumbers() {
        XCTAssertEqual(md("<ul><li>a<ul><li>a1</li><li>a2</li></ul></li><li>b</li></ul>"), "- a\n  - a1\n  - a2\n- b")
        XCTAssertEqual(md("<ol start=\"3\"><li>x</li><li>y</li></ol>"), "3. x\n4. y")
    }

    func testCodeBlocksQuotesRulesAndTables() {
        XCTAssertEqual(md("<pre><code class=\"language-swift\">let a = 1\n</code></pre>"), "```swift\nlet a = 1\n```")
        XCTAssertEqual(md("<pre>has ``` inside</pre>"), "````\nhas ``` inside\n````")
        XCTAssertEqual(md("<blockquote><p>q1</p><p>q2</p></blockquote>"), "> q1\n>\n> q2")
        XCTAssertEqual(md("<p>a</p><hr><p>b</p>"), "a\n\n---\n\nb")
        XCTAssertEqual(md("<table><tr><th>A</th><th>B</th></tr><tr><td>1|2</td><td>x</td></tr></table>"),
                       "| A | B |\n| --- | --- |\n| 1\\|2 | x |")
    }

    func testTextCannotBecomeMarkdownStructure() {
        XCTAssertEqual(md("<p># not a heading</p>"), "\\# not a heading")
        XCTAssertEqual(md("<p>- not a list</p>"), "\\- not a list")
        XCTAssertEqual(md("<p>1. not a list</p>"), "1\\. not a list")
        XCTAssertEqual(md("<p>a*b_c [x] `y` &lt;b&gt;</p>"), "a\\*b\\_c \\[x\\] \\`y\\` \\<b\\>")
        XCTAssertEqual(md("<p>5 &gt; 3 &amp; &copy; &#955; &#x3bb; &fake; &#0;</p>"), "5 \\> 3 & © λ λ &fake; &#0;")
    }

    func testBrokenInputDoesNotHangOrCrashAndTamilSurvives() {
        XCTAssertEqual(md("<p>open <b>never closed"), "open **never closed**")
        XCTAssertEqual(md("<p>a<b>b</p>c</b>"), "a**b**\n\nc")
        XCTAssertEqual(md("<a href=\"unterminated"), "")
        XCTAssertFalse(md("<<<>>> <  / >").contains("<b"))
        XCTAssertEqual(md("<p>வணக்கம் <b>உலகம்</b></p>"), "வணக்கம் **உலகம்**")
        XCTAssertEqual(md(""), "")
        XCTAssertNil(HTMLToMarkdown.convert(String(repeating: "a", count: HTMLToMarkdown.maxUnits + 1)))
    }

    func testDeepNestingAndManyNodesAreBounded() {
        let deep = String(repeating: "<div>", count: 5_000) + "deep" + String(repeating: "</div>", count: 5_000)
        XCTAssertEqual(md(deep), "deep")
        let many = String(repeating: "<i>x</i>", count: 50_000)
        XCTAssertFalse(md(many).isEmpty)
        let lists = String(repeating: "<ul><li>", count: 200) + "x" + String(repeating: "</li></ul>", count: 200)
        XCTAssertTrue(md(lists).contains("x"))
    }
}
