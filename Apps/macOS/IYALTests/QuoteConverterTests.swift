// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class QuoteConverterTests: XCTestCase {
    private func convert(_ text: String, _ select: NSRange? = nil) -> String {
        let ns = text as NSString
        guard let edit = QuoteConverter.edit(in: ns, selection: select ?? NSRange(location: 0, length: ns.length)) else { return text }
        return ns.replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testDoubleQuotesBecomeCurlyInPairs() {
        XCTAssertEqual(convert("\"hi\" said (\"you\")"), "\u{201C}hi\u{201D} said (\u{201C}you\u{201D})")
    }

    func testApostropheAndSingleQuotes() {
        XCTAssertEqual(convert("don't 'quote' it's"), "don\u{2019}t \u{2018}quote\u{2019} it\u{2019}s")
        XCTAssertEqual(convert("rock 'n' roll"), "rock \u{2018}n\u{2019} roll")
    }

    func testDoubleHyphenBecomesAnEnDashButRulesAndTablesStay() {
        XCTAssertEqual(convert("pages 3--5"), "pages 3\u{2013}5")
        XCTAssertEqual(convert("a --- b"), "a --- b")
        XCTAssertEqual(convert("|---|:--:|"), "|---|:--:|")
        XCTAssertEqual(convert("--"), "--", "a line of hyphens is a setext underline")
    }

    func testCodeSpansLinksAddressesAndTagsStay() {
        XCTAssertEqual(convert("`say \"x\"` and \"y\""), "`say \"x\"` and \u{201C}y\u{201D}")
        XCTAssertEqual(convert("[it's](https://a.b/\"x\"--y) 'ok'"), "[it\u{2019}s](https://a.b/\"x\"--y) \u{2018}ok\u{2019}")
        XCTAssertEqual(convert("see https://a.b/it's--x now \"ok\""), "see https://a.b/it's--x now \u{201C}ok\u{201D}")
        XCTAssertEqual(convert("<span class=\"a\">\"x\"</span>"), "<span class=\"a\">\u{201C}x\u{201D}</span>")
        XCTAssertEqual(convert("<https://a.b/\"q\">"), "<https://a.b/\"q\">")
    }

    func testEscapedQuotesStay() {
        XCTAssertEqual(convert("\\\"x\\\" \"y\""), "\\\"x\\\" \u{201C}y\u{201D}")
    }

    func testFencedCodeAndFrontMatterAreLeftAlone() {
        let text = "---\ntitle: \"x\"\n---\n```\n\"keep\"\n```\n\"go\"\n"
        XCTAssertEqual(convert(text), "---\ntitle: \"x\"\n---\n```\n\"keep\"\n```\n\u{201C}go\u{201D}\n")
    }

    func testOnlySelectedLinesChangeAndTamilStaysWhole() {
        let text = "\"a\"\n\"தமிழ்\" 'குறிப்பு'\n\"c\""
        let second = (text as NSString).range(of: "\"தமிழ்\"")
        XCTAssertEqual(convert(text, NSRange(location: second.location, length: 1)),
                       "\"a\"\n\u{201C}தமிழ்\u{201D} \u{2018}குறிப்பு\u{2019}\n\"c\"")
    }

    func testNothingToConvertGivesNoEdit() {
        XCTAssertNil(QuoteConverter.edit(in: "plain text\n" as NSString, selection: NSRange(location: 0, length: 5)))
        XCTAssertNil(QuoteConverter.edit(in: "\u{201C}done\u{201D}" as NSString, selection: NSRange(location: 0, length: 6)))
        XCTAssertNil(QuoteConverter.edit(in: "x" as NSString, selection: NSRange(location: 9, length: 0)))
    }

    func testQuotesInsideEmphasisAndHTMLCommentsAndSetextUnderline() {
        XCTAssertEqual(QuoteConverter.convert(line: "**\"Hello\"** and *'hi'*"), "**\u{201C}Hello\u{201D}** and *\u{2018}hi\u{2019}*")
        XCTAssertEqual(QuoteConverter.convert(line: "\"**Hello**\""), "\u{201C}**Hello**\u{201D}")
        XCTAssertEqual(QuoteConverter.convert(line: "<!-- note -->"), "<!-- note -->")
        XCTAssertEqual(QuoteConverter.convert(line: "<!--"), "<!--")
        XCTAssertEqual(QuoteConverter.convert(line: "-->"), "-->")
        XCTAssertEqual(QuoteConverter.convert(line: "--"), "--")
        XCTAssertEqual(QuoteConverter.convert(line: "a -- b"), "a \u{2013} b")
    }
}
