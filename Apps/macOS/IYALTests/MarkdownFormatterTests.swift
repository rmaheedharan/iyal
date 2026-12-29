// covers: AC-DOC-002
// covers: AC-DOC-009
// FR-DOC-002: the Format commands are text edits. Each is a toggle, keeps line endings and changes only what it must.
import XCTest
@testable import IYAL

final class MarkdownFormatterTests: XCTestCase {
    /// The selection is written with ⟦ and ⟧; a caret with ‸. The result is written the same way, or nil when the
    /// command does nothing. The edit is also checked: applying it by hand must give the same text.
    private func run(_ format: MarkdownFormat, _ marked: String) -> String? {
        var text = ""
        var start = -1, end = -1
        for scalar in marked.unicodeScalars {
            switch scalar {
            case "⟦": start = text.utf16.count
            case "⟧": end = text.utf16.count
            case "‸": start = text.utf16.count; end = start
            default: text.unicodeScalars.append(scalar)
            }
        }
        guard let edit = MarkdownFormatter.edit(format, in: text, selection: NSRange(location: start, length: end - start)) else {
            return nil
        }
        let ns = text as NSString
        XCTAssertLessThanOrEqual(edit.range.location + edit.range.length, ns.length)
        let result = ns.replacingCharacters(in: edit.range, with: edit.replacement)
        let out = result as NSString
        XCTAssertLessThanOrEqual(edit.selection.location + edit.selection.length, out.length)
        let before = out.substring(to: edit.selection.location)
        let inside = out.substring(with: edit.selection)
        let after = out.substring(from: edit.selection.location + edit.selection.length)
        return edit.selection.length == 0 ? before + "‸" + after : before + "⟦" + inside + "⟧" + after
    }

    // MARK: Bold, italic, strikethrough

    func testBoldWrapsTheSelectionAndKeepsItSelected() {
        XCTAssertEqual(run(.bold, "a ⟦word⟧ b"), "a **⟦word⟧** b")
    }

    func testBoldTwiceGivesTheFirstTextBack() {
        XCTAssertEqual(run(.bold, "a **⟦word⟧** b"), "a ⟦word⟧ b")
        XCTAssertEqual(run(.bold, "a ⟦**word**⟧ b"), "a ⟦word⟧ b")   // the marks are inside the selection
    }

    func testBlanksAtTheEndsOfTheSelectionStayOutside() {
        XCTAssertEqual(run(.bold, "a⟦ word ⟧b"), "a **⟦word⟧** b")
    }

    func testItalicAndBoldTellApartByTheRunOfStars() {
        XCTAssertEqual(run(.italic, "⟦x⟧"), "*⟦x⟧*")
        XCTAssertEqual(run(.italic, "**⟦x⟧**"), "***⟦x⟧***")      // bold text becomes bold and italic
        XCTAssertEqual(run(.italic, "***⟦x⟧***"), "**⟦x⟧**")      // and italic comes off again
        XCTAssertEqual(run(.bold, "***⟦x⟧***"), "*⟦x⟧*")
        XCTAssertEqual(run(.bold, "*⟦x⟧*"), "***⟦x⟧***")
    }

    func testStrikethroughUsesTwoTildes() {
        XCTAssertEqual(run(.strikethrough, "⟦gone⟧"), "~~⟦gone⟧~~")
        XCTAssertEqual(run(.strikethrough, "~~⟦gone⟧~~"), "⟦gone⟧")
    }

    func testCaretGetsAnEmptyPairAndTheSecondPressTakesItAway() {
        XCTAssertEqual(run(.bold, "a ‸ b"), "a **‸** b")
        XCTAssertEqual(run(.bold, "a **‸** b"), "a ‸ b")
        XCTAssertEqual(run(.italic, "a *‸* b"), "a ‸ b")
    }

    func testSelectedBlanksAreKeptAndGetAnEmptyPairAfterThem() {
        XCTAssertEqual(run(.bold, "a⟦ ⟧b"), "a **‸**b")
        XCTAssertEqual(run(.italic, "a⟦  ⟧b"), "a  *‸*b")
    }

    func testASelectionOverSeveralLinesIsNotWrapped() {
        XCTAssertNil(run(.bold, "⟦one\ntwo⟧"))
        XCTAssertNil(run(.italic, "⟦one\r\ntwo⟧"))
        XCTAssertNil(run(.link, "⟦one\rtwo⟧"))
    }

    func testTamilTextAndEmojiAreWrappedWithoutSplittingCharacters() {
        XCTAssertEqual(run(.bold, "⟦தமிழ்⟧ 😀"), "**⟦தமிழ்⟧** 😀")
        XCTAssertEqual(run(.italic, "😀 ⟦😀⟧"), "😀 *⟦😀⟧*")
        XCTAssertEqual(run(.bold, "**⟦😀⟧**"), "⟦😀⟧")
    }

    // MARK: Code and link

