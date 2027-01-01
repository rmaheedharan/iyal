// covers: AC-IO-001
// Link statistics (R7-08, FR-DOC-008, FR-WS-007). Read only.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct LinkStatisticsTests {
    private func docs(_ files: [String: String]) -> [DocumentLinks] {
        files.map { DocumentLinks(path: $0.key, bytes: Array($0.value.utf8)) }
    }

    private func stats(_ files: [String: String], existing: Set<String>? = nil) -> LinkStatistics.Result {
        LinkStatistics.compute(summaries: docs(files), existing: existing ?? Set(files.keys))
    }

    @Test func aHubWithThreeIncomingLinksIsFirst() {
        let r = stats(["hub.md": "# Hub\n", "a.md": "[h](hub.md)\n", "b.md": "[h](hub.md) and [a](a.md)\n", "c.md": "[h](hub.md)\n"])
        #expect(r.mostLinked.first?.path == "hub.md")
        #expect(r.mostLinked.first?.linksIn == 3)
        #expect(r.mostLinked.first?.filesIn == 3)
        #expect(r.mostLinked.map(\.path) == ["hub.md", "a.md"])
    }

    @Test func aLinkToAMissingFileIsNotCounted() {
        let r = stats(["a.md": "[x](gone.md) [y](b.md)\n", "b.md": "text\n"])
        #expect(r.files.first { $0.path == "a.md" }?.linksOut == 1)
        #expect(r.files.first { $0.path == "b.md" }?.linksIn == 1)
        #expect(!r.files.contains { $0.path == "gone.md" })
    }

    @Test func aSelfLinkIsIgnored() {
        let r = stats(["a.md": "[me](a.md) [me](a.md#top) [other](b.md)\n", "b.md": "x\n"])
        #expect(r.files.first { $0.path == "a.md" }?.linksOut == 1)
        #expect(r.files.first { $0.path == "a.md" }?.linksIn == 0)
    }

    @Test func webLinksAnchorsAndImagesDoNotCount() {
        let r = stats(["a.md": "[w](https://x.org) [m](mailto:a@b.c) [h](#here) ![i](b.md)\n", "b.md": "x\n"])
        #expect(r.files.first { $0.path == "a.md" }?.linksOut == 0)
        #expect(r.noLinksOut == ["a.md", "b.md"])
    }

    @Test func filesWithNoLinksOutAreListedByPath() {
        let r = stats(["z.md": "x\n", "a.md": "[z](z.md)\n", "m.md": "y\n"])
        #expect(r.noLinksOut == ["m.md", "z.md"])
    }

    @Test func linksInSubfoldersResolveFromTheirFolder() {
        let r = stats(["notes/a.md": "[b](../top.md) [c](c.md)\n", "notes/c.md": "x\n", "top.md": "y\n"])
        #expect(r.files.first { $0.path == "top.md" }?.linksIn == 1)
        #expect(r.files.first { $0.path == "notes/c.md" }?.linksIn == 1)
    }

    @Test func twoLinksFromOneFileCountTwiceButAsOneFile() {
        let r = stats(["a.md": "[x](b.md) [y](b.md#h)\n", "b.md": "# h\n"])
        let b = r.files.first { $0.path == "b.md" }
        #expect(b?.linksIn == 2 && b?.filesIn == 1)
    }

    @Test func referenceDefinitionsCount() {
        let r = stats(["a.md": "[x][1]\n\n[1]: b.md\n", "b.md": "x\n"])
        #expect(r.files.first { $0.path == "b.md" }?.linksIn == 1)
    }

    @Test func onlyTheTopTenAreListed() {
        var files: [String: String] = ["src.md": (0..<12).map { "[l](t\($0).md)" }.joined(separator: " ")]
        for i in 0..<12 { files["t\(i).md"] = "x\n" }
        let r = stats(files)
        #expect(r.mostLinked.count == 10)
        #expect(r.mostLinked.map(\.path) == Array((0..<12).map { "t\($0).md" }.sorted().prefix(10)))
    }

    @Test func canonicalSpellingOfNamesMatches() {
        let composed = "caf\u{E9}.md"
        let decomposed = "cafe\u{301}.md"
        let r = stats(["a.md": "[c](\(decomposed))\n", composed: "x\n"])
        #expect(r.files.first { $0.path == composed }?.linksIn == 1)
    }

    @Test func emptyWorkspace() {
        let r = LinkStatistics.compute(summaries: [], existing: [])
        #expect(r.files.isEmpty && r.mostLinked.isEmpty && r.noLinksOut.isEmpty)
    }

    @Test func aSkippedDocumentIsNotListed() {
        let skipped = DocumentLinks(path: "big.md", references: [], anchors: [], skipped: true)
        let r = LinkStatistics.compute(summaries: [skipped, DocumentLinks(path: "a.md", bytes: Array("x".utf8))], existing: ["big.md", "a.md"])
        #expect(r.noLinksOut == ["a.md"])
    }
}
