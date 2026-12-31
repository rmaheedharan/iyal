// covers: AC-DOC-007
// The front matter reader (R6-11, FR-DOC-004, FR-DOC-003). Pure and read only.
import Testing
@testable import MarkdownParser

@Suite struct FrontMatterReaderTests {
    @Test func titleDateAndTagsAreRead() throws {
        let fm = try #require(FrontMatterReader.read("---\ntitle: My Note\ndate: 2026-12-31\ntags: [a, b, c]\n---\nBody\n"))
        #expect(fm.title == "My Note" && fm.date == "2026-12-31" && fm.tags == ["a", "b", "c"])
        #expect(fm.endLine == 5)
        #expect(fm.entries.map(\.line) == [2, 3, 4])
    }

    @Test func aCrlfBlockWorks() throws {
        let fm = try #require(FrontMatterReader.read("---\r\ntitle: Win\r\ntags: [x]\r\n---\r\nBody"))
        #expect(fm.title == "Win" && fm.tags == ["x"] && fm.endLine == 4)
        #expect(fm.raw == "title: Win\r\ntags: [x]")
    }

    @Test func anUnterminatedBlockIsNotFrontMatter() {
        #expect(FrontMatterReader.read("---\ntitle: x\nbody without a close\n") == nil)
    }

    @Test func noBlockOrNotOnTheFirstLine() {
        #expect(FrontMatterReader.read("") == nil)
        #expect(FrontMatterReader.read("title: x\n") == nil)
        #expect(FrontMatterReader.read("\n---\ntitle: x\n---\n") == nil)
    }

    @Test func anEmptyBlockIsFrontMatterWithNoEntries() throws {
        let fm = try #require(FrontMatterReader.read("---\n---\ntext"))
        #expect(fm.entries.isEmpty && fm.title == nil && fm.tags.isEmpty && fm.endLine == 2)
    }

    @Test func aNestedMapIsReturnedAsRawText() throws {
        let fm = try #require(FrontMatterReader.read("---\nauthor:\n  name: Ann\n  mail: a@x\ntitle: T\n---\n"))
        #expect(fm.entries.first?.value == .raw("  name: Ann\n  mail: a@x"))
        #expect(fm.title == "T")
    }

    @Test func aBlockListOfTagsIsRead() throws {
        let fm = try #require(FrontMatterReader.read("---\ntags:\n  - one\n  - \"two words\"\n  -  three\ntitle: T\n---\n"))
        #expect(fm.tags == ["one", "two words", "three"] && fm.title == "T")
    }

    @Test func quotesAreRemovedAndCommentsDropped() throws {
        let fm = try #require(FrontMatterReader.read("---\ntitle: \"Quoted: yes\"\ndate: 2026-01-01 # a note\n---\n"))
        #expect(fm.title == "Quoted: yes" && fm.date == "2026-01-01")
    }

    @Test func tagsAsACommaStringAreSplit() throws {
        let fm = try #require(FrontMatterReader.read("---\ntags: a, b\n---\n"))
        #expect(fm.tags == ["a", "b"])
        #expect(try #require(FrontMatterReader.read("---\ntags: solo\n---\n")).tags == ["solo"])
    }

    @Test func keysAreFoundIgnoringCaseAndTheFirstWins() throws {
        let fm = try #require(FrontMatterReader.read("---\nTitle: First\ntitle: Second\n---\n"))
        #expect(fm.title == "First" && fm.entries.count == 1)
    }

    @Test func linesThatAreNotEntriesStayInRaw() throws {
        let fm = try #require(FrontMatterReader.read("---\n# comment\n\njust text\nkey:no-space\ntitle: T\n---\n"))
        #expect(fm.entries.map(\.key) == ["title"])
        #expect(fm.raw == "# comment\n\njust text\nkey:no-space\ntitle: T")
    }

    @Test func aMapOrBlockScalarValueIsRaw() throws {
        let fm = try #require(FrontMatterReader.read("---\nmeta: {a: 1}\nsummary: |\n  long\n  text\n---\n"))
        #expect(fm.entries[0].value == .raw("{a: 1}"))
        #expect(fm.entries[1].value == .raw("summary: |\n  long\n  text"))
    }

    @Test func tamilTagsAndTitleAreKept() throws {
        let fm = try #require(FrontMatterReader.read("---\ntitle: குறிப்புகள்\ntags: [தமிழ், எழுத்து]\n---\n"))
        #expect(fm.title == "குறிப்புகள்" && fm.tags == ["தமிழ்", "எழுத்து"])
    }

    @Test func aByteOrderMarkAndDotsCloseAreAccepted() throws {
        let fm = try #require(FrontMatterReader.read("\u{FEFF}---\ntitle: T\n...\nbody"))
        #expect(fm.title == "T" && fm.endLine == 3)
    }

    @Test func anEmptyListAndAnEmptyValueGiveNothing() throws {
        let fm = try #require(FrontMatterReader.read("---\ntags: []\ntitle:\n---\n"))
        #expect(fm.tags.isEmpty && fm.title == nil)
    }
}
