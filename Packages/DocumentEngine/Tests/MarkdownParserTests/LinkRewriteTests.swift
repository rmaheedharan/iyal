// covers: AC-WORK-007
// Link rewrite plan, apply and undo when files move (FR-DOC-008; UXC-FILEOPS-01 Q3, owner decision 2026-12-27).
import Foundation
import Testing
@testable import MarkdownParser

/// Time that the calling thread spent working. The test thread does all the work itself, so this does not grow when
/// other tests share the machine (a loaded runner), and a real slowdown of the code still shows.
private func threadCPUTime() -> Duration {
    var t = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
    return .seconds(Int64(t.tv_sec)) + .nanoseconds(Int64(t.tv_nsec))
}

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
            ([LinkMove(from: "a", to: "b"), LinkMove(from: "a/c.md", to: "d.md")], .overlappingMoves("a/c.md")),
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

    @Test func tooManyEditsAreRefusedWithAClearError() throws {
        let body = String(repeating: "[a](a.md) ", count: 20_000)
        var d: [String: [UInt8]] = [:]
        for n in 0..<50 { d["d\(n).md"] = Array(body.utf8) }
        let start = ContinuousClock.now
        #expect(throws: LinkRewriteError.tooManyEdits(LinkRewrite.maxEdits)) { try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "z.md")], documents: d) }
        #expect(ContinuousClock.now - start < .seconds(30))
    }

    @Test func aFiveMegabyteDocumentWithManyLinksIsPlannedAndAppliedInAFewSeconds() throws {
        // 90,000 links of 10 bytes, padded to just under 5 MB.
        var text = String(repeating: "[a](a.md) ", count: 90_000)
        text += String(repeating: "x", count: LinkScanner.maxBytes - text.utf8.count - 10)
        let documents = ["big.md": Array(text.utf8)]
        let start = threadCPUTime()
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "z.md")], documents: documents)
        let result = try LinkRewrite.apply(plan, to: documents)
        #expect(plan.editCount == 90_000)
        #expect(result.after["big.md"]?.count == documents["big.md"]!.count)
        #expect(threadCPUTime() - start < .seconds(10))
    }

    @Test func tooManyMovesAreRefused() {
        let moves = (0...LinkRewrite.maxMoves).map { LinkMove(from: "f\($0).md", to: "g\($0).md") }
        #expect(throws: LinkRewriteError.tooManyMoves(LinkRewrite.maxMoves)) { try LinkRewrite.plan(moves: moves, documents: [:]) }
    }

    @Test func manyMovesAreIndexedAndPlannedFast() throws {
        let moves = (0..<LinkRewrite.maxMoves).map { LinkMove(from: "old/f\($0).md", to: "new/f\($0).md") }
        let body = (0..<5000).map { "[x](old/f\($0 % 1000).md) " }.joined()
        let start = ContinuousClock.now
        let plan = try LinkRewrite.plan(moves: moves, documents: ["i.md": Array(body.utf8)])
        #expect(plan.editCount == 5000)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func backslashEscapedNamesAreReadAndTheEscapeIsGone() throws {
        let (_, out) = try run([LinkMove(from: "my_file.md", to: "other.md")], ["i.md": "[a](my\\_file.md)\n", "my_file.md": ""])
        #expect(out["i.md"] == "[a](other.md)\n")
    }

    @Test func aBackslashBeforeAHashIsListedAndNotChanged() throws {
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: docs(["i.md": "[a](a.md\\#x)\n"]))
        #expect(plan.edits.isEmpty)
        #expect(plan.notChanged.map(\.reason) == [.oddEscape])
    }

    @Test func linksOnIndentedLinesAreListedAndNotChanged() throws {
        let src = "text\n\n    [code](a.md)\n\n\t[tab](a.md)\n\n[real](a.md)\n"
        let (plan, out) = try run([LinkMove(from: "a.md", to: "b.md")], ["i.md": src, "a.md": ""])
        #expect(out["i.md"] == "text\n\n    [code](a.md)\n\n\t[tab](a.md)\n\n[real](b.md)\n")
        #expect(plan.notChanged.map(\.reason) == [.indentedLine, .indentedLine])
        #expect(plan.notChanged.map(\.line) == [3, 5])
        #expect(plan.notChangedCount == 2)
    }

    @Test func htmlLinksAreCountedAsNotChecked() throws {
        let src = "<a href=\"a.md\">x</a> <img src=\"a.md\"> [ok](a.md)\n```\n<a href=\"a.md\">\n```\n"
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: docs(["i.md": src]))
        #expect(plan.unseenLinkCount == 2)
        #expect(plan.editCount == 1)
    }

    @Test func aTrailingSlashOfAFolderLinkStaysAndAPipeIsEncoded() throws {
        let (_, out) = try run([LinkMove(from: "docs", to: "m|n")], ["i.md": "[d](docs/) [e](docs/a.md)\n", "docs/a.md": ""])
        #expect(out["i.md"] == "[d](m%7Cn/) [e](m%7Cn/a.md)\n")
    }

    @Test func destinationBytesAreKeptExactlyEvenWhenNotValidUtf8() throws {
        // A Latin-1 byte (0xE9) in the part after the hash must come out byte for byte.
        var bytes = Array("[a](a.md#caf".utf8)
        bytes += [0xE9]
        bytes += Array(") end\n".utf8)
        let documents: [String: [UInt8]] = ["i.md": bytes]
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: documents)
        let result = try LinkRewrite.apply(plan, to: documents)
        var expected = Array("[a](b.md#caf".utf8)
        expected += [0xE9]
        expected += Array(") end\n".utf8)
        #expect(result.after["i.md"] == expected)
        #expect(plan.edits.first?.oldBytes == Array("a.md#caf".utf8) + [0xE9])
    }

    @Test func documentsWithoutEditsAreNotFingerprintedAndExternalLinksStayUntouched() throws {
        let documents = docs(["i.md": "[a](a.md)\n", "plain.md": "no links\n", "web.md": "[w](https://a.md/x)\n"])
        let plan = try LinkRewrite.plan(moves: [LinkMove(from: "a.md", to: "b.md")], documents: documents)
        #expect(plan.changedDocuments == ["i.md"])
        #expect(plan.fingerprints.keys.sorted() == ["i.md"])
        var later = documents
        later["plain.md"] = Array("changed after the plan\n".utf8)
        #expect(throws: Never.self) { try LinkRewrite.apply(plan, to: later) }
    }

    @Test func nestedListItemsAndContentsListsAreChangedButIndentedTextIsNot() throws {
        let src = "- top\n    - [nested](a.md)\n        1. [deeper](a.md)\n\n    [code](a.md)\n"
        let (plan, out) = try run([LinkMove(from: "a.md", to: "b.md")], ["i.md": src, "a.md": ""])
        #expect(out["i.md"] == "- top\n    - [nested](b.md)\n        1. [deeper](b.md)\n\n    [code](a.md)\n")
        #expect(plan.notChanged.map(\.line) == [5])
    }

    @Test func ampersandsAndInvisibleCharactersInNamesAreEncodedButTamilJoinersStay() throws {
        let tamil = "\u{0B95}\u{0BCD}\u{200D}\u{0BB7}"
        let (_, out) = try run([LinkMove(from: "a.md", to: "x&y\u{202E}z\u{200B}.md"), LinkMove(from: "c.md", to: "\(tamil).md")],
                               ["i.md": "[a](a.md) [c](c.md)\n", "a.md": "", "c.md": ""])
        #expect(out["i.md"] == "[a](x%26y%E2%80%AEz%E2%80%8B.md) [c](\(tamil).md)\n")
        #expect(LinkResolver.resolve("x%26y%E2%80%AEz%E2%80%8B.md", from: "i.md") == .path("x&y\u{202E}z\u{200B}.md", fragment: nil))
    }

    @Test func aPlanCanBeCancelledAndTooMuchDataIsRefused() throws {
        let documents = docs(["a.md": "[x](t.md)\n", "b.md": "[x](t.md)\n"])
        #expect(throws: LinkRewriteError.cancelled) { try LinkRewrite.plan(moves: [LinkMove(from: "t.md", to: "u.md")], documents: documents, isCancelled: { true }) }
        var calls = 0
        #expect(throws: LinkRewriteError.cancelled) {
            try LinkRewrite.plan(moves: [LinkMove(from: "t.md", to: "u.md")], documents: documents, isCancelled: { calls += 1; return calls > 1 })
        }
        #expect(LinkRewrite.maxTotalBytes >= LinkScanner.maxBytes)
    }

    @Test func manyDistinctLinksInOneBigDocumentScaleInStraightLines() throws {
        // Distinct names, so nothing is reused: twice the links must take about twice the time, not four times.
        func run(_ n: Int) throws -> Duration {
            let body = (0..<n).map { "[a](f\($0).md) " }.joined()
            let moves = [LinkMove(from: "f0.md", to: "g0.md")]
            let documents = ["i.md": Array(body.utf8)]
            let start = threadCPUTime()
            let plan = try LinkRewrite.plan(moves: moves, documents: documents)
            _ = try LinkRewrite.apply(plan, to: documents)
            return threadCPUTime() - start
        }
        _ = try run(2_000)
        let small = try run(20_000), large = try run(40_000)
        #expect(large < small * 3 + .milliseconds(200), "20,000 links took \(small), 40,000 took \(large)")
    }
}
