// covers: AC-DOC-007 (partial: the mapper never claims bytes it cannot prove, so unknown constructs stay opaque)
import Foundation
import Testing
@testable import MarkdownParser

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

    // MARK: review fixes (Vignesh 1, 2, 3, 5; Yazhini 5, 7)

    @Test func validDeepLookingDocumentsAreNotRejected() throws {
        // Vignesh 3 / Yazhini 5: the depth early-out rejected these real depth-1/2 documents. The post-parse check is the only guard.
        let fenced = "```\n" + String(repeating: ">", count: 130) + "\n```\n"
        let thematic = String(repeating: "- ", count: 130) + "\n\ntext\n"
        let starThematic = String(repeating: "* ", count: 130) + "\n\ntext\n"
        let indented = "    " + String(repeating: "> ", count: 130) + "\n"
        for src in [fenced, thematic, starThematic, indented] {
            let r = try CmarkGFM.parse(src)
            #expect(r.maxDepth <= 2, "\(src.prefix(20).debugDescription)")
        }
        // really too deep is still rejected after the parse
        #expect(throws: ParseError.self) { try CmarkGFM.parse(String(repeating: "> ", count: 200) + "x\n") }
        #expect(throws: ParseError.self) { try CmarkGFM.parse(String(repeating: "1. ", count: 300) + "x\n") }
    }

    @Test func linkRefDefParagraphInlinesAreOpaque() throws {
        for src in ["[a]: /u\nfoo *b*\n", "> [a]: /u\n> foo *b*\n", "- [a]: /u\n  foo *b*\n"] {
            let m = try mapped(src, inlines: true)
            #expect(m.filter { $0.type == "text" || $0.type == "emph" }.allSatisfy { $0.span.start == nil }, "\(src.debugDescription)")
        }
        // a plain bracket paragraph is still mapped
        let ok = try mapped("[x](y) *e*\n", inlines: true)
        #expect(ok.first { $0.type == "emph" }?.span == .startOnly(start: 7, lineOnly: false))
    }

    @Test func escapedPipeCellsAndExtendedAutolinksAreOpaque() throws {
        let t = try mapped("| h | h |\n|---|---|\n| \\| \\| x *y* z | k |\n", inlines: true)
        let row = try #require(t.firstIndex { $0.type == "table_row" })
        #expect(t[(row + 1)...].allSatisfy { $0.span.start == nil })
        let a = try mapped("see www.x.com\n", inlines: true)
        #expect(a.first { $0.type == "link" }?.span == .opaque(.unexpectedStartByte))
        #expect(a.first { $0.type == "text" }?.span == .startOnly(start: 0, lineOnly: false))
    }

    @Test func textStartsAreProvenThroughTheLiteral() throws {
        // Escape, entity and multibyte at the start of text nodes
        let m = try mapped("\\*a\\* &amp; x *e*\n&#x41;b\n", inlines: true)
        let t = m.filter { $0.type == "text" }
        #expect(t.first?.span == .startOnly(start: 0, lineOnly: false))
        // a wrong start (spaces) must never pass: literal does not match the source there
        #expect(textLiteralMatches(Array("xyz".utf8), at: 0, Array("xyz".utf8)[...]))
        #expect(!textLiteralMatches(Array("xyz".utf8), at: 1, Array("xyz".utf8)[...]))
        #expect(!textLiteralMatches(Array("&bogusname; a".utf8), at: 0, Array("&bogusname; a".utf8)[...]))   // unknown named entity: unprovable
        #expect(textLiteralMatches(Array("&amp;x".utf8), at: 0, Array("&x".utf8)[...]))
        #expect(textLiteralMatches(Array("&#65;".utf8), at: 0, Array("A".utf8)[...]))
        #expect(textLiteralMatches([0, 0x61], at: 0, [0xEF, 0xBF, 0xBD, 0x61][...]))
        #expect(textLiteralMatches(Array("a & b".utf8), at: 0, Array("a & b".utf8)[...]))
    }

    @Test func codeSpanMapsToTheOpeningBacktickRun() throws {
        let m = try mapped("a `b` c\n", inlines: true)
        let code = try #require(m.first { $0.type == "code" })
        #expect(code.span == .startOnly(start: 2, lineOnly: false))
        let dbl = try mapped("x ``a`b`` y\n", inlines: true)
        #expect(dbl.first { $0.type == "code" }?.span == .startOnly(start: 2, lineOnly: false))
        // table cell with an escaped pipe: the old mapper accepted a code span at the wrong byte
        let tc = try mapped("| h |\n|---|\n| \\| x `c` y |\n", inlines: true)
        #expect(tc.first { $0.type == "code" }?.span.start == nil)
        // unit: the helper needs matching content and a backtick run before it
        #expect(codeSpanStart(Array("a `b` c".utf8), contentStart: 3, Array("b".utf8)[...]) == 2)
        #expect(codeSpanStart(Array("a `b` c".utf8), contentStart: 4, Array("b".utf8)[...]) == nil)
        #expect(codeSpanStart(Array("a  b".utf8), contentStart: 3, Array("b".utf8)[...]) == nil)
    }

    @Test func endCheckFailsClosed() throws {
        // cmark reports end 0:0 for an HTML block closed by a comment end: the end cannot be checked, so opaque (Vignesh 5)
        let m = try mapped("<!-- c -->\n\ntext\n")
        #expect(m[1].type == "html_block" && m[1].span == .opaque(.endDisagrees))
        // an empty tile has no last line
        let b = Array("# h\n".utf8)
        let doc = try CmarkGFM.parseMapped(b, tiles: [SourceTile(start: 0, end: 0, kind: "atxHeading")])
        #expect(doc.nodes[1].span == .opaque(.endDisagrees))
    }

    @Test func invalidTilesThrowInsteadOfTrapping() throws {
        let b = Array("# h\n".utf8)
        let bad: [[SourceTile]] = [
            [SourceTile(start: 0, end: -1, kind: "bom")],                       // negative end (Yazhini 7, PoC)
            [SourceTile(start: -1, end: 2, kind: "paragraph")],
            [SourceTile(start: 3, end: 2, kind: "paragraph")],                  // end before start
            [SourceTile(start: 0, end: 99, kind: "paragraph")],                 // past the file
            [SourceTile(start: 2, end: 4, kind: "paragraph"), SourceTile(start: 0, end: 2, kind: "paragraph")],   // unsorted
            [SourceTile(start: 0, end: 3, kind: "paragraph"), SourceTile(start: 2, end: 4, kind: "paragraph")],   // overlap
            [SourceTile(start: 0, end: 2, kind: "list", children: [SourceTile(start: 1, end: 3, kind: "listItem")])],   // child outside parent
        ]
        for t in bad { #expect(throws: PositionMapError.self) { try CmarkGFM.parseMapped(b, tiles: t) } }
        _ = try CmarkGFM.parseMapped(b, tiles: tilesOf(b))
    }

    @Test func scannerTilesAreAlwaysValid() throws {
        for src in ["- a\n\n\n- b\n", "```\nabc\n\n\n", "---\nt: 1\n---\n# h\n", "a\r\rb", "> a\n\n- b\n  - c\n"] {
            let b = Array(src.utf8)
            try CmarkGFM.validateTiles(tilesOf(b), byteCount: b.count)
        }
    }
}
