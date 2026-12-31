// covers: AC-DOC-011
// The headings index and the duplicate and level-jump warnings (R6-10, FR-DOC-006, FR-DOC-008). Pure and read only.
import Testing
@testable import MarkdownParser

@Suite struct HeadingCheckerTests {
    @Test func headingsHaveLevelLineAndAnchor() {
        let r = HeadingChecker.check("# Title\n\n## Getting Started\ntext\n### A, B & C\n")
        #expect(r.headings == [
            .init(level: 1, line: 1, text: "Title", anchor: "title"),
            .init(level: 2, line: 3, text: "Getting Started", anchor: "getting-started"),
            .init(level: 3, line: 5, text: "A, B & C", anchor: "a-b--c"),
        ])
        #expect(r.warnings.isEmpty)
    }

    @Test func twoSetupHeadingsGiveOneWarningWithBothLines() {
        let r = HeadingChecker.check("# Guide\n## Setup\ntext\n## Setup\n")
        #expect(r.warnings == [.duplicateAnchor(anchor: "setup", lines: [2, 4])])
    }

    @Test func caseAndPunctuationDoNotHideADuplicate() {
        let r = HeadingChecker.check("## Set up!\n## set up\n## SET UP?\n")
        #expect(r.warnings == [.duplicateAnchor(anchor: "set-up", lines: [1, 2, 3])])
    }

    @Test func aLevelJumpIsReportedButGoingBackUpIsNot() {
        let r = HeadingChecker.check("# A\n### B\n## C\n# D\n")
        #expect(r.warnings == [.levelJump(line: 2, from: 1, to: 3)])
    }

    @Test func theFirstHeadingNeverJumps() {
        #expect(HeadingChecker.check("### Only\n").warnings.isEmpty)
    }

    @Test func aCleanFileGivesNoWarning() {
        #expect(HeadingChecker.check("# A\n## B\n### C\n## D\n").warnings.isEmpty)
        #expect(HeadingChecker.check("no headings\n").headings.isEmpty)
        #expect(HeadingChecker.check("").headings.isEmpty)
    }

    @Test func fencesAndFrontMatterAreSkipped() {
        let text = "---\ntitle: x\n# not a heading\n---\n# Real\n```\n# in a fence\n```\n"
        #expect(HeadingChecker.headings(in: text).map(\.text) == ["Real"])
        #expect(HeadingChecker.headings(in: text).map(\.line) == [5])
    }

    @Test func anUnterminatedFrontMatterIsNotFrontMatter() {
        #expect(HeadingChecker.headings(in: "---\n# A heading\n").map(\.text) == ["A heading"])
    }

    @Test func setextHeadingsCount() {
        let r = HeadingChecker.headings(in: "Title\n=====\n\nSub\n---\n\n- item\n---\n")
        #expect(r.map(\.level) == [1, 2])
        #expect(r.map(\.line) == [1, 4])
    }

    @Test func notHeadings() {
        let text = "#no space\n####### seven\n    # indented code\n\\# escaped\n"
        #expect(HeadingChecker.headings(in: text).isEmpty)
    }

    @Test func aClosingRunOfHashesIsDropped() {
        #expect(HeadingChecker.headings(in: "## Title ##\n# C#\n").map(\.text) == ["Title", "C#"])
    }

    @Test func crlfLineNumbers() {
        #expect(HeadingChecker.headings(in: "a\r\n# B\r\n## C").map(\.line) == [2, 3])
    }

    @Test func tamilHeadingsKeepTheirSignsInTheAnchor() {
        let r = HeadingChecker.check("# குறிப்புகள்\n## குறிப்புகள்\n")
        #expect(r.headings[0].anchor == "குறிப்புகள்")
        #expect(r.warnings == [.duplicateAnchor(anchor: "குறிப்புகள்", lines: [1, 2])])
    }

    @Test func anEmptyHeadingIsListedButNeverADuplicate() {
        let r = HeadingChecker.check("#\n##\n")
        #expect(r.headings.count == 2)
        #expect(r.warnings.isEmpty)
    }

    @Test func aLeadingByteOrderMarkIsIgnored() {
        #expect(HeadingChecker.headings(in: "\u{FEFF}# Title\n").map(\.text) == ["Title"])
        #expect(HeadingChecker.headings(in: "\u{FEFF}---\na: b\n---\n# T\n").map(\.line) == [4])
    }
}
