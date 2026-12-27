// covers: AC-WORK-007
// Link rewrite plan, apply and undo when files move (FR-DOC-008; UXC-FILEOPS-01 Q3, owner decision 2026-12-27).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct LinkRewriteTests {
    func docs(_ d: [String: String]) -> [String: [UInt8]] { d.mapValues { Array($0.utf8) } }
    func text(_ b: [UInt8]?) -> String { String(decoding: b ?? [], as: UTF8.self) }
    func run(_ moves: [LinkMove], _ d: [String: String]) throws -> (LinkRewritePlan, [String: String]) {
        let documents = docs(d)
        let plan = try LinkRewrite.plan(moves: moves, documents: documents)
        let result = try LinkRewrite.apply(plan, to: documents)
        return (plan, result.after.mapValues { String(decoding: $0, as: UTF8.self) })
    }

    @Test func aRenamedFileIsUpdatedInLinksImagesAndDefinitionsWithFragmentAndQuery() throws {
        let (plan, out) = try run([LinkMove(from: "a.md", to: "notes/b.md")], [
            "index.md": "[a](a.md) ![p](a.md#x) [r][1]\n\n[1]: a.md?v=2#top \"Title\"\n[keep](other.md)\n",
            "a.md": "# A\n",
        ])
        #expect(out["index.md"] == "[a](notes/b.md) ![p](notes/b.md#x) [r][1]\n\n[1]: notes/b.md?v=2#top \"Title\"\n[keep](other.md)\n")
        #expect(plan.edits.map(\.line) == [1, 1, 3])
        #expect(plan.changedDocuments == ["index.md"])
    }

    @Test func aPlanChangesNothingAndTheApplyTouchesOnlyDestinationBytes() throws {
        let original = "Tamil: [இயல்](a.md) text\r\nsecond [x](a.md)\r\n"
        let documents = docs(["i.md": original, "a.md": ""])
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: documents)
        #expect(text(documents["i.md"]) == original)
        let result = try LinkRewrite.apply(plan, to: documents)
        #expect(text(result.after["i.md"]) == "Tamil: [இயல்](b.md) text\r\nsecond [x](b.md)\r\n")
    }

    @Test func codeMermaidFrontMatterAndSpansAreNeverChanged() throws {
        let src = "---\nfrom: [x](a.md)\n---\n```mermaid\ngraph TD\nA[\"[n](a.md)\"]\n```\n`[c](a.md)` and [real](a.md)\n"
        let (_, out) = try run([LinkMove(from: "a.md", to: "z.md")], ["i.md": src, "a.md": ""])
        #expect(out["i.md"] == src.replacingOccurrences(of: "[real](a.md)", with: "[real](z.md)"))
    }

    @Test func aFolderMoveUpdatesEveryLinkIntoItAndLinksFromInsideItStayWhole() throws {
        let (_, out) = try run([LinkMove(from: "docs", to: "manual")], [
            "i.md": "[a](docs/a.md) [b](docs/sub/b.md#h) [c](/docs/c.md)\n",
            "docs/a.md": "[b](sub/b.md) [up](../i.md) [self](#x)\n",
            "docs/sub/b.md": "[a](../a.md)\n",
        ])
        #expect(out["i.md"] == "[a](manual/a.md) [b](manual/sub/b.md#h) [c](/manual/c.md)\n")
        // Links between files that move together, and links out of a folder that moves sideways, keep their text.
        #expect(out["docs/a.md"] == nil)
        #expect(out["docs/sub/b.md"] == nil)
    }

    @Test func aFolderMovedToAnotherDepthFixesTheLinksThatLeaveIt() throws {
        let (_, out) = try run([LinkMove(from: "docs", to: "x/manual")], [
            "i.md": "[a](docs/a.md)\n", "docs/a.md": "[b](sub/b.md) [up](../i.md)\n", "docs/sub/b.md": "[a](../a.md)\n",
        ])
        #expect(out["i.md"] == "[a](x/manual/a.md)\n")
        #expect(out["docs/a.md"] == "[b](sub/b.md) [up](../../i.md)\n")
        #expect(out["docs/sub/b.md"] == nil)
    }

    @Test func aMovedDocumentKeepsItsOwnRelativeLinksPointingAtTheSameFiles() throws {
        let (_, out) = try run([LinkMove(from: "a.md", to: "deep/er/a.md")], [
            "a.md": "[o](other.md) [i](img/p.png) [abs](/root.md) [web](https://x.org/a.md) [h](#top)\n",
            "other.md": "",
        ])
        #expect(out["a.md"] == "[o](../../other.md) [i](../../img/p.png) [abs](/root.md) [web](https://x.org/a.md) [h](#top)\n")
    }

    @Test func twoFilesSwappedDoNotConfuseTheirLinks() throws {
        let (_, out) = try run([LinkMove(from: "a.md", to: "b.md"), LinkMove(from: "b.md", to: "a.md")], [
            "i.md": "[a](a.md) [b](b.md)\n", "a.md": "", "b.md": "",
        ])
        #expect(out["i.md"] == "[a](b.md) [b](a.md)\n")
    }

    @Test func namesWithSpacesAndColonsAreWrittenSafely() throws {
        let (_, out) = try run([LinkMove(from: "a.md", to: "my notes/x (1).md"), LinkMove(from: "c.md", to: "d:e/c.md")], [
            "i.md": "[a](a.md) [c](c.md)\n", "a.md": "", "c.md": "",
        ])
        #expect(out["i.md"] == "[a](my%20notes/x%20%281%29.md) [c](d:e/c.md)\n".replacingOccurrences(of: "(d:e", with: "(./d:e"))
        // and every written link reads back to the new file
        for (dest, file) in [("my%20notes/x%20%281%29.md", "my notes/x (1).md"), ("./d:e/c.md", "d:e/c.md")] {
            #expect(LinkResolver.resolve(dest, from: "i.md") == .path(file, fragment: nil))
        }
    }

    @Test func caseOnlyRenameAndUnicodeFormsAreFound() throws {
        let nfd = "\u{0B95}\u{0BCA}.md"          // letters in one Unicode form
        let (_, out) = try run([LinkMove(from: "Readme.md", to: "README.md")], ["i.md": "[r](readme.md) [t](\(nfd))\n", "Readme.md": ""])
        #expect(out["i.md"] == "[r](README.md) [t](\(nfd))\n")
    }

    @Test func linksThatNeedNoChangeProduceNoEditAndOutsideAndExternalLinksAreLeftAlone() throws {
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: docs([
            "i.md": "[x](other.md) [e](https://a.md) [m](mailto:a@b.c) [o](../../outside.md) [empty]() [anchor](#a.md)\n",
        ]))
        #expect(plan.edits.isEmpty)
        #expect(plan.changedDocuments.isEmpty)
    }

    @Test func badMovesAreRefused() {
        for (moves, expected) in [
            ([LinkMove(from: "", to: "a.md")], LinkRewriteError.invalidPath("")),
            ([LinkMove(from: "a.md", to: "../x.md")], .invalidPath("../x.md")),
            ([LinkMove(from: "/a.md", to: "b.md")], .invalidPath("/a.md")),
            ([LinkMove(from: "a", to: "b"), LinkMove(from: "a/c.md", to: "d.md")], .overlappingMoves("a")),
            ([LinkMove(from: "a.md", to: "x.md"), LinkMove(from: "b.md", to: "x.md")], .collidingDestinations("x.md")),
        ] {
            #expect(throws: expected) { try LinkRewrite.plan(moves: moves, documents: [:]) }
        }
    }

    @Test func aDocumentThatChangedAfterThePlanStopsTheWholeApply() throws {
        let documents = docs(["i.md": "[a](a.md)\n", "j.md": "[a](a.md)\n", "a.md": ""])
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: documents)
        var changed = documents
        changed["j.md"] = Array("[a](a.md) edited\n[a](a.md)\n".utf8)
        #expect(throws: LinkRewriteError.documentChanged("j.md")) { try LinkRewrite.apply(plan, to: changed) }
        var gone = documents
        gone["i.md"] = nil
        #expect(throws: LinkRewriteError.documentChanged("i.md")) { try LinkRewrite.apply(plan, to: gone) }
    }

    @Test func undoRestoresTheExactOldBytesOnlyWhenNothingElseChanged() throws {
        let documents = docs(["i.md": "[a](a.md)\n", "a.md": "x"])
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: documents)
        let result = try LinkRewrite.apply(plan, to: documents)
        var now = documents
        for (k, v) in result.after { now[k] = v }
        let restored = try LinkRewrite.undo(result, current: now)
        #expect(restored["i.md"] == documents["i.md"])
        now["i.md"] = Array("[a](b.md) typed later\n".utf8)
        #expect(throws: LinkRewriteError.documentChanged("i.md")) { try LinkRewrite.undo(result, current: now) }
    }

    @Test func aDocumentOverTheLimitIsReportedNotChanged() throws {
        var big = Array("[a](a.md)\n".utf8)
        big += [UInt8](repeating: 0x20, count: LinkScanner.maxBytes)
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: ["big.md": big])
        #expect(plan.skippedDocuments == ["big.md"])
        #expect(plan.edits.isEmpty)
    }

    @Test func manyLinksAndManyDocumentsPlanInBoundedTime() throws {
        let line = "[a](a.md) "
        let body = String(repeating: line, count: 20_000)
        var d: [String: [UInt8]] = [:]
        for n in 0..<50 { d["d\(n).md"] = Array(body.utf8) }
        let start = ContinuousClock.now
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "z.md")], documents: d)
        #expect(plan.edits.count == 50 * 20_000)
        let result = try LinkRewrite.apply(plan, to: d)
        #expect(result.after.count == 50)
        #expect(ContinuousClock.now - start < .seconds(60))
    }
}
