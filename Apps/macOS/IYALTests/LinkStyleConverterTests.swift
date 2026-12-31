// covers: AC-DOC-004
import XCTest
@testable import IYAL

final class LinkStyleConverterTests: XCTestCase {
    private func toRef(_ text: String, _ sel: NSRange? = nil) -> String? {
        let ns = text as NSString
        guard let e = LinkStyleConverter.toReferenceEdit(in: ns, selection: sel ?? NSRange(location: 0, length: 0)) else { return nil }
        return ns.replacingCharacters(in: e.range, with: e.replacement)
    }
    private func toInline(_ text: String, _ sel: NSRange? = nil) -> String? {
        let ns = text as NSString
        guard let e = LinkStyleConverter.toInlineEdit(in: ns, selection: sel ?? NSRange(location: 0, length: 0)) else { return nil }
        return ns.replacingCharacters(in: e.range, with: e.replacement)
    }

    func testInlineBecomesReferenceWithDefinitionsAtTheEnd() {
        XCTAssertEqual(toRef("See [a](https://x.org) and [b](https://y.org \"Why\").\n"),
                       "See [a][1] and [b][2].\n\n[1]: https://x.org\n[2]: https://y.org \"Why\"\n")
    }

    func testTheSameAddressSharesOneNumberAndNumbersContinue() {
        XCTAssertEqual(toRef("[a](https://x.org) [b](https://x.org)\n\n[3]: https://old.org\n"),
                       "[a][4] [b][4]\n\n[3]: https://old.org\n[4]: https://x.org\n")
        XCTAssertEqual(toRef("[a](https://x.org)\n\n[k]: https://x.org\n"), "[a][k]\n\n[k]: https://x.org\n")
    }

    func testImagesCodeFencesAndEscapesStay() {
        let text = "![i](a.png) `[c](u)` \\[e](u)\n```\n[f](u)\n```\n[bad](a b)\n"
        XCTAssertNil(toRef(text))
    }

    func testSelectionOnlyChangesItsLines() {
        let text = "[a](u1)\n[b](u2)\n"
        XCTAssertEqual(toRef(text, NSRange(location: 8, length: 7)), "[a](u1)\n[b][1]\n\n[1]: u2\n")
    }

    func testReferenceBecomesInlineWithTitleAndDropsUnusedDefinitions() {
        XCTAssertEqual(toInline("See [a][1] and [b][].\n\n[1]: https://x.org \"T\"\n[b]: https://y.org\n"),
                       "See [a](https://x.org \"T\") and [b](https://y.org).\n")
        XCTAssertNil(toInline("[a][nope]\n"))
        XCTAssertNil(toInline("![img][1]\n\n[1]: a.png\n"))
    }

    func testDefinitionStaysWhenAnotherLineStillUsesIt() {
        let text = "[a][1]\n[b][1]\n\n[1]: u\n"
        XCTAssertEqual(toInline(text, NSRange(location: 0, length: 6)), "[a](u)\n[b][1]\n\n[1]: u\n")
    }

    func testCRLFAndTamilAndRoundTrip() {
        let text = "[தமிழ்](https://x.org)\r\n"
        let ref = toRef(text)
        XCTAssertEqual(ref, "[தமிழ்][1]\r\n\r\n[1]: https://x.org\r\n")
        XCTAssertEqual(toInline(ref!), "[தமிழ்](https://x.org)\r\n")
    }

    func testAShortcutReferenceKeepsItsDefinition() {
        let text = "See [a][1] and [docs].\n\n[1]: https://x.org\n[docs]: https://d.org\n"
        XCTAssertEqual(toInline(text), "See [a](https://x.org) and [docs].\n\n[docs]: https://d.org\n")
        XCTAssertEqual(toInline("[docs][] and [docs]\n\n[docs]: https://d.org\n"), "[docs](https://d.org) and [docs]\n\n[docs]: https://d.org\n")
    }

    func testAnAddressWithBlanksIsWrittenInAngleBrackets() {
        XCTAssertEqual(toInline("[f][1]\n\n[1]: <my file.md>\n"), "[f](<my file.md>)\n")
    }

    func testNewNumbersNeverClashWithDefinitionsWithOtherTitleStyles() {
        let text = "[a](https://new.org)\n\n[1]: https://old.org 'single'\n[2]: https://two.org (paren)\n"
        XCTAssertEqual(toRef(text), "[a][3]\n\n[1]: https://old.org 'single'\n[2]: https://two.org (paren)\n[3]: https://new.org\n")
        XCTAssertEqual(toInline("[a][1]\n\n[1]: https://old.org 'it said \"hi\"'\n"), "[a](https://old.org 'it said \"hi\"')\n")
        XCTAssertEqual(toInline("[a][1]\n\n[1]: u 'single'\n"), "[a](u \"single\")\n")
    }
}