    func testCodeWrapsAndUnwraps() {
        XCTAssertEqual(run(.code, "⟦x = 1⟧"), "`⟦x = 1⟧`")
        XCTAssertEqual(run(.code, "`⟦x = 1⟧`"), "⟦x = 1⟧")
    }

    func testCodeWithBackticksInsideUsesALongerFence() {
        XCTAssertEqual(run(.code, "⟦a`b⟧"), "``⟦a`b⟧``")
        XCTAssertEqual(run(.code, "⟦`a`⟧"), "⟦a⟧")   // backticks at the ends of the selection are the span's own: they come off
        XCTAssertEqual(run(.code, "x ⟦a``b⟧"), "x ```⟦a``b⟧```")
    }

    func testLinkPutsTheCaretWhereTheAddressGoes() {
        XCTAssertEqual(run(.link, "see ⟦docs⟧ now"), "see [docs](‸) now")
        XCTAssertEqual(run(.link, "see ‸ now"), "see [‸]() now")
    }

    func testASelectedWebAddressBecomesTheLinkTarget() {
        XCTAssertEqual(run(.link, "⟦https://example.com/a⟧"), "[‸](https://example.com/a)")
        XCTAssertEqual(run(.link, "⟦http://example.com⟧"), "[‸](http://example.com)")
        // text that only starts like an address but holds a blank is link text
        XCTAssertEqual(run(.link, "⟦https://a b⟧"), "[https://a b](‸)")
    }

    // MARK: Headings

    func testHeadingAddsRemovesAndChangesTheLevel() {
        XCTAssertEqual(run(.heading(2), "Title‸"), "## Title‸")
        XCTAssertEqual(run(.heading(2), "## Title‸"), "Title‸")        // same level again: back to body text
        XCTAssertEqual(run(.heading(1), "### Title‸"), "# Title‸")
        XCTAssertEqual(run(.bodyText, "### Title‸"), "Title‸")
        XCTAssertEqual(run(.bodyText, "plain‸"), "plain‸")
    }

    func testHeadingLeavesAnIndentedCodeLineAlone() {
        XCTAssertEqual(run(.heading(2), "    code‸"), "    code‸")
        XCTAssertEqual(run(.heading(2), "\tcode‸"), "\tcode‸")
        XCTAssertEqual(run(.heading(2), "   Title‸"), "## Title‸")   // 3 spaces is still a normal line
        XCTAssertEqual(run(.heading(1), "⟦    code\nTitle⟧"), "⟦    code\n# Title⟧")
    }

    /// WRITE-F1: `2*3*4` is italic in CommonMark (a `*` may open and close inside a word), so Italic takes it off. Stars
    /// with blanks around them are plain text and the selection is wrapped.
    func testItalicAroundStarsFollowsCommonMark() {
        XCTAssertEqual(run(.italic, "2*⟦3⟧*4"), "2⟦3⟧4")
        XCTAssertEqual(run(.italic, "a * ⟦b⟧ * c"), "a * *⟦b⟧* * c")
    }

    func testHeadingKeepsTheLineEndingAndOtherLines() {
        XCTAssertEqual(run(.heading(1), "one\r\nt‸wo\r\nthree"), "one\r\n# two‸\r\nthree")
        XCTAssertEqual(run(.heading(1), "one\ntw‸o\nthree"), "one\n# two‸\nthree")
        XCTAssertEqual(run(.heading(1), "one\rtw‸o\rthree"), "one\r# two‸\rthree")
    }

    func testHashWithoutBlankIsNotAHeadingMark() {
        XCTAssertEqual(run(.heading(1), "#tag‸"), "# #tag‸")
        XCTAssertEqual(run(.heading(1), "#######seven‸"), "# #######seven‸")
    }

    func testHeadingOnAnEmptyLineStartsOne() {
        XCTAssertEqual(run(.heading(3), "a\n‸\nb"), "a\n### ‸\nb")
        XCTAssertEqual(run(.heading(3), "‸"), "### ‸")
    }

    func testHeadingOverSeveralLinesSkipsBlankLines() {
        XCTAssertEqual(run(.heading(2), "⟦one\n\ntwo⟧"), "⟦## one\n\n## two⟧")
        XCTAssertEqual(run(.heading(2), "⟦## one\n\n## two⟧"), "⟦one\n\ntwo⟧")
        XCTAssertNil(run(.heading(2), "⟦\n\n⟧"))
    }

    func testInvalidLevelDoesNothing() {
        XCTAssertNil(run(.heading(0), "x‸"))
        XCTAssertNil(run(.heading(7), "x‸"))
    }

    // MARK: Lists and quote

    func testBulletedListToggles() {
        XCTAssertEqual(run(.bulletList, "⟦a\nb⟧"), "⟦- a\n- b⟧")
        XCTAssertEqual(run(.bulletList, "⟦- a\n- b⟧"), "⟦a\nb⟧")
        XCTAssertEqual(run(.bulletList, "⟦* a\n  b⟧"), "⟦- a\n  - b⟧")
    }

