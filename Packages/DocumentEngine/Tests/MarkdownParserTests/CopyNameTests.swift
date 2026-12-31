// covers: AC-WORK-007
// The name of a duplicate (R5-08, FR-WS-003). Pure.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct CopyNameTests {
    @Test func theFirstCopyIsNameCopy() {
        #expect(CopyName.first(for: "note.md", isFolder: false, siblings: ["note.md"]) == "note copy.md")
    }

    @Test func nextCopiesAreNumberedFromTwo() {
        let one = ["note.md", "note copy.md"]
        #expect(CopyName.first(for: "note.md", isFolder: false, siblings: one) == "note copy 2.md")
        let two = one + ["note copy 2.md"]
        #expect(CopyName.first(for: "note.md", isFolder: false, siblings: two) == "note copy 3.md")
    }

    @Test func aGapIsFilledFirst() {
        let names = ["note.md", "note copy.md", "note copy 3.md"]
        #expect(CopyName.first(for: "note.md", isFolder: false, siblings: names) == "note copy 2.md")
    }

    @Test func copyingACopyDoesNotStackTheWord() {
        #expect(CopyName.name(for: "note copy.md", isFolder: false, number: 1) == "note copy.md")
        #expect(CopyName.first(for: "note copy.md", isFolder: false, siblings: ["note.md", "note copy.md"]) == "note copy 2.md")
        #expect(CopyName.name(for: "note copy 7.md", isFolder: false, number: 8) == "note copy 8.md")
    }

    @Test func caseAndUnicodeFormCountAsTaken() {
        #expect(CopyName.first(for: "note.md", isFolder: false, siblings: ["NOTE COPY.MD"]) == "note copy 2.md")
        #expect(CopyName.first(for: "caf\u{E9}.md", isFolder: false, siblings: ["cafe\u{301} copy.md"]) == "caf\u{E9} copy 2.md")
    }

    @Test func aNameWithoutAnExtensionOrWithOnlyALeadingDot() {
        #expect(CopyName.name(for: "README", isFolder: false, number: 1) == "README copy")
        #expect(CopyName.name(for: ".gitignore", isFolder: false, number: 2) == ".gitignore copy 2")
        #expect(CopyName.name(for: "notes.", isFolder: false, number: 1) == "notes. copy")
    }

    @Test func aFolderKeepsItsWholeNameAsTheStem() {
        #expect(CopyName.name(for: "Drafts v1.2", isFolder: true, number: 1) == "Drafts v1.2 copy")
        #expect(CopyName.name(for: "Drafts v1.2", isFolder: false, number: 1) == "Drafts v1 copy.2")
    }

    @Test func onlyTheLastExtensionMoves() {
        #expect(CopyName.name(for: "a.b.md", isFolder: false, number: 1) == "a.b copy.md")
    }

    @Test func tamilNamesWork() {
        #expect(CopyName.name(for: "குறிப்பு.md", isFolder: false, number: 2) == "குறிப்பு copy 2.md")
    }

    @Test func aStemThatIsOnlyCopyIsKept() {
        #expect(CopyName.name(for: "copy.md", isFolder: false, number: 1) == "copy copy.md")
    }

    @Test func nilWhenTheNumbersRunOut() {
        let all = (1...CopyName.maxNumber).map { CopyName.name(for: "a.md", isFolder: false, number: $0) }
        #expect(CopyName.first(for: "a.md", isFolder: false, siblings: all) == nil)
    }
}
