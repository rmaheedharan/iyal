// covers: AC-WORK-007
// Link scanner, resolver, heading anchors and checker (FR-DOC-008, FR-EXP-002 GitHub anchors; UXC-FILEOPS-01-L05).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct LinkCheckerTests {
    func scan(_ s: String) -> [LinkReference] { LinkScanner.scan(Array(s.utf8)) }
    func dests(_ s: String) -> [String] { scan(s).map(\.destination) }

    @Test func findsInlineLinksImagesAndDefinitionsWithByteRanges() {
        let text = "# T\n[a](one.md) and ![pic](img/p.png \"title\")\n\n[ref]: <two words.md>\n"
        let refs = scan(text)
        #expect(refs.map(\.destination) == ["one.md", "img/p.png", "two words.md"])
        #expect(refs.map(\.kind) == [.link, .image, .definition])
        #expect(refs.map(\.line) == [2, 2, 4])
        let bytes = Array(text.utf8)
        for r in refs { #expect(String(decoding: bytes[r.range], as: UTF8.self) == r.destination) }
        #expect(refs[2].angleBrackets)
    }

    @Test func codeFrontMatterAndCodeSpansAreNotLinks() {
        let text = "---\ntitle: [x](front.md)\n---\n```\n[a](fenced.md)\n```\n~~~sh\n[b](tilde.md)\n~~~\n`[c](span.md)` and ``[d](`x`.md)`` [e](real.md)\n"
        #expect(dests(text) == ["real.md"])
    }

    @Test func aLongerFenceStaysOpenUntilItsOwnClose() {
        #expect(dests("````\n```\n[a](inside.md)\n```\n````\n[b](out.md)\n") == ["out.md"])
    }

    @Test func tamilAndPercentEncodedNamesKeepTheirBytes() {
        let text = "[தமிழ்](கட்டுரை/முகப்பு.md) [s](a%20b.md)"
        #expect(dests(text) == ["கட்டுரை/முகப்பு.md", "a%20b.md"])
        let bytes = Array(text.utf8)
        let r = scan(text)[0]
        #expect(String(decoding: bytes[r.range], as: UTF8.self) == "கட்டுரை/முகப்பு.md")
    }

    @Test func nestedImageInsideALinkAndBalancedParentheses() {
        #expect(dests("[![alt](badge.svg)](https://x.example)") == ["badge.svg", "https://x.example"])
        #expect(dests("[a](page(1).md) [b](x.md \"t\") [c](<p q.md>)") == ["page(1).md", "x.md", "p q.md"])
    }

    @Test func linkTextMayWrapOverLinesButNotAcrossParagraphs() {
        #expect(dests("[long\ntext](wrapped.md)") == ["wrapped.md"])
        #expect(dests("[broken\n\ntext](no.md)").isEmpty)
        #expect(dests("\\[a](escaped.md) [^note]: not a link\n").isEmpty)
    }

    @Test func footnoteAndPlainBracketsAreIgnored() {
        #expect(dests("[^1]: [text] and [only brackets] (not a link)").isEmpty)
    }

    @Test func crlfAndBomDocumentsAreScanned() {
        let bytes = [UInt8](arrayLiteral: 0xEF, 0xBB, 0xBF) + Array("---\r\nk: [a](f.md)\r\n---\r\n[a](x.md)\r\n".utf8)
        #expect(LinkScanner.scan(bytes).map(\.destination) == ["x.md"])
    }

    @Test func resolvesRelativeRootAnchorAndExternalDestinations() {
        let r = LinkResolver.resolve
        #expect(r("b.md", "notes/a.md") == .path("notes/b.md", fragment: nil))
        #expect(r("../img/p%20q.png", "notes/a.md") == .path("img/p q.png", fragment: nil))
        #expect(r("/top.md#Intro", "notes/a.md") == .path("top.md", fragment: "Intro"))
        #expect(r("./x/./y.md?raw=1", "a.md") == .path("x/y.md", fragment: nil))
        #expect(r("#sec", "a.md") == .anchor("sec"))
        #expect(r("a.md#x", "a.md") == .path("a.md", fragment: "x"))
        #expect(r("https://example.com/a", "a.md") == .external)
        #expect(r("mailto:me@example.com", "a.md") == .external)
        #expect(r("//cdn.example/x", "a.md") == .external)
        #expect(r("../../up.md", "notes/a.md") == .outsideWorkspace)
        #expect(r("", "a.md") == .empty)
        #expect(r("%E0%A4", "a.md") == .path("%E0%A4", fragment: nil))  // bad UTF-8 stays as written
    }

    @Test func headingAnchorsFollowGitHub() {
        let text = "---\ntitle: x\n---\n# Hello, *World*!\n## Hello, World!\n### தமிழ் தலைப்பு ###\n```\n# not a heading\n```\n#nospace\n## [Link](x.md) `code`\n<a name=\"old\"></a>\n"
        let a = HeadingAnchors.anchors(in: Array(text.utf8))
        #expect(a == ["hello-world", "hello-world-1", "தமிழ்-தலைப்பு", "link-code", "old"])
    }

    @Test func checkerReportsMissingTargetsAnchorsCaseAndEscapes() {
        let docs: [String: [UInt8]] = [
            "a.md": Array("# Intro\n[ok](b.md) [asset](img/p.png) [dir](img) [anchor](b.md#top) [bad](b.md#nope) [self](#intro) [selfbad](#zzz)\n[gone](missing.md)\n[case](B.MD)\n[out](../x.md) [web](https://e.com/x)\n".utf8),
            "b.md": Array("# Top\n".utf8),
        ]
        let r = LinkChecker.check(documents: docs, existing: ["a.md", "b.md", "img/p.png"])
        let got = r.diagnostics.map { "\($0.document):\($0.line):\($0.destination):\($0.problem.rawValue)" }
        #expect(got == ["a.md:2:b.md#nope:missingAnchor", "a.md:2:#zzz:missingAnchor", "a.md:3:missing.md:missingTarget",
                        "a.md:4:B.MD:caseMismatch", "a.md:5:../x.md:outsideWorkspace"])
        #expect(r.checkedLinks == 10)
    }

    @Test func linkLinesToSourceFilesAreNotHeadings() {
        let docs: [String: [UInt8]] = ["a.md": Array("[l](code.md#L10-L20)\n".utf8), "code.md": Array("text\n".utf8)]
        #expect(LinkChecker.check(documents: docs, existing: ["a.md", "code.md"]).diagnostics.isEmpty)
    }

    @Test func documentsLinkingToAFileOrFolderAreFoundAndOwnLinksIgnored() {
        let docs: [String: [UInt8]] = [
            "a.md": Array("[x](docs/b.md) `[y](docs/c.md)`".utf8),
            "docs/b.md": Array("[a](../a.md) [self](c.md)".utf8),
            "docs/c.md": Array("[a](../a.md)".utf8),
            "other.md": Array("![i](/docs/img/p.png)".utf8),
        ]
        #expect(LinkChecker.documents(linkingTo: ["docs/b.md"], in: docs) == ["a.md"])
        #expect(LinkChecker.documents(linkingTo: ["docs"], in: docs) == ["a.md", "other.md"])
        #expect(LinkChecker.documents(linkingTo: ["DOCS/C.MD"], in: docs) == ["docs/b.md"])
        #expect(LinkChecker.documents(linkingTo: ["a.md"], in: docs) == ["docs/b.md", "docs/c.md"])
    }

    @Test func scanNeverChangesTheSourceAndHandlesHugeAndHostileInput() {
        var s = "[a](x.md) "
        s += String(repeating: "[", count: 20_000) + String(repeating: "(", count: 20_000)
        _ = scan(s)  // must finish: a bracket looks ahead at most `maxSpan` bytes
        var ticks = ""
        for n in 1...800 { ticks += String(repeating: "`", count: n) + " " }
        _ = scan(ticks)
        let big = [UInt8](repeating: 0x41, count: LinkScanner.maxBytes + 1)
        #expect(LinkScanner.scan(big).isEmpty)
    }

    // MARK: hardening (follow-ups of the first review)

    @Test func headingsInQuotesListsAndUnderlinedTitlesAreAnchors() {
        let text = "Title one\n=========\n\n> ## Quoted head\n\n- ### In list\n1. ## Numbered\n\nSecond\n------\n\n---\n\n## _Emph_ and snake_case\n"
        let a = HeadingAnchors.anchors(in: Array(text.utf8))
        #expect(a == ["title-one", "quoted-head", "in-list", "numbered", "second", "emph-and-snake_case"])
    }

    @Test func tamilNamesInAnotherUnicodeFormStillMatchAsOnApfs() {
        let nfc = "\u{0B95}\u{0BCA}.md"            // கொ as one vowel sign
        let nfd = "\u{0B95}\u{0BC6}\u{0BBE}.md"   // கொ as two vowel signs: the same name on APFS
        #expect(Array(nfd.unicodeScalars) != Array(nfc.unicodeScalars))
        let docs: [String: [UInt8]] = ["a.md": Array("[x](\(nfc))".utf8)]
        #expect(LinkChecker.check(documents: docs, existing: ["a.md", nfd]).diagnostics.isEmpty)
        let upper = LinkChecker.check(documents: ["a.md": Array("[x](Readme.MD)".utf8)], existing: ["a.md", "readme.md"])
        #expect(upper.diagnostics.map(\.problem) == [.caseMismatch])
    }

    @Test func hiddenAndUnlistedFoldersAreNotJudged() {
        let docs: [String: [UInt8]] = ["a.md": Array("[h](.github/x.md) [o](linked/deep/f.md) [m](missing.md)".utf8)]
        let r = LinkChecker.check(documents: docs, existing: ["a.md", "linked"], opaque: ["linked"])
        #expect(r.diagnostics.map(\.destination) == ["missing.md"])
        #expect(r.checkedLinks == 1)
    }

    @Test func twoEqualLinksOnOneLineGetDifferentIds() {
        let docs: [String: [UInt8]] = ["a.md": Array("[x](gone.md) [y](gone.md)".utf8)]
        let ids = LinkChecker.check(documents: docs, existing: ["a.md"]).diagnostics.map(\.id)
        #expect(ids.count == 2 && Set(ids).count == 2)
    }

    @Test func summariesKeepOnlyLinksAndAnchorsAndGiveTheSameResult() {
        let bytes = Array("# Head\n[a](b.md#head) [c](#nope)\n".utf8)
        let one = LinkChecker.check(documents: ["a.md": bytes, "b.md": Array("# Head\n".utf8)], existing: ["a.md", "b.md"])
        let two = LinkChecker.check(summaries: [DocumentLinks(path: "a.md", bytes: bytes), DocumentLinks(path: "b.md", bytes: Array("# Head\n".utf8))],
                                    existing: ["a.md", "b.md"])
        #expect(one == two)
        #expect(one.diagnostics.map(\.destination) == ["#nope"])
        #expect(DocumentLinks(path: "big.md", bytes: [UInt8](repeating: 0x41, count: LinkScanner.maxBytes + 1)).skipped)
    }

    @Test func aFiveMegabyteDocumentOfBracketsIsScannedInBoundedTime() {
        var bytes = [UInt8](repeating: 0x5B, count: LinkScanner.maxBytes)   // every byte looks for a closing bracket
        let start = ContinuousClock.now
        _ = LinkScanner.scan(bytes)
        bytes = [UInt8](repeating: 0x60, count: 2_000_000) + Array(" [a](x.md)".utf8)
        _ = LinkScanner.scan(bytes)
        #expect(ContinuousClock.now - start < .seconds(20))
    }
}

