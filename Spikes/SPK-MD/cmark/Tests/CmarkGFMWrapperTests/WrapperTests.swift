import Foundation
import Testing
import SPKMD
@testable import CmarkGFMWrapper

@Suite struct WrapperTests {
    @Test func startPositionsOfBlocks() throws {
        let r = try CmarkGFM.parse("# Title\n\nPara one.\n\n- a\n- b\n")
        let types = r.nodes.map(\.type)
        #expect(types.first == "document")
        let heading = try #require(r.nodes.first { $0.type == "heading" })
        #expect(heading.startLine == 1 && heading.startColumn == 1)
        let para = try #require(r.nodes.first { $0.type == "paragraph" })
        #expect(para.startLine == 3)
        let list = try #require(r.nodes.first { $0.type == "list" })
        #expect(list.startLine == 5)
    }

    @Test func gfmExtensionsAreActive() throws {
        let src = "| a | b |\n|---|---|\n| 1 | 2 |\n\n~~gone~~ and www.example.com\n\n- [x] done\n"
        let r = try CmarkGFM.parse(src, includeInlines: true)
        let types = Set(r.nodes.map(\.type))
        #expect(types.contains("table"))
        #expect(types.contains("strikethrough"))
        #expect(types.contains("link"))
        #expect(types.contains("tasklist") || types.contains("item"))
    }

    @Test func footnotesAreParsed() throws {
        let r = try CmarkGFM.parse("Text[^1].\n\n[^1]: Note.\n", includeInlines: true)
        #expect(r.nodes.contains { $0.type == "footnote_definition" })
    }

    @Test func rejectsInputOverTwoMiB() {
        let big = [UInt8](repeating: 0x61, count: CmarkGFM.maxInputBytes + 1)
        #expect(throws: ParseError.inputTooLarge(big.count)) { try CmarkGFM.parse(big) }
    }

    @Test func acceptsExactlyTwoMiB() throws {
        let ok = [UInt8](repeating: 0x61, count: CmarkGFM.maxInputBytes)
        let r = try CmarkGFM.parse(ok)
        #expect(r.nodes.contains { $0.type == "paragraph" })
    }

    @Test func rejectsDeepNesting() {
        let deep = String(repeating: "> ", count: 200) + "x\n"
        #expect(throws: (any Error).self) { try CmarkGFM.parse(deep) }
    }

    @Test func depth128IsAccepted() throws {
        let src = String(repeating: "> ", count: 100) + "x\n"
        let r = try CmarkGFM.parse(src)
        #expect(r.maxDepth >= 100)
    }

    @Test func emptyAndInvalidUtf8DoNotCrash() throws {
        _ = try CmarkGFM.parse([UInt8]())
        _ = try CmarkGFM.parse([0xff, 0xfe, 0x00, 0x41, 0x0a, 0xc3])
    }

    @Test func concurrentParsesAndRegistration() async throws {
        await withTaskGroup(of: Int.self) { g in
            for i in 0..<16 {
                g.addTask {
                    CmarkGFM.ensureRegistered()
                    let r = try? CmarkGFM.parse("# h\(i)\n\n| a |\n|---|\n| \(i) |\n", includeInlines: true)
                    return r?.totalNodeCount ?? -1
                }
            }
            var counts = Set<Int>()
            for await c in g { counts.insert(c) }
            #expect(counts.count == 1 && !counts.contains(-1))
        }
    }

    @Test func preflightFlagsUnsafeBytes() {
        #expect(CmarkGFM.preflight(Array("plain\n".utf8)).isEmpty)
        #expect(CmarkGFM.preflight([0x61, 0x00]).contains(.containsNul))
        #expect(CmarkGFM.preflight([0xFF, 0x61]).contains(.invalidUTF8))
        #expect(CmarkGFM.preflight([0xEF, 0xBB, 0xBF, 0x61]).contains(.hasBOM))
        #expect(CmarkGFM.preflight(Array("a\rb".utf8)).contains(.hasLoneCR))
        #expect(!CmarkGFM.preflight(Array("a\r\nb".utf8)).contains(.hasLoneCR))
    }

    @Test func nulShiftsColumnsSoPreflightMustReject() throws {
        // Measured upstream behaviour: NUL becomes U+FFFD (3 bytes) before parsing.
        let r = try CmarkGFM.parse([0x00] + Array("*a*\n".utf8), includeInlines: true)
        let emph = try #require(r.nodes.first { $0.type == "emph" })
        #expect(emph.startColumn == 4)  // original byte column is 2
    }

    @Test func tableAfterParagraphHasZeroPositionNode() throws {
        // Measured upstream quirk; the wrapper must treat startLine 0 as "opaque span".
        let r = try CmarkGFM.parse("para\n| a | b |\n|---|---|\n| 1 | 2 |\n")
        #expect(r.nodes.contains { $0.startLine == 0 })
    }

