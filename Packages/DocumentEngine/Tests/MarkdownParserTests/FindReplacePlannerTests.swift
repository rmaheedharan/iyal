// covers: AC-DOC-009
// The Replace All plan for one document (R6-13, FR-DOC-002). Pure: nothing is written.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FindReplacePlannerTests {
    private func plan(_ text: String, _ search: String, _ with: String = "X",
                      matchCase: Bool = false, wholeWord: Bool = false) -> FindReplacePlanner.Plan {
        FindReplacePlanner.plan(text: text, search: search, replacement: with,
                                options: .init(matchCase: matchCase, wholeWord: wholeWord))
    }

    @Test func anEmptySearchGivesNothing() {
        #expect(plan("abc", "").count == 0)
        #expect(plan("", "a").count == 0)
    }

    @Test func wholeWordSkipsCatInsideCatalog() {
        let p = plan("a cat, catalog, concat, (cat) cat_ cat.", "cat", "dog", wholeWord: true)
        #expect(p.replacements.map(\.range.location) == [2, 25, 35])
        #expect(FindReplacePlanner.apply(p, to: "a cat, catalog, concat, (cat) cat_ cat.") == "a dog, catalog, concat, (dog) cat_ dog.")
    }

    @Test func withoutWholeWordEveryOccurrenceCounts() {
        #expect(plan("cat catalog concat", "cat").count == 3)
    }

    @Test func caseIsIgnoredUnlessAsked() {
        #expect(plan("Cat cat CAT", "cat").count == 3)
        #expect(plan("Cat cat CAT", "cat", matchCase: true).count == 1)
    }

    @Test func aLongerReplacementKeepsTheOtherRangesRight() {
        let text = "a b a b a"
        let p = plan(text, "a", "LONGER")
        #expect(p.replacements.map(\.range.location) == [0, 4, 8])
        #expect(p.replacements.map(\.resultRange.location) == [0, 9, 18])
        let result = FindReplacePlanner.apply(p, to: text) ?? ""
        #expect(result == "LONGER b LONGER b LONGER")
        for r in p.replacements { #expect((result as NSString).substring(with: r.resultRange) == "LONGER") }
    }

    @Test func aShorterOrEmptyReplacementKeepsThemRightToo() {
        let text = "xx-yy-xx"
        let p = plan(text, "xx", "")
        #expect(FindReplacePlanner.apply(p, to: text) == "-yy-")
        #expect(p.replacements.map(\.resultRange.location) == [0, 4])
    }

    @Test func matchesDoNotOverlap() {
        #expect(plan("aaaa", "aa").count == 2)
        #expect(plan("aaa", "aa").count == 1)
    }

    @Test func eachMatchHasLineAndContext() {
        let p = plan("first line\nsecond cat here\r\nthird cat", "cat", "dog")
        #expect(p.replacements.map(\.line) == [2, 3])
        #expect(p.replacements[0].before == "second ")
        #expect(p.replacements[0].after == " here")
        #expect(p.replacements[1].before == "third " && p.replacements[1].after == "")
        #expect(p.replacements[0].matched == "cat")
    }

    @Test func lineNumbersHandleCrAndCrlf() {
        let p = plan("a\rb x\r\nc x\nd x", "x")
        #expect(p.replacements.map(\.line) == [2, 3, 4])
    }

    @Test func contextIsShortened() {
        let long = String(repeating: "a", count: 100) + "X" + String(repeating: "b", count: 100)
        let r = plan(long, "X").replacements[0]
        #expect(r.before.count == FindReplacePlanner.contextLength && r.after.count == FindReplacePlanner.contextLength)
    }

    @Test func tamilWordsAreWholeWordsWithTheirSigns() {
        let text = "தமிழ் தமிழர் தமிழ்"
        let p = plan(text, "தமிழ்", "X", wholeWord: true)
        #expect(FindReplacePlanner.apply(p, to: text) == "X தமிழர் X")
    }

    @Test func rangesAreUtf16UnitsAfterEmoji() {
        let text = "😀 cat"
        let p = plan(text, "cat")
        #expect(p.replacements[0].range == NSRange(location: 3, length: 3))
        #expect(FindReplacePlanner.apply(p, to: text) == "😀 X")
    }

    @Test func applyToAnotherTextChangesNothing() {
        let p = plan("a cat here", "cat")
        #expect(FindReplacePlanner.apply(p, to: "ab") == nil)
    }

    @Test func applyRefusesATextWhereTheMatchIsNoLongerThere() {
        let p = plan("a cat here", "cat")
        #expect(FindReplacePlanner.apply(p, to: "a dog here") == nil)
        #expect(FindReplacePlanner.apply(p, to: "a cat here") != nil)
        #expect(FindReplacePlanner.apply(p, to: "a cAt here") == nil)
    }

    @Test func noMatchLeavesTheTextSame() {
        let p = plan("hello", "zzz")
        #expect(p.count == 0 && FindReplacePlanner.apply(p, to: "hello") == "hello")
    }

    @Test func specialCharactersAreOrdinaryText() {
        let text = "a.b a*b (x)"
        #expect(plan(text, ".").count == 1)
        #expect(plan(text, "a*b").count == 1)
        #expect(FindReplacePlanner.apply(plan(text, "(x)", "$1"), to: text) == "a.b a*b $1")
    }

    @Test func aMatchInsideOneTamilLetterIsNotTaken() {
        let text = "கு க கூ"  // கு = க + vowel sign
        let p = plan(text, "க", "X")
        #expect(p.count == 1)
        #expect(FindReplacePlanner.apply(p, to: text) == "கு X கூ")
    }

    @Test func aMatchThatEndsBeforeACombiningMarkOrInsideAnEmojiIsNotTaken() {
        #expect(plan("e\u{301}", "e", "X").count == 0)
        #expect(plan("a\u{1F468}\u{200D}\u{1F469}b", "\u{1F468}", "X").count == 0)
        #expect(plan("a\u{1F468}\u{200D}\u{1F469}b", "a", "X").count == 1)
    }
}