@Suite struct BacklinkTests {
    func sums(_ d: [String: String]) -> [DocumentLinks] { d.map { DocumentLinks(path: $0.key, bytes: Array($0.value.utf8)) } }

    @Test func listsEveryLinkToAFileWithLineAndSkipsItsOwnLinks() {
        let s = sums(["a.md": "x\n[one](docs/t.md) and [two](docs/t.md#h)\n", "docs/t.md": "[self](t.md)", "z.md": "![i](/docs/t.md) [no](docs/u.md)"])
        let b = LinkChecker.backlinks(to: "docs/t.md", in: s)
        #expect(b.map { "\($0.document):\($0.line):\($0.destination)" } == ["a.md:2:docs/t.md", "a.md:2:docs/t.md#h", "z.md:1:/docs/t.md"])
        #expect(Set(b.map(\.id)).count == 3)
    }

    @Test func aFolderTargetCountsEverythingInsideAndCaseIsFolded() {
        let s = sums(["a.md": "[p](Docs/img/p.png)", "b.md": "[o](other/p.png)"])
        #expect(LinkChecker.backlinks(to: "docs", in: s).map(\.document) == ["a.md"])
        #expect(LinkChecker.backlinks(to: "nothing.md", in: s).isEmpty)
    }
}

@Suite struct CompatibilityScannerTests {
    func kinds(_ s: String) -> [CompatibilityNote.Kind] { CompatibilityScanner.scan(Array(s.utf8)).map(\.kind) }