    @Test func concurrentParsesGiveSameInlineNodes() async {
        // Regression: without the parse lock, upstream global tables made inline nodes vanish.
        let src = "~~gone~~ and www.example.com and *e*\n"
        let expected = try? CmarkGFM.parse(src, includeInlines: true).nodes
        let bad = await withTaskGroup(of: Bool.self) { g in
            for _ in 0..<64 { g.addTask { (try? CmarkGFM.parse(src, includeInlines: true).nodes) == expected } }
            var bad = 0
            for await ok in g where !ok { bad += 1 }
            return bad
        }
        #expect(bad == 0)
        #expect(expected?.contains { $0.type == "strikethrough" } == true)
    }

    @Test func fuzzFixtureInlineNegativeColumnIsKnown() throws {
        // Found by the fuzz loop (seed 20261206, iteration 11851): upstream reports a link at column -1.
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/inline-negative-column.md")
        let bytes = [UInt8](try Data(contentsOf: url))
        let r = try CmarkGFM.parse(bytes, includeInlines: true)
        #expect(r.nodes.contains { $0.startColumn < 0 })  // if this ever fails, upstream fixed it: update VENDOR.md
        #expect(r.nodes.filter { $0.type == "heading" || $0.type == "paragraph" }.allSatisfy { $0.startColumn >= 0 })
    }
}

// MARK: - Full position wrapper (DR-K8-PARSER-002 item 2)

private func tilesOf(_ b: [UInt8]) -> [SourceTile] {
    func conv(_ s: Span) -> SourceTile { SourceTile(start: s.start, end: s.end, kind: s.kind.rawValue, children: s.children.map(conv)) }
    return SourceDocument(bytes: b).blocks.map(conv)
}
private func mapped(_ s: String, inlines: Bool = false) throws -> [MappedNode] { try mapped(Array(s.utf8), inlines: inlines) }
private func mapped(_ b: [UInt8], inlines: Bool = false) throws -> [MappedNode] {
    try CmarkGFM.parseMapped(b, tiles: tilesOf(b), includeInlines: inlines).nodes
}

@Suite struct MapperTests {
    @Test func lineTableTreatsCrLfAndCrlfLikeCmark() {
        // "a\r\nb\rc\n\nd": lines start at 0, 3, 5, 7, 8 (CRLF is one ending, a lone CR is an ending, a final terminator opens no line)
        #expect(LineTable(Array("a\r\nb\rc\n\nd".utf8)[...]).starts == [0, 3, 5, 7, 8])
        #expect(LineTable(Array("a\n".utf8)[...]).starts == [0])
        #expect(LineTable(Array("a\r".utf8)[...]).starts == [0])
        #expect(LineTable(Array("\r\r\n".utf8)[...]).starts == [0, 1])
        #expect(LineTable([UInt8]()[...]).starts == [])
        // NUL does not end a line
        #expect(LineTable([0x61, 0, 0x62, 0x0A, 0x63][...]).starts == [0, 4])
    }

    @Test func lineTableAgreesWithCmarkLineCount() throws {
        // cmark itself decides how many lines there are: its last block must not start past our table.
        for src in ["a\r\rb", "a\r\n\r\nb", "a\n\r\nb\r", "- a\r- b\r\r# h\r"] {
            let b = Array(src.utf8)
            let table = LineTable(b[...])
            let r = try CmarkGFM.parse(b)
            #expect(r.nodes.allSatisfy { $0.startLine <= table.lineCount }, "\(src.debugDescription)")
        }
    }

    @Test func nulShiftIsUndone() throws {
        // two NULs before the emphasis: cmark column is 10, the source byte offset is 5
        let b: [UInt8] = [0x61, 0, 0x62, 0, 0x20, 0x2A, 0x63, 0x2A, 0x0A]
        let raw = try CmarkGFM.parse(b, includeInlines: true)
        #expect(try #require(raw.nodes.first { $0.type == "emph" }).startColumn == 10)
        let m = try mapped(b, inlines: true)
        #expect(try #require(m.first { $0.type == "emph" }).span == .startOnly(start: 5, lineOnly: false))
        // a column that points into the middle of a replacement is not mappable
        let t = LineTable(b[...])
        #expect(t.resolve(line: 1, column: 3) == .insideNul)
        #expect(t.resolve(line: 1, column: 2) == .offset(1))   // the node starts at the NUL byte itself
        #expect(t.resolve(line: 1, column: 5) == .offset(2))
        #expect(t.resolve(line: 2, column: 1) == .outOfRange)
        #expect(t.resolve(line: 1, column: 0) == .outOfRange)
    }

