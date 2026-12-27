// covers: AC-DOC-003
// PREVIEW-10: `:name:` shows as an emoji in the preview and exports; code spans, unknown names, times and escaped
// colons stay as typed; the text is only read.
import XCTest
@testable import IYAL

final class EmojiShortcodesTests: XCTestCase {
    func testKnownShortcodesBecomeEmoji() {
        XCTAssertEqual(EmojiShortcodes.replacing(in: "Done :tada: and :+1: and :Rocket:"), "Done \u{1F389} and \u{1F44D} and \u{1F680}")
        XCTAssertEqual(EmojiShortcodes.replacing(in: ":fire::fire:"), "\u{1F525}\u{1F525}")
    }

    func testUnknownCodeTimesAndEscapesStayAsTyped() {
        XCTAssertEqual(EmojiShortcodes.replacing(in: ":notathing: 10:30:45 a::b"), ":notathing: 10:30:45 a::b")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "`:tada:` and ``a :tada: b`` ok"), "`:tada:` and ``a :tada: b`` ok")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "\\:tada: and :tada:"), "\\:tada: and \u{1F389}")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "open `:tada: never closed :tada:"), "open `:tada: never closed :tada:")
    }

    func testLinkAddressesAndAutolinksAreNotChanged() {
        XCTAssertEqual(EmojiShortcodes.replacing(in: "[x :tada:](https://a.com/:tada:) :tada:"), "[x \u{1F389}](https://a.com/:tada:) \u{1F389}")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "<https://a.com/:fire:> :fire:"), "<https://a.com/:fire:> \u{1F525}")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "![a](img/:star:.png \"t :star:\") :star:"), "![a](img/:star:.png \"t :star:\") \u{2B50}")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "a < b :fire: c > d"), "a < b \u{1F525} c > d")
        XCTAssertEqual(EmojiShortcodes.replacing(in: "](unclosed :fire:"), "](unclosed :fire:")
    }

    func testTamilTextAndLimits() {
        XCTAssertEqual(EmojiShortcodes.replacing(in: "இயல் :star: எழுது"), "இயல் \u{2B50} எழுது")
        let long = String(repeating: ":a", count: EmojiShortcodes.maxUnits)
        XCTAssertEqual(EmojiShortcodes.replacing(in: long), long)
        XCTAssertEqual(PreviewHTML.inline("**:warning:** <b>"), "<strong>\u{26A0}\u{FE0F}</strong> &lt;b&gt;")
    }
}
