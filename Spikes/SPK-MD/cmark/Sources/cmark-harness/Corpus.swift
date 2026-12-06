import Foundation
import CmarkGFMWrapper

/// One labelled corpus document. `expectedTop` lists the document's direct children as
/// (type, startLine). For hand-written position cases `expectedAll` lists every node.
struct CorpusDoc {
    let name: String
    let bytes: [UInt8]
    var expectedTop: [(String, Int)]? = nil
    var expectedAll: [String]? = nil   // "type@line:col" in document order, includeInlines false
    var includeInlines = false
    var note = ""
    var knownDeviation: String? = nil          // upstream behaviour that the wrapper must work around
    var expectPreflight: Preflight? = nil
}

private let words = ["alpha", "beta", "gamma", "delta", "நிலா", "இயல்", "mermaid", "svg", "workspace", "note", "ünï", "日本語", "emoji🙂"]

private func sentence(_ r: inout SplitMix64) -> String {
    var s: [String] = []
    for _ in 0..<Int.random(in: 3...9, using: &r) {
        var w = words.randomElement(using: &r)!
        switch Int.random(in: 0..<14, using: &r) {
        case 0: w = "*\(w)*"
        case 1: w = "**\(w)**"
        case 2: w = "`\(w)`"
        case 3: w = "[\(w)](https://example.com/\(w))"
        case 4: w = "~~\(w)~~"
        case 5: w = "<https://example.com>"
        case 6: w = "www.example.com"
        case 7: w = "\\*\(w)\\*"
        default: break
        }
        s.append(w)
    }
    return s.joined(separator: " ")
}

