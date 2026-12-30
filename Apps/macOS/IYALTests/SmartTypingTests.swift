// covers: AC-DOC-009
// FR-DOC-002: typing over a selection wraps it, pasting an address over a selection makes a link, and the heading
// jump finds the next and previous heading. Pure text edits.
import XCTest
@testable import IYAL

final class SmartTypingTests: XCTestCase {
    private func parse(_ marked: String) -> (String, NSRange) {
        var text = ""
        var start = 0, end = 0
        for scalar in marked.unicodeScalars {
            switch scalar {
            case "⟦": start = text.utf16.count
            case "⟧": end = text.utf16.count
            case "‸": start = text.utf16.count; end = start
            default: text.unicodeScalars.append(scalar)
            }
        }
        return (text, NSRange(location: start, length: end - start))
    }

    private func show(_ edit: FormatEdit?, _ text: String) -> String? {
        guard let edit else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    private func type(_ key: String, _ marked: String) -> String? {
        let (text, selection) = parse(marked)
        return show(SmartTyping.surround(key, in: text as NSString, selection: selection), text)
    }

    private func paste(_ url: String, _ marked: String) -> String? {
        let (text, selection) = parse(marked)
        return show(SmartTyping.pasteLink(url, in: text as NSString, selection: selection), text)
    }

    func testTypingAMarkOverASelectionWrapsIt() {
        XCTAssertEqual(type("*", "a ⟦word⟧ b"), "a *⟦word⟧* b")
        XCTAssertEqual(type("_", "⟦word⟧"), "_⟦word⟧_")
        XCTAssertEqual(type("`", "⟦x⟧"), "`⟦x⟧`")
        XCTAssertEqual(type("~", "⟦x⟧"), "~⟦x⟧~")
        XCTAssertEqual(type("[", "⟦x⟧"), "[⟦x⟧]")
        XCTAssertEqual(type("(", "⟦தமிழ்⟧"), "(⟦தமிழ்⟧)")
    }

    func testOtherKeysAndOddSelectionsTypeAsUsual() {
        XCTAssertNil(type("a", "⟦word⟧"))
        XCTAssertNil(type("*", "a ‸ b"))             // no selection
        XCTAssertNil(type("*", "⟦one\ntwo⟧"))        // several lines
        XCTAssertNil(type("*", "⟦one\r\ntwo⟧"))
        XCTAssertNil(type("**", "⟦x⟧"))
        XCTAssertNil(SmartTyping.surround("*", in: "ab" as NSString, selection: NSRange(location: 1, length: 5)))
    }

    func testPastingAnAddressOverTextMakesALink() {
        XCTAssertEqual(paste("https://example.com/a?b=1", "see ⟦the docs⟧ now"), "see [the docs](https://example.com/a?b=1)‸ now")
        XCTAssertEqual(paste("  http://example.com\n", "⟦x⟧"), "[x](http://example.com)‸")
        XCTAssertEqual(paste("mailto:a@b.co", "⟦mail⟧"), "[mail](mailto:a@b.co)‸")
    }

    func testPasteIsNormalWhenItIsNotAnAddressOrNotOverText() {
        XCTAssertNil(paste("not an address", "⟦x⟧"))
        XCTAssertNil(paste("https://a.com and more", "⟦x⟧"))
        XCTAssertNil(paste("https://a.com", "a ‸ b"))                 // no selection
        XCTAssertNil(paste("https://a.com", "⟦https://b.com⟧"))       // the selection is already an address
        XCTAssertNil(paste("https://a.com", "⟦one\ntwo⟧"))
        XCTAssertNil(paste("https://a.com/(x)", "⟦x⟧"))
        XCTAssertNil(paste("https://a.com", "⟦ ⟧"))
        // R3-UI-2: only http, https and mailto make a link; other schemes are pasted as they are.
        XCTAssertNil(paste("javascript:alert(1)", "⟦x⟧"))
        XCTAssertNil(paste("JavaScript:alert", "⟦x⟧"))
        XCTAssertNil(paste("data:text/html,hi", "⟦x⟧"))
        XCTAssertNil(paste("file:///etc/hosts", "⟦x⟧"))
        XCTAssertNil(paste("ftp://a.com/f", "⟦x⟧"))
    }

    func testNothingWrapsInsideCodeOrFrontMatter() {
        XCTAssertNil(type("(", "```\n⟦x⟧\n```"))
        XCTAssertNil(type("`", "```mermaid\n⟦A⟧\n```"))
        XCTAssertNil(type("*", "---\ntitle: ⟦x⟧\n---"))
        XCTAssertNil(paste("https://a.com", "```\n⟦x⟧\n```"))
        XCTAssertEqual(type("*", "```\nc\n```\n⟦x⟧"), "```\nc\n```\n*⟦x⟧*")   // after the fence it wraps again
    }

    func testPasteLinkSkipsTextWithBracketsAndBareSchemes() {
        XCTAssertNil(paste("https://a.com", "⟦a]b⟧"))
        XCTAssertNil(paste("https://a.com", "⟦[a⟧"))
        XCTAssertNil(paste("https://", "⟦x⟧"))
        XCTAssertNil(paste("mailto:", "⟦x⟧"))
        XCTAssertEqual(paste("https://a.com", "⟦தமிழ்⟧"), "[தமிழ்](https://a.com)‸")
    }

    func testHeadingJumps() {
        let text = "intro\n# One\ntext\n## Two\n```\n# no\n```\n# Three"
        let one = 6, two = 17, three = (text as NSString).range(of: "# Three").location
        XCTAssertEqual(SmartTyping.heading(next: true, from: 0, in: text), one)
        XCTAssertEqual(SmartTyping.heading(next: true, from: one, in: text), two)
        XCTAssertEqual(SmartTyping.heading(next: true, from: two, in: text), three)
        XCTAssertNil(SmartTyping.heading(next: true, from: three, in: text))
        XCTAssertEqual(SmartTyping.heading(next: false, from: three, in: text), two)
        XCTAssertEqual(SmartTyping.heading(next: false, from: two + 3, in: text), two)   // from inside a heading line
        XCTAssertNil(SmartTyping.heading(next: false, from: one, in: text))
    }
}
