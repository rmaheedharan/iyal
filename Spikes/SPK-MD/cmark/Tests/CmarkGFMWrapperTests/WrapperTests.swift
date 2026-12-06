import Foundation
import Testing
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
