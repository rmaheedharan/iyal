import Foundation
import Testing
@testable import SPKMD

let fixtureDir: String = {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures").path
}()

func loadFixtures() -> [(name: String, bytes: [UInt8])] {
    let names = ((try? FileManager.default.contentsOfDirectory(atPath: fixtureDir)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
    return names.map { ($0, [UInt8](FileManager.default.contents(atPath: fixtureDir + "/" + $0) ?? Data())) }
}

func b(_ s: String) -> [UInt8] { Array(s.utf8) }
func kinds(_ d: SourceDocument) -> [BlockKind] { d.blocks.map(\.kind) }

@Suite struct Invariants {
    @Test func fixturesExist() { #expect(loadFixtures().count >= 30) }

    @Test func inv1_noopIdentity() {
        var n = 0
        for f in loadFixtures() {
            let d = SourceDocument(bytes: f.bytes)
            #expect(d.serialize() == f.bytes, "INV-1 \(f.name)")
            n += 1
        }
        print("INV-1 fixtures checked: \(n)")
    }

    @Test func inv2_tiling() {
        for f in loadFixtures() {
            let d = SourceDocument(bytes: f.bytes)
            #expect(tilingViolation(d) == nil, "INV-2 \(f.name): \(tilingViolation(d) ?? "")")
        }
    }

    @Test func constructCoverage() {
        var seen = Set<BlockKind>()
        for f in loadFixtures() { for blk in SourceDocument(bytes: f.bytes).blocks { seen.insert(blk.kind) } }
        let missing = Set(BlockKind.allCases).subtracting(seen).subtracting([.listItem]) // items are children
        #expect(missing.isEmpty, "block kinds never produced by fixtures: \(missing)")
    }

    @Test func blockKindsOnKnownInputs() {
        #expect(kinds(SourceDocument(bytes: b("# H\n\ntext\n"))) == [.atxHeading, .blank, .paragraph])
        #expect(kinds(SourceDocument(bytes: b("T\n===\n"))) == [.setextHeading])
        #expect(kinds(SourceDocument(bytes: b("a\n\n---\n"))) == [.paragraph, .blank, .thematicBreak])
        #expect(kinds(SourceDocument(bytes: b("```\nx\n"))) == [.fencedCode])
        #expect(kinds(SourceDocument(bytes: b("---\na: 1\n---\nx\n"))) == [.frontMatter, .paragraph])
        #expect(kinds(SourceDocument(bytes: [0xEF, 0xBB, 0xBF] + b("x"))) == [.bom, .paragraph])
        #expect(kinds(SourceDocument(bytes: b("| a |\n|---|\n| 1 |\n"))) == [.table])
        #expect(kinds(SourceDocument(bytes: b("<div>\nx\n\ny\n"))) == [.htmlBlock, .blank, .paragraph])
        let l = SourceDocument(bytes: b("- a\n  b\n- c\n\n- d\n"))
        #expect(kinds(l) == [.list]); #expect(l.blocks[0].children.count == 3)
    }

    // Edit matrix over paragraph, setext/ATX heading, block quote, list, table blocks.
    // NOTE (review M0-08c): INV-3 and INV-6 below are TAUTOLOGICAL here because `replacing`
    // is prefix+new+suffix and the inverse is another splice. They only sanity-check the
    // harness. They become real tests when an emitter exists (SPK-MD-03). INV-5 is the real check.
    @Test func inv3_inv5_inv6_editMatrix() {
        var edits = 0, inv3 = 0, inv5 = 0, inv6 = 0, utf8ok = 0, inv5Failures = [String]()
        var perKind = [BlockKind: Int]()
        let kindsUnderTest: Set<BlockKind> = [.paragraph, .atxHeading, .setextHeading, .blockQuote, .list, .table]
        for f in loadFixtures() {
            let doc = SourceDocument(bytes: f.bytes)
            let validUTF8 = String(validating: f.bytes, as: UTF8.self) != nil
            for (bi, blk) in doc.blocks.enumerated() where kindsUnderTest.contains(blk.kind) {
                var e = blk.start
                while e < blk.end, f.bytes[e] != 0x0A, f.bytes[e] != 0x0D { e += 1 }
                // content start: skip indent, then marker characters, then spaces
                var cs = blk.start
                while cs < e, [0x20, 0x09, 0x23, 0x3E, 0x2D, 0x2A, 0x2B, 0x7C, 0x2E, 0x29].contains(f.bytes[cs]) || (f.bytes[cs] >= 0x30 && f.bytes[cs] <= 0x39 && blk.kind == .list) { cs += 1 }
                while cs < e, f.bytes[cs] & 0xC0 == 0x80 { cs += 1 }
                guard cs < e else { continue }
                var cases: [(String, Range<Int>, [UInt8])] = []
                var p = cs + (e - cs) / 2
                while p < e, f.bytes[p] & 0xC0 == 0x80 { p += 1 }
                if p > cs && p < e {
                    cases.append(("insert", p..<p, b("x")))
                    var q = p + 1
                    while q < e, f.bytes[q] & 0xC0 == 0x80 { q += 1 }
                    cases.append(("delete", p..<q, []))
                }
                cases.append(("replace-content", cs..<e, b("edited")))
                for (name, r, repl) in cases {
                    let nd = doc.replacing(r, with: repl)
                    let rep = reparseReport(old: doc, blockIndex: bi, range: r, new: repl, result: nd)
                    edits += 1; perKind[blk.kind, default: 0] += 1
                    if rep.outsideBytesIdentical { inv3 += 1 }
                    if rep.stable { inv5 += 1 } else { inv5Failures.append("\(f.name)#\(bi)(\(blk.kind.rawValue)) \(name)") }
                    let inv = nd.replacing(r.lowerBound..<(r.lowerBound + repl.count), with: Array(f.bytes[r]))
                    if inv.bytes == f.bytes { inv6 += 1 }
                    if !validUTF8 || String(validating: nd.bytes, as: UTF8.self) != nil { utf8ok += 1 }
                }
            }
        }
        print("EDIT MATRIX: edits=\(edits) perKind=\(perKind.map { "\($0.key.rawValue)=\($0.value)" }.sorted()) INV-3(tautological) pass=\(inv3) INV-5 pass=\(inv5) INV-6(tautological) pass=\(inv6) validUTF8-after=\(utf8ok)")
        print("INV-5 failures: \(inv5Failures)")
        #expect(edits > 100)
        #expect(inv3 == edits)
        #expect(inv6 == edits)
        #expect(utf8ok == edits)
        // INV-5 failures are real VG-09 hits, reported not hidden. Documented set below.
        let known: Set<String> = ["14-malformed-fences3.md#2(paragraph) delete"]
        #expect(Set(inv5Failures).isSubset(of: known), "unexpected INV-5 failures: \(inv5Failures)")
    }

    // Reviewer probe (Vignesh, M0-08c): renaming a link reference definition changes the
    // meaning of ANOTHER paragraph, yet the byte/kind/hash check says "stable".
    // KNOWN GAP: INV-5 must also compare the reference-definition and footnote-label table,
    // and the production gate must run on the production parser. Expected to FAIL today.
    @Test func inv5_referenceLabelGap_knownIssue() {
        let d = SourceDocument(bytes: b("[a]: /x\n\nSee [a].\n"))
        let r = d.blocks[0].range
        let nd = d.replacing(r, with: b("[b]: /x\n"))
        let rep = reparseReport(old: d, blockIndex: 0, range: r, new: b("[b]: /x\n"), result: nd)
        withKnownIssue("INV-5 gate does not yet cover the reference/footnote label table") {
            #expect(!rep.stable, "definition renamed; the paragraph 'See [a].' lost its link target")
        }
    }

    // N-3: INV-5 must see item structure changes inside an edited list.
    @Test func inv5_listItemChildrenCompared() {
        let d = SourceDocument(bytes: b("- a\n- b\n- c\n"))
        #expect(d.blocks.count == 1 && d.blocks[0].children.count == 3)
        // Edit inside item 1 only (text): all other items stable.
        let item1 = d.blocks[0].children[1]
        let r = (item1.start + 2)..<(item1.start + 3)
        let ok = d.replacing(r, with: b("B"))
        #expect(reparseReport(old: d, blockIndex: 0, range: r, new: b("B"), result: ok).stable)
        // Edit splits item 1 into two items: prefix and suffix items still stable.
        let split = d.replacing(r, with: b("b\n- x"))
        let rs = reparseReport(old: d, blockIndex: 0, range: r, new: b("b\n- x"), result: split)
        #expect(split.blocks[0].children.count == 4)
        #expect(rs.editedBlockChildrenStable)
        // Hazard: replacing the item-1 marker region with something that changes item 0 (an
        // indented continuation swallowed into item 0) must be flagged.
        let rangeH = item1.start..<(item1.start + 2)
        let hz = d.replacing(rangeH, with: b("  "))
        let rh = reparseReport(old: d, blockIndex: 0, range: rangeH, new: b("  "), result: hz)
        #expect(!rh.editedBlockChildrenStable, "item 0 absorbed the edited line; item structure changed")
    }

    // VG-09: edits whose re-parse changes neighbours MUST be detected by the INV-5 check.
    @Test func vg09_hazardsAreDetected() {
        struct Case { let name: String; let src: String; let block: Int; let repl: String }
        let cases: [Case] = [
            Case(name: "heading->paragraph merges with next line", src: "# H\nText\n", block: 0, repl: "Alpha\n"),
            Case(name: "paragraph becomes setext underline for previous", src: "Para\n\nnext\n", block: 1, repl: "---\n"),
            Case(name: "typed <!-- swallows rest", src: "a\n\nb\n\n# c\n", block: 2, repl: "<!--\n"),
            Case(name: "typed fence swallows rest", src: "a\n\nb\n\n# c\n", block: 2, repl: "```\n"),
            Case(name: "deleting blank merges paragraphs", src: "one\n\ntwo\n", block: 1, repl: ""),
            Case(name: "paragraph becomes list marker joins list", src: "- a\n\nb\n", block: 2, repl: "- b\n"),
        ]
        var detected = 0
        for c in cases {
            let d = SourceDocument(bytes: b(c.src))
            let r = d.blocks[c.block].range
            let nd = d.replacing(r, with: b(c.repl))
            let rep = reparseReport(old: d, blockIndex: c.block, range: r, new: b(c.repl), result: nd)
            #expect(rep.outsideBytesIdentical, "INV-3 holds even for hazards: \(c.name)")  // bytes still local
            #expect(!rep.stable || !rep.editedKindUnchanged || !rep.blockCountExpected, "hazard not detected: \(c.name)")
            if !(rep.stable && rep.editedKindUnchanged && rep.blockCountExpected) { detected += 1 }
        }
        print("VG-09 hazards detected: \(detected)/\(cases.count)")
    }

    @Test func fuzz_inv1_inv2() {
        let corpus = loadFixtures().map(\.bytes).filter { $0.count < 100_000 }
        var rng = SeededRNG(seed: 20261206)
        let iterations = 20_000
        var failures = 0
        let clock = ContinuousClock()
        let t = clock.measure {
            for it in 0..<iterations {
                let input = it % 2 == 0 ? Gen.document(rng: &rng, fragmentCount: Int(rng.next() % 40 + 1))
                    : Gen.mutate(corpus[Int(rng.next() % UInt64(corpus.count))], rng: &rng)
                let d = SourceDocument(bytes: input)
                if d.serialize() != input || tilingViolation(d) != nil { failures += 1 }
            }
        }
        print("FUZZ(test) seed=20261206 iterations=\(iterations) failures=\(failures) elapsed=\(t)")
        #expect(failures == 0)
    }

    @Test func fuzz_editsKeepLocality() {
        var rng = SeededRNG(seed: 7)
        var checked = 0, unstable = 0
        for _ in 0..<3000 {
            let input = Gen.document(rng: &rng, fragmentCount: Int(rng.next() % 30 + 2))
            let d = SourceDocument(bytes: input)
            let bi = Int(rng.next() % UInt64(d.blocks.count))
            let r = d.blocks[bi].range
            let repl = Array(input[r].prefix(Int(rng.next() % 5)))
            let nd = d.replacing(r, with: repl)
            let rep = reparseReport(old: d, blockIndex: bi, range: r, new: repl, result: nd, expectSameCount: false)
            #expect(rep.outsideBytesIdentical)
            #expect(tilingViolation(nd) == nil)
            checked += 1; if !rep.stable { unstable += 1 }
        }
        print("RANDOM BLOCK REPLACEMENTS: checked=\(checked) INV-3 all pass; re-parse-unstable (VG-09 class, detected)=\(unstable)")
    }
}