    @Test func findsEachConstructGitHubShowsDifferently() {
        let text = "# Title {#top .big}\n\nSee [[Other Page]] and ==marked== and %%hidden%% and ^[note].\n\nTerm\n: Definition\n\n:::note\ntext\n:::\n\n![a](file:///Users/me/p.png) ![b](/Users/me/q.png) ![ok](img/p.png)\n"
        #expect(kinds(text) == [.headingAttributes, .wikiLink, .highlight, .obsidianComment, .inlineFootnote, .definitionList,
                                .directive, .directive, .localImagePath, .localImagePath])
    }

    @Test func codeFrontMatterAndPlainTextAreQuiet() {
        let text = "---\ntitle: ==x== [[y]]\n---\n```\n[[a]] ==b== %%c%%\n```\n`[[d]]` a == b == c, 1 === 2, C = a[[0]]\n\n: after a blank line it is not a definition\n"
        // `a[[0]]` is a wiki-link shape and is reported; the rest is quiet (spaces inside `== b ==`, `===`, code, front matter).
        #expect(kinds(text) == [.wikiLink])
    }

    @Test func notesCarryLineOffsetAndShortSnippet() {
        let n = CompatibilityScanner.scan(Array("a\n\nTamil [[தமிழ்]] x\n".utf8))
        #expect(n.count == 1 && n[0].line == 3 && n[0].snippet == "[[தமிழ்]]")
        #expect(Array("a\n\nTamil [[தமிழ்]] x\n".utf8)[n[0].offset] == 0x5B)
    }

    @Test func windowsAndHomePathsAreLocalButRelativeAndRootPathsAreNot() {
        for p in ["file:///x.png", "C:\\pics\\a.png", "c:/a.png", "/Volumes/D/a.png", "/home/u/a.png"] { #expect(CompatibilityScanner.isLocalPath(p)) }
        for p in ["img/a.png", "/assets/a.png", "https://e.com/a.png", "../a.png"] { #expect(!CompatibilityScanner.isLocalPath(p)) }
    }

    @Test func hostileInputFinishes() {
        let big = [UInt8](repeating: 0x3D, count: 1_000_000)
        _ = CompatibilityScanner.scan(big)
        _ = CompatibilityScanner.scan([UInt8](repeating: 0x5B, count: 500_000))
    }
}
