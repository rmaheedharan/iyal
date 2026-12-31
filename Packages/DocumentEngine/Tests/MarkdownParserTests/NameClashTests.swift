// covers: AC-WORK-007
// Names that a Mac disk treats as the same name (R3-WS-2, FILEOPS-CLASH-001): case and Unicode form. Pure.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct NameClashTests {
    @Test func aNameThatDiffersOnlyByCaseClashes() {
        let clash = NameClash.find("Notes.md", among: ["notes.md", "other.md"])
        #expect(clash == NameClash(existing: "notes.md", kind: .caseOnly))
    }

    @Test func aComposedAndADecomposedLetterClash() {
        let composed = "caf\u{E9}.md", decomposed = "cafe\u{301}.md"
        #expect(NameClash.find(composed, among: [decomposed]) == NameClash(existing: decomposed, kind: .unicodeForm))
        #expect(NameClash.find(decomposed, among: [composed]) == NameClash(existing: composed, kind: .unicodeForm))
    }

    @Test func caseAndFormTogetherClashToo() {
        let found = NameClash.find("CAF\u{C9}.md", among: ["cafe\u{301}.md"])
        #expect(found == NameClash(existing: "cafe\u{301}.md", kind: .caseAndUnicodeForm))
    }

    @Test func tamilNamesInAnotherFormClash() {
        // கொ as one letter (U+0BCA) and as கெ + ா (U+0BC6 U+0BBE) are the same canonical text.
        let one = "\u{0B95}\u{0BCA}.md", two = "\u{0B95}\u{0BC6}\u{0BBE}.md"
        #expect(NameClash.find(one, among: [two])?.kind == .unicodeForm)
    }

    @Test func theSameItemIsNotAClashWithItself() {
        #expect(NameClash.find("notes.md", among: ["notes.md", "a.md"], ignoring: "notes.md") == nil)
        // A rename that only changes the case of its own name is allowed.
        #expect(NameClash.find("Notes.md", among: ["notes.md", "a.md"], ignoring: "notes.md") == nil)
        // Another sibling that clashes is still found.
        #expect(NameClash.find("Notes.md", among: ["notes.md", "NOTES.md"], ignoring: "notes.md") == NameClash(existing: "NOTES.md", kind: .caseOnly))
    }

    @Test func theMostExactClashIsReportedWhateverTheOrder() {
        let siblings = ["NOTES.md", "notes.md", "Notes.md"]
        for list in [siblings, siblings.reversed()] {
            #expect(NameClash.find("Notes.md", among: list) == NameClash(existing: "Notes.md", kind: .exact))
        }
        let two = ["b.MD", "B.md"]
        #expect(NameClash.find("b.md", among: two) == NameClash(existing: "B.md", kind: .caseOnly))
        #expect(NameClash.find("b.md", among: two.reversed()) == NameClash(existing: "B.md", kind: .caseOnly))
    }

    @Test func differentNamesAndEmptyFoldersDoNotClash() {
        #expect(NameClash.find("a.md", among: []) == nil)
        #expect(NameClash.find("a.md", among: ["a.markdown", "ab.md", "a .md", "b.md"]) == nil)
        #expect(NameClash.find("a", among: ["a.md"]) == nil)
    }
}