    @Test func topLevelBlocksGetExactSpansFromTiling() throws {
        let src = "# h\n\npara\nmore\n\n```\nx\n```\n"
        let m = try mapped(src)
        #expect(m.map(\.type) == ["document", "heading", "paragraph", "code_block"])
        #expect(m[1].span == .exact(start: 0, end: 4))
        #expect(m[2].span == .exact(start: 5, end: 15))
        #expect(m[3].span == .exact(start: 16, end: 26))
    }

    @Test func columnZeroEndsAreNormalised() throws {
        // cmark ends a thematic break at 2:0 ("after line 1"); the span must still be exact
        let m = try mapped("---\n\ntext\n")
        #expect(m[1].type == "thematic_break")
        #expect(m[1].span == .exact(start: 0, end: 4))
    }

    @Test func bomAndFrontMatterAreSkippedForCmark() throws {
        let b: [UInt8] = [0xEF, 0xBB, 0xBF] + Array("---\nt: 1\n---\n# h\n".utf8)
        let doc = try CmarkGFM.parseMapped(b, tiles: tilesOf(b))
        #expect(doc.bodyOffset == 16)
        #expect(doc.nodes.map(\.type) == ["document", "heading"])
        #expect(doc.nodes[1].span == .exact(start: 16, end: 20))
    }

    @Test func zeroPositionNodesAreOpaqueWithTheirSubtree() throws {
        let m = try mapped("para\n| a | b |\n|---|---|\n| 1 | 2 |\n")
        #expect(m[1].span == .opaque(.noPosition))
        // the table that cmark reports at the paragraph start does not match the tiling span: opaque as well
        #expect(m.dropFirst().allSatisfy { if case .opaque = $0.span { return true } else { return false } })
    }

    @Test func tilingKindMismatchIsOpaque() throws {
        // Lie to the mapper: say the heading is a table tile.
        let b = Array("# h\n".utf8)
        let doc = try CmarkGFM.parseMapped(b, tiles: [SourceTile(start: 0, end: 4, kind: "table")])
        #expect(doc.nodes[1].span == .opaque(.tileKindMismatch))
        let none = try CmarkGFM.parseMapped(b, tiles: [])
        #expect(none.nodes[1].span == .opaque(.noTile))
        let wrongEnd = try CmarkGFM.parseMapped(Array("a\nb\n".utf8), tiles: [SourceTile(start: 0, end: 2, kind: "paragraph")])
        #expect(wrongEnd.nodes[1].span == .opaque(.endDisagrees))
    }

    @Test func indentedCodeAndFootnoteUseTheLineStartWhenNested() throws {
        let m = try mapped("- a\n\n  ```\n  code\n  ```\n")
        let code = try #require(m.first { $0.type == "code_block" })
        #expect(code.span == .startOnly(start: 5, lineOnly: true))
        let tab = try mapped("\tcode\n")
        #expect(tab[1].span == .exact(start: 0, end: 6))
    }

    @Test func inlinesAfterALineBreakAreNotTrusted() throws {
        let m = try mapped("a\\\nb *c*\n", inlines: true)
        #expect(m.map(\.type) == ["document", "paragraph", "text", "linebreak", "text", "emph", "text"])
        #expect(m[2].span == .startOnly(start: 0, lineOnly: false))
        #expect(m[3].span == .opaque(.noPosition))
        #expect(m[4].span == .opaque(.inlineAfterLineBreak))
        #expect(m[5].span == .opaque(.inlineAfterLineBreak))
        #expect(m[6].span == .opaque(.ancestorOpaque))
        // lazy continuation line: cmark reports column 3 for text on a line that has no indentation
        let lazy = try mapped("- a\nb *c*\n", inlines: true)
        #expect(lazy.contains { $0.span == .opaque(.inlineAfterLineBreak) })
    }

    @Test func listItemsUseTilingChildren() throws {
        let m = try mapped("- a\n\n- b\n")
        let items = m.filter { $0.type == "item" }
        #expect(items.map(\.span) == [.exact(start: 0, end: 4), .exact(start: 5, end: 9)])  // blank line between items is not part of item 1
    }

    @Test func mappingIsDeterministicAndOrderedInsideBlocks() throws {
        let src = String(repeating: "- a *b* [c](d)\n  - e\n\n> q\n\n| a |\n|---|\n| 1 |\n\n", count: 20)
        let a = try mapped(src, inlines: true), b = try mapped(src, inlines: true)
        #expect(a == b)
        for n in a { if case .exact(let s, let e) = n.span { #expect(0 <= s && s <= e && e <= src.utf8.count) } }
    }

    @Test func denseInputKeepsAllNodesWithoutReparse() throws {
        // Regression for the double parse: the old shim API needed a capacity guess and re-parsed above bytes/4 nodes.
        let src = String(repeating: "- a\n", count: 5000)
        let r = try CmarkGFM.parse(src)
        #expect(r.totalNodeCount == r.nodes.count)
        #expect(r.nodes.count > 5000 * 2)
    }
}
