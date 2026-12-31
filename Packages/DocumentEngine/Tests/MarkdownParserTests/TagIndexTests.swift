// covers: AC-IO-001
// The tag index (R6-12, FR-WS-007). Pure and read only.
import Testing
@testable import MarkdownParser

@Suite struct TagIndexTests {
    private func doc(_ path: String, _ text: String) -> TagIndex.Document { .init(path: path, text: text) }

    @Test func aTagInProseIsCounted() {
        #expect(TagIndex.tags(in: "Buy milk #todo today\n") == ["todo"])
        #expect(TagIndex.tags(in: "#todo at the start\n") == ["todo"])
        #expect(TagIndex.tags(in: "see (#todo) and [#idea]\n") == ["todo", "idea"])
    }

    @Test func aHeadingIsNotATag() {
        #expect(TagIndex.tags(in: "# Title\n## Sub heading\n###### Six\n").isEmpty)
        #expect(TagIndex.tags(in: "#notaheading\n") == ["notaheading"])
    }

    @Test func aUrlFragmentIsNotATag() {
        let text = "see http://x.com/#top and [here](#anchor) and a.md#section and https://x.org/p#frag\n"
        #expect(TagIndex.tags(in: text).isEmpty)
    }

    @Test func codeAndFencesAreIgnored() {
        let text = "`#inline` and ``#double`` real #yes\n```\n#in-fence\n```\n~~~\n#tilde\n~~~\n"
        #expect(TagIndex.tags(in: text) == ["yes"])
    }

    @Test func anUnclosedBacktickIsNotCode() {
        #expect(TagIndex.tags(in: "a ` #tag\n") == ["tag"])
    }

    @Test func frontMatterTagsCountAndTheBodyOfFrontMatterIsNotScanned() {
        let text = "---\ntags: [Alpha, \"#beta\"]\nnote: a #hidden word\n---\nBody #gamma\n"
        #expect(TagIndex.tags(in: text) == ["Alpha", "beta", "gamma"])
    }

    @Test func tagsAreTheSameIgnoringCaseAndFirstSpellingIsShown() {
        let r = TagIndex.index([doc("a.md", "#Todo\n"), doc("b.md", "#todo and #TODO\n")])
        #expect(r == [.init(tag: "Todo", files: ["a.md", "b.md"])])
    }

    @Test func eachFileIsListedOnceAndInTheOrderGiven() {
        let r = TagIndex.index([doc("z.md", "#x #x #x"), doc("a.md", "#x")])
        #expect(r.first?.files == ["z.md", "a.md"])
    }

    @Test func tagsAreSortedAndOnlyDigitsIsNotATag() {
        let r = TagIndex.index([doc("a.md", "#beta #alpha #12 #3d #a-b #x/y\n")])
        #expect(r.map(\.tag) == ["3d", "a-b", "alpha", "beta", "x/y"])
    }

    @Test func aTrailingDashOrSlashIsNotPartOfTheTag() {
        #expect(TagIndex.tags(in: "#todo- and #idea/ ok\n") == ["todo", "idea"])
    }

    @Test func entitiesAndMidWordHashesAreNotTags() {
        #expect(TagIndex.tags(in: "it&#39;s a#b c#d\n").isEmpty)
    }

    @Test func filesForATagWorksWithOrWithoutTheHash() {
        let r = TagIndex.index([doc("a.md", "#Todo"), doc("b.md", "x")])
        #expect(TagIndex.files(for: "todo", in: r) == ["a.md"])
        #expect(TagIndex.files(for: "#TODO", in: r) == ["a.md"])
        #expect(TagIndex.files(for: "none", in: r).isEmpty)
    }

    @Test func tamilTagsKeepTheirSigns() {
        let r = TagIndex.index([doc("a.md", "இது #தமிழ் குறிப்பு\n"), doc("b.md", "---\ntags: [தமிழ்]\n---\n")])
        #expect(r == [.init(tag: "தமிழ்", files: ["a.md", "b.md"])])
    }

    @Test func crlfAndEmptyInput() {
        #expect(TagIndex.tags(in: "a #x\r\n#y\r\n") == ["x", "y"])
        #expect(TagIndex.index([]).isEmpty)
        #expect(TagIndex.tags(in: "").isEmpty)
    }

    @Test func aWikiStyleHeadingLinkIsNotATag() {
        #expect(TagIndex.tags(in: "see [[#intro]] and #real\n") == ["real"])
    }

    @Test func tagsThatCompareEqualAreSortedTheSameEveryTime() {
        let docs = [doc("a.md", "#tag01 #tag1\n"), doc("b.md", "#tag1 #tag01\n")]
        let a = TagIndex.index(docs).map(\.tag)
        let b = TagIndex.index(docs.reversed()).map(\.tag)
        #expect(a == b)
    }

    @Test func aLeadingByteOrderMarkIsIgnored() {
        #expect(TagIndex.tags(in: "\u{FEFF}#one\n") == ["one"])
    }
}
