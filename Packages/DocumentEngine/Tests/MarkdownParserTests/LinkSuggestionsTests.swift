// covers: AC-WORK-005
// Suggestions for a link to a file that is not there (R4-WS-2). Pure: file names are given as text.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct LinkSuggestionsTests {
    @Test func aFileThatDiffersOnlyByCaseIsSuggestedFirst() {
        let found = LinkSuggestions.suggest(for: "notes/Plan.md", existing: ["notes/plans.md", "notes/plan.md", "other/Plan.md"])
        #expect(found.first == "notes/plan.md")
        #expect(found == ["notes/plan.md", "other/Plan.md", "notes/plans.md"])
    }

    @Test func aNameInAnotherUnicodeFormIsTheSameName() {
        #expect(LinkSuggestions.suggest(for: "caf\u{E9}.md", existing: ["cafe\u{301}.md"]) == ["cafe\u{301}.md"])
    }

    @Test func aTypoGivesTheCloseNamesAndOnlyAtMostThree() {
        let existing = ["readme.md", "readne.md", "reading.md", "readmi.md", "readma.md", "zzz.md"]
        let found = LinkSuggestions.suggest(for: "readme2.md", existing: existing)
        #expect(found.count == 3)
        #expect(!found.contains("zzz.md"))
        #expect(LinkSuggestions.suggest(for: "readme2.md", existing: existing, limit: 1).count == 1)
        #expect(LinkSuggestions.suggest(for: "readme2.md", existing: existing, limit: 0).isEmpty)
    }

    @Test func theSameFolderComesBeforeAnotherFolderForTheSameName() {
        let found = LinkSuggestions.suggest(for: "a/guide.md", existing: ["b/guide.md", "a/Guide.md", "c/guide.md"])
        #expect(found == ["a/Guide.md", "b/guide.md", "c/guide.md"])
    }

    @Test func nothingIsSuggestedWhenNothingIsClose() {
        #expect(LinkSuggestions.suggest(for: "projects/budget.md", existing: ["a.md", "totally-different.md", "notes/x.md"]).isEmpty)
        #expect(LinkSuggestions.suggest(for: "a.md", existing: []).isEmpty)
        #expect(LinkSuggestions.suggest(for: "", existing: ["a.md"]).isEmpty)
    }

    @Test func aShortNameAllowsOnlyOneChange() {
        #expect(LinkSuggestions.suggest(for: "ab.md", existing: ["ac.md"]) == ["ac.md"])
        #expect(LinkSuggestions.suggest(for: "ab.md", existing: ["cd.md"]).isEmpty)
    }

    @Test func hiddenFilesAndTheMissingPathItselfAreNeverSuggested() {
        #expect(LinkSuggestions.suggest(for: "plan.md", existing: [".plan.md", "x/.git/plan.md", "plan.md"]).isEmpty)
    }

    @Test func theAnswerDoesNotDependOnTheListingOrOnDuplicates() {
        let existing = ["b/plan.md", "a/plan.md", "c/plans.md", "a/plan.md"]
        let one = LinkSuggestions.suggest(for: "plan.md", existing: existing)
        let two = LinkSuggestions.suggest(for: "plan.md", existing: existing.reversed())
        #expect(one == two)
        #expect(one == ["a/plan.md", "b/plan.md", "c/plans.md"])
    }

    @Test func aHugeNameIsRefusedAndALongOneIsCheap() {
        let huge = String(repeating: "a", count: LinkSuggestions.maxNameLength + 1) + ".md"
        #expect(LinkSuggestions.suggest(for: huge, existing: [huge]).isEmpty)
        let long = String(repeating: "a", count: 200) + ".md"
        let near = String(repeating: "a", count: 199) + ".md"
        #expect(LinkSuggestions.suggest(for: long, existing: [near]) == [near])
    }

    @Test func theDistanceIsCountedInLettersAndStopsAtTheLimit() {
        #expect(LinkSuggestions.distance("kitten", "sitten", within: 3) == 1)
        #expect(LinkSuggestions.distance("abc", "abcd", within: 3) == 1)
        #expect(LinkSuggestions.distance("", "ab", within: 3) == 2)
        #expect(LinkSuggestions.distance("abcdef", "uvwxyz", within: 3) == nil)
        #expect(LinkSuggestions.distance("a", "abcdef", within: 3) == nil)
    }
}
