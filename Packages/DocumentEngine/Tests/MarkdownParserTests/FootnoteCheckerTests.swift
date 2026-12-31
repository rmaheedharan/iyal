// covers: AC-DOC-004
// Footnote checker (R7-07, FR-DOC-005, FR-DOC-004). Read only, one document.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FootnoteCheckerTests {
    private func kinds(_ text: String) -> [String] {
        FootnoteChecker.check(text).map { "\($0.kind):\($0.label):\($0.line)" }
    }

    @Test func aUsedOnlyNoteAndADefinedOnlyNoteGiveTwoFindings() {
        let text = "Text[^a] here.\n\n[^b]: never used\n"
        #expect(kinds(text) == ["undefined:a:1", "unused:b:3"])
    }

    @Test func aCleanDocumentGivesNothing() {
        #expect(FootnoteChecker.check("One[^1] two[^note].\n\n[^1]: First.\n[^note]: Second.\n").isEmpty)
        #expect(FootnoteChecker.check("").isEmpty)
        #expect(FootnoteChecker.check("no notes at all\n").isEmpty)
    }

    @Test func aNoteDefinedTwiceIsFoundAtTheLaterDefinition() {
        let r = FootnoteChecker.check("x[^a]\n\n[^a]: one\n[^a]: two\n")
        #expect(r == [.init(kind: .duplicate, label: "a", line: 4, firstLine: 3)])
    }

    @Test func aNoteInAFenceOrCodeSpanIsIgnored() {
        let text = "```\n[^1] and [^2]: x\n```\n`[^3]` and text\n~~~\n[^4]\n~~~\n"
        #expect(FootnoteChecker.check(text).isEmpty)
    }

    @Test func indentedCodeAndFrontMatterAreIgnored() {
        #expect(FootnoteChecker.check("---\nnote: [^a]\n---\ntext\n\n    [^b]\n").isEmpty)
    }

    @Test func anEscapedMarkIsNotANote() {
        #expect(FootnoteChecker.check("\\[^a] is not a note.\n").isEmpty)
    }

    @Test func caseDoesNotMatterAndTheFirstSpellingIsReported() {
        #expect(FootnoteChecker.check("Text[^Abc].\n\n[^abc]: ok\n").isEmpty)
        #expect(kinds("Text[^Abc] and [^ABC].\n") == ["undefined:Abc:1"])
    }

    @Test func aNoteUsedInsideAnotherDefinitionCounts() {
        let text = "Start[^a].\n\n[^a]: See also[^b].\n[^b]: Second.\n"
        #expect(FootnoteChecker.check(text).isEmpty)
    }

    @Test func aDefinitionMayContinueOnIndentedLinesAndAfterABlankLine() {
        let text = "T[^a] and [^b].\n\n[^a]: first line\n\n    second paragraph with [^b]\n\n[^b]: other\n"
        #expect(FootnoteChecker.check(text).isEmpty)
    }

    @Test func badLabelsAreNotNotes() {
        #expect(FootnoteChecker.check("[^] [^ a] [^a b] [a] [^x^y]\n").isEmpty)
    }

    @Test func findingsAreOrderedByLine() {
        let text = "[^z]: late\nUse[^q] and [^m].\n[^m]: m\n"
        #expect(kinds(text) == ["unused:z:1", "undefined:q:2"])
    }

    @Test func severalUsesGiveOneFindingAtTheFirstUse() {
        #expect(kinds("a[^x]\nb[^x]\nc[^x]\n") == ["undefined:x:1"])
    }

    @Test func tamilLabelsAndCrlfWork() {
        #expect(kinds("உரை[^குறிப்பு]\r\n\r\n[^குறிப்பு]: விளக்கம்\r\n").isEmpty)
        #expect(kinds("a[^x]\r\nb\r\n") == ["undefined:x:1"])
    }

    @Test func aLeadingByteOrderMarkIsIgnored() {
        #expect(kinds("\u{FEFF}Text[^a].\n") == ["undefined:a:1"])
    }
}