    func testNumberedListNumbersFromOneAndReplacesBullets() {
        XCTAssertEqual(run(.numberedList, "⟦a\nb\nc⟧"), "⟦1. a\n2. b\n3. c⟧")
        XCTAssertEqual(run(.numberedList, "⟦- a\n- b⟧"), "⟦1. a\n2. b⟧")
        XCTAssertEqual(run(.numberedList, "⟦1. a\n2. b⟧"), "⟦a\nb⟧")
        XCTAssertEqual(run(.bulletList, "⟦1. a\n2) b⟧"), "⟦- a\n- b⟧")
    }

    func testListKeepsTheIndent() {
        XCTAssertEqual(run(.bulletList, "⟦  a\n    b⟧"), "⟦  - a\n    - b⟧")
    }

    func testQuoteAddsAndRemoves() {
        XCTAssertEqual(run(.quote, "a‸"), "> a‸")
        XCTAssertEqual(run(.quote, "> a‸"), "a‸")
        XCTAssertEqual(run(.quote, "⟦a\n\nb⟧"), "⟦> a\n>\n> b⟧")      // the blank line stays in the block
        XCTAssertEqual(run(.quote, "⟦> a\n>\n> b⟧"), "⟦a\n\nb⟧")
        XCTAssertEqual(run(.quote, "‸"), "> ‸")
    }

    func testSelectionThatEndsAfterALineBreakDoesNotTouchTheNextLine() {
        XCTAssertEqual(run(.bulletList, "⟦a\nb\n⟧c"), "⟦- a\n- b⟧\nc")
    }

    func testCRLFSelectionKeepsEveryLineEnding() {
        XCTAssertEqual(run(.bulletList, "⟦a\r\nb\r\n⟧c"), "⟦- a\r\n- b⟧\r\nc")
        XCTAssertEqual(run(.quote, "⟦a\r\n\r\nb⟧"), "⟦> a\r\n>\r\n> b⟧")
    }

    // MARK: The edit is small

    func testTheEditCoversOnlyWhatChanges() {
        let text = "one\ntwo\nthree\n"
        let edit = MarkdownFormatter.edit(.heading(1), in: text, selection: NSRange(location: 5, length: 0))
        XCTAssertEqual(edit?.range, NSRange(location: 4, length: 0))
        XCTAssertEqual(edit?.replacement, "# ")
        let bold = MarkdownFormatter.edit(.bold, in: "a word b", selection: NSRange(location: 2, length: 4))
        XCTAssertEqual(bold?.range, NSRange(location: 2, length: 4))   // the word only, not the text around it
        XCTAssertEqual(bold?.replacement, "**word**")
        let off = MarkdownFormatter.edit(.bold, in: "a **word** b", selection: NSRange(location: 4, length: 4))
        XCTAssertEqual(off?.range, NSRange(location: 2, length: 8))
        XCTAssertEqual(off?.replacement, "word")
    }

    func testBadSelectionsDoNothing() {
        XCTAssertNil(MarkdownFormatter.edit(.bold, in: "abc", selection: NSRange(location: 2, length: 5)))
        XCTAssertNil(MarkdownFormatter.edit(.bold, in: "abc", selection: NSRange(location: NSNotFound, length: 0)))
    }

    func testEveryCommandOnEmptyTextDoesNotCrash() {
        let all: [MarkdownFormat] = [.bold, .italic, .strikethrough, .code, .link, .heading(1), .bodyText, .bulletList, .numberedList, .quote]
        for format in all {
            _ = MarkdownFormatter.edit(format, in: "", selection: NSRange(location: 0, length: 0))
        }
    }

    func testTwiceIsTheSameAsOnceForAllToggles() {
        // Doing a toggle twice must give the first text back (bold, italic, strike, code, quote and lists).
        let samples = ["hello world", "தமிழ் எழுத்து", "a 😀 b", "  indented"]
        let toggles: [MarkdownFormat] = [.bold, .italic, .strikethrough, .code, .bulletList, .numberedList, .quote, .heading(2)]
        for sample in samples {
            let ns = sample as NSString
            for format in toggles {
                let select = NSRange(location: 0, length: ns.length)
                guard let once = MarkdownFormatter.edit(format, in: sample, selection: select) else { continue }
                let changed = ns.replacingCharacters(in: once.range, with: once.replacement)
                guard let twice = MarkdownFormatter.edit(format, in: changed, selection: once.selection) else {
                    XCTFail("second \(format) gave nothing for \(sample)"); continue
                }
                let back = (changed as NSString).replacingCharacters(in: twice.range, with: twice.replacement)
                XCTAssertEqual(back.trimmingCharacters(in: .whitespaces), sample.trimmingCharacters(in: .whitespaces),
                               "\(format) twice on \(sample)")
            }
        }
    }
}