/// Generates a block; returns text and the top-level node type it must produce (nil = none).
private func block(_ kind: Int, _ r: inout SplitMix64) -> (text: String, type: String?) {
    switch kind {
    case 0: return ("\(String(repeating: "#", count: Int.random(in: 1...6, using: &r))) \(sentence(&r))", "heading")
    case 1: return ((0..<Int.random(in: 1...3, using: &r)).map { _ -> String in sentence(&r) }.joined(separator: "\n"), "paragraph")
    case 2: return ("```swift\nlet x = 1\n\n# not a heading\n- not a list\n```", "code_block")
    case 3: return ("```mermaid\ngraph TD\n  A-->B\n```", "code_block")
    case 4: return ((0..<Int.random(in: 2...5, using: &r)).map { _ in "- \(sentence(&r))" + (Bool.random(using: &r) ? "\n  - nested \(sentence(&r))" : "") }.joined(separator: "\n"), "list")
    case 5: return ((1...Int.random(in: 2...5, using: &r)).map { "\($0). \(sentence(&r))" }.joined(separator: "\n"), "list")
    case 6: return ("- [ ] todo \(sentence(&r))\n- [x] done \(sentence(&r))", "list")
    case 7: return ("> \(sentence(&r))\n> \(sentence(&r))", "block_quote")
    case 8: return ("| a | b | c |\n|---|:-:|--:|\n| 1 | \(words.randomElement(using: &r)!) | 3 |\n| 4 | 5 | 6 |", "table")
    case 9: return ("---", "thematic_break")
    case 10: return ("<div>\nraw html\n</div>", "html_block")
    case 11: return ("Setext \(sentence(&r))\n=====", "heading")
    case 12: return ("    indented code\n    more", "code_block")
    case 13: return ("[ref\(Int.random(in: 0..<9, using: &r))]: https://example.com \"title\"", nil)
    case 14: return (":::note\n\(sentence(&r))\n:::", "paragraph")       // unknown construct, kept as text
    case 15: return ("$$\nx^2\n$$", "paragraph")                          // unknown construct
    default: return ("{#custom-id .class}\n\(sentence(&r))", "paragraph") // unknown attribute syntax
    }
}

func generatedDoc(index: Int, seed: UInt64) -> CorpusDoc {
    var r = SplitMix64(seed: seed &+ UInt64(index) &* 7919)
    let n = Int.random(in: 1...40, using: &r)
    var parts: [String] = []
    var expected: [(String, Int)] = []
    var line = 1
    var prev = -1
    for _ in 0..<n {
        var kind = Int.random(in: 0...16, using: &r)
        // Adjacent lists merge and indented code after a list joins the item: avoid both.
        while ([4, 5, 6].contains(prev) && [4, 5, 6, 12].contains(kind)) || (prev == 12 && kind == 12) {
            kind = Int.random(in: 0...16, using: &r)
        }
        prev = kind
        let (text, type) = block(kind, &r)
        if let type { expected.append((type, line)) }
        parts.append(text)
        line += text.split(separator: "\n", omittingEmptySubsequences: false).count + 1  // + blank line
    }
    var text = parts.joined(separator: "\n\n") + "\n"
    var eol = "LF"
    if index % 10 == 3 { text = text.replacingOccurrences(of: "\n", with: "\r\n"); eol = "CRLF" }
    return CorpusDoc(name: "gen-\(index)-\(eol)", bytes: Array(text.utf8), expectedTop: expected)
}

private func d(_ name: String, _ s: String, all: [String], inl: Bool = false, note: String = "") -> CorpusDoc {
    CorpusDoc(name: name, bytes: Array(s.utf8), expectedAll: all, includeInlines: inl, note: note)
}
private func dBytes(_ name: String, _ b: [UInt8], all: [String], inl: Bool = false, note: String = "") -> CorpusDoc {
    CorpusDoc(name: name, bytes: b, expectedAll: all, includeInlines: inl, note: note)
}

/// Hand-written position cases. The first six groups map to PARSER-AUDIT.md "Mapping cmark
/// positions back to source bytes" points 1 to 6. Expectations encode what a correct mapping
/// needs; a failing row is a finding about upstream behaviour, not a harness bug.
func positionCases() -> [CorpusDoc] {
    var c: [CorpusDoc] = []
    // Point 1: NUL and invalid UTF-8 (replaced by U+FFFD, 1 byte -> 3 bytes).
    c.append(dBytes("p1-invalid-utf8-before-emph", [0xFF] + Array("*a*\n".utf8),
                    all: ["document@1:1", "paragraph@1:1", "text@1:1", "emph@1:2", "text@1:3"], inl: true,
                    note: "invalid byte alone does not shift columns (measured)"))
    c.append(dBytes("p1-nul-before-emph", [0x00] + Array("*a*\n".utf8),
                    all: ["document@1:1", "paragraph@1:1", "text@1:1", "emph@1:2", "text@1:3"], inl: true,
                    note: "NUL becomes U+FFFD"))
    c.append(dBytes("p1-invalid-line1-heading-line2", Array("bad ".utf8) + [0xFF, 0x0A, 0xC3, 0x0A] + Array("# h\n".utf8),
                    all: ["document@1:1", "paragraph@1:1", "heading@3:1"]))
    // Point 2: BOM.
    c.append(dBytes("p2-bom-heading", [0xEF, 0xBB, 0xBF] + Array("# h\n".utf8),
                    all: ["document@1:1", "heading@1:4"], note: "audit claim: cmark strips BOM; original byte column is 4; cmark likely says 1"))
    // Point 3: line endings.
    c.append(d("p3-lone-cr", "# a\r# b\r\nx\r", all: ["document@1:1", "heading@1:1", "heading@2:1", "paragraph@3:1"]))
    c.append(d("p3-crlf", "# a\r\n\r\npara\r\n\r\n- i\r\n", all: ["document@1:1", "heading@1:1", "paragraph@3:1", "list@5:1", "item@5:1", "paragraph@5:3"]))
    c.append(d("p3-mixed", "# a\n\r\npara\r\rlast\n", all: ["document@1:1", "heading@1:1", "paragraph@3:1", "paragraph@5:1"]))
    c.append(d("p3-cr-at-eof", "para\r", all: ["document@1:1", "paragraph@1:1"]))
    c.append(d("p3-lone-cr-in-code-fence", "```\ra\r```\r# h\r", all: ["document@1:1", "code_block@1:1", "heading@4:1"]))
    // Point 4: block ends (we only check starts; ends are measured and printed by `corpus -v`).
    c.append(d("p4-lazy-continuation", "- item\ncontinued lazily\n\n- second\n", all: ["document@1:1", "list@1:1", "item@1:1", "paragraph@1:3", "item@4:1", "paragraph@4:3"]))
    c.append(d("p4-quote-lazy", "> a\nlazy\n\nafter\n", all: ["document@1:1", "block_quote@1:1", "paragraph@1:3", "paragraph@4:1"]))
    c.append(d("p4-nested-list", "1. a\n   - b\n   - c\n2. d\n", all: ["document@1:1", "list@1:1", "item@1:1", "paragraph@1:4", "list@2:4", "item@2:4", "paragraph@2:6", "item@3:4", "paragraph@3:6", "item@4:1", "paragraph@4:4"]))
    // Point 5: inline positions.
    c.append(d("p5-backslash-hardbreak", "a\\\nb *c*\n", all: ["document@1:1", "paragraph@1:1", "text@1:1", "linebreak@1:2", "text@2:1", "emph@2:3", "text@2:4"], inl: true))
    c.append(d("p5-multiline-strike", "~~a\nb~~ x\n", all: ["document@1:1", "paragraph@1:1", "strikethrough@1:1", "text@1:3", "softbreak@1:4", "text@2:1", "text@2:4"], inl: true))
    // Point 6: tabs and bytes.
    c.append(d("p6-tab-indented-code", "\tcode\n", all: ["document@1:1", "code_block@1:1"]))
    c.append(d("p6-tab-in-list", "-\titem\n\n\t- nested\n", all: ["document@1:1", "list@1:1", "item@1:1", "paragraph@1:3", "list@3:2", "item@3:2", "paragraph@3:4"]))
    c.append(d("p6-multibyte-column", "é **b**\n", all: ["document@1:1", "paragraph@1:1", "text@1:1", "strong@1:4", "text@1:6"], inl: true,
              note: "column counts bytes: e-acute is 2 bytes so strong starts at byte column 4"))
    c.append(d("p6-tamil-column", "இ *a*\n", all: ["document@1:1", "paragraph@1:1", "text@1:1", "emph@1:5", "text@1:6"], inl: true))
    // Other shapes.
    c.append(d("front-matter", "---\ntitle: x\n---\n\n# h\n", all: ["document@1:1", "thematic_break@1:1", "heading@2:1", "text@2:1", "heading@5:1"].filter { !$0.hasPrefix("text") }))
    c.append(d("empty", "", all: ["document@1:1"]))
    c.append(d("only-blank-lines", "\n\n\n", all: ["document@1:1"]))
    c.append(d("fence-unterminated", "```\nabc\n# not heading\n", all: ["document@1:1", "code_block@1:1"]))
    c.append(d("table-after-para-no-blank", "para\n| a | b |\n|---|---|\n| 1 | 2 |\n", all: ["document@1:1", "paragraph@1:1", "table@2:1", "table_header@2:1", "table_cell@2:1", "table_cell@2:5", "table_row@4:1", "table_cell@4:1", "table_cell@4:5"]))
    c.append(d("html-block-and-comment", "<!-- c -->\n\ntext\n", all: ["document@1:1", "html_block@1:1", "paragraph@3:1"]))
    c.append(d("footnote", "Text[^1].\n\n[^1]: Note.\n", all: ["document@1:1", "paragraph@1:1", "footnote_definition@3:1", "paragraph@3:7"]))
    c.append(d("link-ref-def-consumed", "[a]: /u\n\n# h\n", all: ["document@1:1", "heading@3:1"]))
    c.append(d("setext", "Title\n=====\n\ntext\n", all: ["document@1:1", "heading@1:1", "paragraph@4:1"]))
    c.append(d("thematic-vs-list", "***\n\n* a\n", all: ["document@1:1", "thematic_break@1:1", "list@3:1", "item@3:1", "paragraph@3:3"]))
    c.append(d("mermaid-fence", "```mermaid\ngraph TD\nA-->B\n```\n\ntext\n", all: ["document@1:1", "code_block@1:1", "paragraph@6:1"]))
    c.append(d("svg-inline-html", "<svg width=\"1\"></svg>\n\ntext\n", all: ["document@1:1", "paragraph@1:1", "paragraph@3:1"], note: "a line with two tags is not an HTML block (type 7 needs one tag alone)"))
    c.append(d("indented-fence-in-list", "- a\n\n  ```\n  code\n  ```\n- b\n", all: ["document@1:1", "list@1:1", "item@1:1", "paragraph@1:3", "code_block@3:3", "item@6:1", "paragraph@6:3"]))
    c.append(d("heading-in-quote-in-list", "- > # h\n", all: ["document@1:1", "list@1:1", "item@1:1", "block_quote@1:3", "heading@1:5"]))
    return c
}

func buildCorpus(seed: UInt64) -> [CorpusDoc] {
    var hand = positionCases()
    let deviations: [String: String] = [
        "p1-nul-before-emph": "NUL is replaced by U+FFFD before parsing; later columns on the line shift by +2 (wrapper: preflight rejects NUL)",
        "p5-backslash-hardbreak": "inline linebreak has position 0:0 and the next text node is wrong (1:4 instead of 2:1): inline positions are not usable",
        "p5-multiline-strike": "inline softbreak has position 0:0: inline positions are not usable",
        "p6-tab-indented-code": "indented code block reports the column after the tab (2), not 1: use the line only, compute columns ourselves",
        "table-after-para-no-blank": "a table that interrupts a paragraph is reported at the PARAGRAPH start, the paragraph node has position 0:0 and cells have wrong lines: wrapper must treat startLine 0 or a tiling mismatch as opaque",
        "footnote": "footnote_definition column is the content column (7), not 1: use the line only",
    ]
    for i in hand.indices { hand[i].knownDeviation = deviations[hand[i].name] }
    if let k = hand.firstIndex(where: { $0.name == "p1-nul-before-emph" }) { hand[k].expectPreflight = .containsNul }
    if let k = hand.firstIndex(where: { $0.name == "p1-invalid-utf8-before-emph" }) { hand[k].expectPreflight = .invalidUTF8 }
    if let k = hand.firstIndex(where: { $0.name == "p2-bom-heading" }) { hand[k].expectPreflight = .hasBOM }
    if let k = hand.firstIndex(where: { $0.name == "p3-lone-cr" }) { hand[k].expectPreflight = .hasLoneCR }
    var docs = hand
    var i = 0
    while docs.count < 200 {
        docs.append(generatedDoc(index: i, seed: seed))
        i += 1
    }
    return docs
}

struct CorpusReport { var passed = 0; var failed: [String] = []; var notes: [String] = []; var deviations: [String] = [] }

func runCorpus(seed: UInt64, verbose: Bool) -> CorpusReport {
    var rep = CorpusReport()
    for doc in buildCorpus(seed: seed) {
        do {
            let a = try CmarkGFM.parse(doc.bytes, includeInlines: doc.includeInlines)
            let b = try CmarkGFM.parse(doc.bytes, includeInlines: doc.includeInlines)
            guard a.nodes == b.nodes else { rep.failed.append("\(doc.name): non-deterministic parse"); continue }
            var problems: [String] = []
            if a.nodes.first?.type != "document" { problems.append("first node is not document") }
            if let exp = doc.expectedTop {
                let got = a.nodes.filter { $0.depth == 1 }.map { ($0.type, $0.startLine) }
                if got.count != exp.count || zip(got, exp).contains(where: { $0.0 != $1.0 || $0.1 != $1.1 }) {
                    problems.append("top-level mismatch: expected \(exp.map { "\($0.0)@\($0.1)" }) got \(got.map { "\($0.0)@\($0.1)" })")
                }
            }
            if let exp = doc.expectedAll {
                let got = a.nodes.map { "\($0.type)@\($0.startLine):\($0.startColumn)" }
                if got != exp { problems.append("expected \(exp) got \(got)") }
            }
            let lines = commonMarkLineCount(doc.bytes)
            for n in a.nodes where n.startLine < 1 || n.startLine > lines + 1 || n.startColumn < 1 {
                problems.append("position out of range: \(n)")
                break
            }
            if verbose && doc.expectedAll != nil {
                rep.notes.append("\(doc.name): " + a.nodes.map { "\($0.type)@\($0.startLine):\($0.startColumn)-\($0.endLine):\($0.endColumn)" }.joined(separator: " "))
            }
            if let want = doc.expectPreflight, !CmarkGFM.preflight(doc.bytes).contains(want) { problems.append("preflight did not flag \(want)") }
            if let dev = doc.knownDeviation {
                if problems.isEmpty { rep.notes.append("\(doc.name): known deviation did NOT occur (upstream may have changed): \(dev)") }
                rep.deviations.append("\(doc.name): \(dev)")
                rep.passed += 1
                continue
            }
            if problems.isEmpty { rep.passed += 1 }
            else { rep.failed.append("\(doc.name)\(doc.note.isEmpty ? "" : " [\(doc.note)]"): \(problems.joined(separator: "; "))") }
        } catch {
            rep.failed.append("\(doc.name): threw \(error)")
        }
    }
    return rep
}
