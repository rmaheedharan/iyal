// covers: AC-DOC-009
import XCTest
@testable import IYAL

final class ParagraphReflowTests: XCTestCase {
    private func apply(_ edit: FormatEdit?, to text: String) -> String? {
        guard let edit else { return nil }
        return (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    func testWrapsTheCaretsParagraphAtTheWidth() {
        let text = "one two three four five six seven eight nine ten\n\nnext paragraph stays\n"
        let out = apply(ParagraphReflow.wrapEdit(in: text as NSString, selection: NSRange(location: 3, length: 0), width: 20), to: text)
        XCTAssertEqual(out, "one two three four\nfive six seven eight\nnine ten\n\nnext paragraph stays\n")
    }

    func testJoinPutsTheLinesOnOneLine() {
        let text = "one two\nthree  four\n  five\n\nlast\n"
        let out = apply(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 0, length: 0)), to: text)
        XCTAssertEqual(out, "one two three four five\n\nlast\n")
    }

    func testStructureIsLeftAlone() {
        let text = "# Heading text that is long enough to wrap if it were a paragraph\n- item one two three four five six\n> quote one two three four five six\n| a | b |\n    code code code code code\n```\nfenced one two three four five six\n```\n"
        let all = NSRange(location: 0, length: (text as NSString).length)
        XCTAssertNil(ParagraphReflow.wrapEdit(in: text as NSString, selection: all, width: 20))
        XCTAssertNil(ParagraphReflow.joinEdit(in: text as NSString, selection: all))
    }

    func testAHardBreakKeepsTheParagraph() {
        let text = "one two  \nthree four\n"
        XCTAssertNil(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 0, length: 0)))
        let slash = "one two\\\nthree four\n"
        XCTAssertNil(ParagraphReflow.joinEdit(in: slash as NSString, selection: NSRange(location: 0, length: 0)))
    }

    func testSelectionOfSeveralParagraphsAndFrontMatter() {
        let text = "---\ntitle: a b c d e f g h\n---\naa bb cc\ndd ee\n\nff gg\nhh\n"
        let all = NSRange(location: 0, length: (text as NSString).length)
        let out = apply(ParagraphReflow.joinEdit(in: text as NSString, selection: all), to: text)
        XCTAssertEqual(out, "---\ntitle: a b c d e f g h\n---\naa bb cc dd ee\n\nff gg hh\n")
    }

    func testLongWordGetsItsOwnLineAndTamilIsNotCut() {
        let words = ["short", "https://example.com/a/very/long/address/that/does/not/fit", "வணக்கம்", "தமிழ்"]
        XCTAssertEqual(ParagraphReflow.wrap(words, width: 20),
                       ["short", "https://example.com/a/very/long/address/that/does/not/fit", "வணக்கம் தமிழ்"])
    }

    func testCRLFAndNoFinalBreakAndAlreadyWrapped() {
        let text = "aa bb\r\ncc dd"
        let out = apply(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 0, length: 0)), to: text)
        XCTAssertEqual(out, "aa bb cc dd")
        let wrapped = "aa bb cc\n"
        XCTAssertNil(ParagraphReflow.wrapEdit(in: wrapped as NSString, selection: NSRange(location: 0, length: 0), width: 80))
        XCTAssertNil(ParagraphReflow.wrapEdit(in: "\n" as NSString, selection: NSRange(location: 0, length: 0)))
    }

    func testAWordThatLooksLikeStructureNeverStartsALine() {
        let words = ["aaaa", "bbbb", "-", "cccc", "1.", "dddd", ">", "eeee", "---", "#"]
        for row in ParagraphReflow.wrap(words, width: 9).dropFirst() {
            XCTAssertFalse(["-", "1.", ">", "---", "#"].contains(String(row.split(separator: " ").first ?? "")), row)
        }
        let text = "aaaa bbbb - cccc\n"
        XCTAssertNil(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 0, length: 0)))
    }

    func testATableWithoutOuterPipesIsNotAParagraph() {
        let text = "a | b\n--- | ---\n1 | 2\n"
        let all = NSRange(location: 0, length: (text as NSString).length)
        XCTAssertNil(ParagraphReflow.joinEdit(in: text as NSString, selection: all))
        XCTAssertNil(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 1, length: 0)))
        XCTAssertNil(ParagraphReflow.wrapEdit(in: text as NSString, selection: all, width: 20))
    }

    func testACodeSpanIsOneWordAndKeepsItsBlanks() {
        XCTAssertEqual(ParagraphReflow.tokens("a `x  y z` b"), ["a", "`x  y z`", "b"])
        XCTAssertEqual(ParagraphReflow.tokens("``a ` b`` c `open"), ["``a ` b``", "c", "`open"])
        let text = "see `a  b` and\nmore\n"
        let out = apply(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 0, length: 0)), to: text)
        XCTAssertEqual(out, "see `a  b` and more\n")
    }

    func testLinesInsideAMathBlockAreNotReflowed() {
        let text = "$$\na + b\n= c\n$$\n\nplain one\nplain two\n"
        let all = NSRange(location: 0, length: (text as NSString).length)
        let out = apply(ParagraphReflow.joinEdit(in: text as NSString, selection: all), to: text)
        XCTAssertEqual(out, "$$\na + b\n= c\n$$\n\nplain one plain two\n")
        XCTAssertNil(ParagraphReflow.joinEdit(in: text as NSString, selection: NSRange(location: 3, length: 0)), "the caret is inside the block")
    }
}
