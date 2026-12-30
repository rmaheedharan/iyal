// covers: AC-WORK-007
// LINKS-F8: a title of two or more lines over `===` or `---` is one heading with one anchor.
import Foundation
import Testing
@testable import MarkdownParser
@Suite struct SetextTitleAnchorTests {
    func anchors(_ s: String) -> Set<String> { HeadingAnchors.anchors(in: Array(s.utf8)) }

    @Test func aTitleOfTwoLinesIsOneAnchor() {
        #expect(anchors("Line one\nLine two\n=========\n\ntext\n") == ["line-one-line-two"])
        #expect(anchors("Alpha\nBeta\nGamma\n-----\n") == ["alpha-beta-gamma"])
    }

    @Test func oneLineTitlesAndOtherHeadingsStillWork() {
        #expect(anchors("Title\n=====\n\n## Sub\n\nOther\n---\n") == ["title", "sub", "other"])
        #expect(anchors("para\n\nTitle\n===\n") == ["title"])
    }

    @Test func aParagraphWithoutAnUnderlineIsNotATitleAndABlankLineEndsIt() {
        #expect(anchors("one\ntwo\n\nthree\n===\n") == ["three"])
        #expect(anchors("one\ntwo\n") == [])
        #expect(anchors("    code\n===\n") == [])
    }

    @Test func aRepeatedTitleGetsANumber() {
        #expect(anchors("A\nB\n=\n\nA\nB\n=\n") == ["a-b", "a-b-1"])
    }
}
