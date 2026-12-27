// covers: AC-DOC-003
// PREVIEW-11: bare web addresses become links in the preview and exports; code, existing links, mid-word text and
// trailing punctuation are handled the GitHub way; the text is only read.
import XCTest
@testable import IYAL

final class AutolinkLiteralsTests: XCTestCase {
    func testBareAddressesBecomeAutolinks() {
        XCTAssertEqual(AutolinkLiterals.linking("See https://example.org/a?b=1&c=2 now"), "See <https://example.org/a?b=1&c=2> now")
        XCTAssertEqual(AutolinkLiterals.linking("go to www.example.org, ok"), "go to <https://www.example.org>, ok")
        XCTAssertEqual(AutolinkLiterals.linking("(https://example.org/x_y_z)."), "(<https://example.org/x_y_z>).")
        XCTAssertEqual(AutolinkLiterals.linking("https://en.wikipedia.org/wiki/Tamil_(language)."), "<https://en.wikipedia.org/wiki/Tamil_(language)>.")
        XCTAssertEqual(AutolinkLiterals.linking("**https://a.org**"), "**<https://a.org>**")
        XCTAssertEqual(AutolinkLiterals.linking("[see https://a.org/x]"), "[see <https://a.org/x>]")
        XCTAssertEqual(AutolinkLiterals.linking("https://a.org/p[1]"), "<https://a.org/p[1]>")
        // The address of a www form cannot open a link of its own: brackets, marks and parentheses stay inside <...>.
        XCTAssertEqual(AutolinkLiterals.linking("www.a.org/x](javascript:alert(1))"), "<https://www.a.org/x](javascript:alert(1))>")
    }

    func testCodeLinksAndWordsStayAsTyped() {
        XCTAssertEqual(AutolinkLiterals.linking("`https://a.org` and ``x https://a.org``"), "`https://a.org` and ``x https://a.org``")
        XCTAssertEqual(AutolinkLiterals.linking("[https://a.org](https://a.org) <https://b.org>"), "[https://a.org](https://a.org) <https://b.org>")
        XCTAssertEqual(AutolinkLiterals.linking("![x](https://a.org/i.png)"), "![x](https://a.org/i.png)")
        XCTAssertEqual(AutolinkLiterals.linking("xhttps://a.org and a.www.b.org and https:// and www. and \\https://a.org"),
                       "xhttps://a.org and a.www.b.org and https:// and www. and \\https://a.org")
        XCTAssertEqual(AutolinkLiterals.linking("ftp://a.org javascript:alert(1)"), "ftp://a.org javascript:alert(1)")
    }

    func testExportsKeepOnlySafeLinks() {
        XCTAssertEqual(PreviewHTML.inline("see https://a.org/x_y_z."),
                       "see <a href=\"https://a.org/x_y_z\" rel=\"noopener noreferrer\">https://a.org/x_y_z</a>.")
        XCTAssertEqual(PreviewHTML.inline("www.a.org"), "<a href=\"https://www.a.org\" rel=\"noopener noreferrer\">https://www.a.org</a>")
        // A hostile www address stays one safe link (or text), never a second link with its own target.
        XCTAssertFalse(PreviewHTML.inline("www.a.org/x](javascript:alert(1))").contains("javascript:alert(1)\""))
        XCTAssertEqual(PreviewHTML.inline("https://a.org/\"><b>"), "<a href=\"https://a.org/\" rel=\"noopener noreferrer\">https://a.org/</a>&quot;&gt;&lt;b&gt;")
    }

    func testTamilTextAndLimits() {
        XCTAssertEqual(AutolinkLiterals.linking("இயல் https://a.org/இயல் எழுது"), "இயல் <https://a.org/இயல்> எழுது")
        // Text over the limit is left unlinked.
        let long = String(repeating: "https://a.org ", count: 5000)
        XCTAssertEqual(AutolinkLiterals.linking(long), long)
        XCTAssertEqual(AutolinkLiterals.linking(String(repeating: "(", count: 10_000) + "https://a.org").hasSuffix("<https://a.org>"), true)
        let noEnd = "x " + String(repeating: "https://", count: 100_000)
        XCTAssertEqual(AutolinkLiterals.linking(noEnd).isEmpty, false)
        XCTAssertEqual(AutolinkLiterals.linking(String(repeating: "<", count: 100_000)).count, 100_000)
    }
}
