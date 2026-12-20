// M1-17: from the SPK-MD spike harness (spike/md-01 dd3efc3, cmark/Sources/cmark-harness/Corpus.swift).
// The 200-document corpus is now an XCTest-free Swift Testing check in CorpusTests.swift.

import Foundation
@testable import MarkdownParser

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
    /// Full-span expectation for the position mapper, one entry per node in document order (see `fmt`).
    var expectedSpans: [String]? = nil
    /// Generated documents: exact byte spans of the top-level blocks, (type, start, end), by construction.
    var expectedTopSpans: [(String, Int, Int)]? = nil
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
    var parts: [(text: String, type: String?)] = []
    var prev = -1
    for _ in 0..<n {
        var kind = Int.random(in: 0...16, using: &r)
        // Adjacent lists merge and indented code after a list joins the item: avoid both.
        while ([4, 5, 6].contains(prev) && [4, 5, 6, 12].contains(kind)) || (prev == 12 && kind == 12) {
            kind = Int.random(in: 0...16, using: &r)
        }
        prev = kind
        parts.append(block(kind, &r))
    }
    let crlf = index % 10 == 3
    let eol = crlf ? "\r\n" : "\n"
    var bytes: [UInt8] = []
    var line = 1
    var expected: [(String, Int)] = []
    var spans: [(String, Int, Int)] = []
    for (i, p) in parts.enumerated() {
        if i > 0 { bytes += Array((eol + eol).utf8) }   // blank line between blocks
        let body = Array(p.text.replacingOccurrences(of: "\n", with: eol).utf8)
        if let t = p.type { expected.append((t, line)); spans.append((t, bytes.count, bytes.count + body.count + eol.utf8.count)) }
        bytes += body
        line += p.text.split(separator: "\n", omittingEmptySubsequences: false).count + 1
    }
    bytes += Array(eol.utf8)
    var doc = CorpusDoc(name: "gen-\(index)-\(crlf ? "CRLF" : "LF")", bytes: bytes, expectedTop: expected)
    doc.expectedTopSpans = spans
    return doc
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
    // Mapper-only rows (no raw cmark expectation): span expectations are in `handSpanExpectations`.
    func e(_ name: String, _ b: [UInt8], inl: Bool = false, note: String = "") -> CorpusDoc {
        CorpusDoc(name: name, bytes: b, expectedAll: nil, includeInlines: inl, note: note)
    }
    c.append(e("m-two-nuls-before-emph", [0x61, 0, 0x62, 0, 0x20, 0x2A, 0x63, 0x2A, 0x0A], inl: true, note: "two NULs: columns shift by +4"))
    c.append(e("m-nul-line1-heading-line2", [0x61, 0, 0x0A] + Array("# h\n".utf8)))
    c.append(e("m-bom-and-front-matter", [0xEF, 0xBB, 0xBF] + Array("---\nt: 1\n---\n# h\n".utf8), note: "BOM tile then front matter tile, cmark sees the body only"))
    c.append(e("m-indented-atx-heading", Array("   # h\n".utf8), note: "tiling span includes the 3 leading spaces"))
    c.append(e("m-lazy-line-inline", Array("- a\nb *c*\n".utf8), inl: true, note: "inline after a soft break on a lazy line is not trusted"))
    c.append(e("m-crlf-nested-list", Array("- a\r\n  - b\r\n".utf8)))
    c.append(e("m-list-then-text-no-eol", Array("- a\n- b".utf8), note: "no final newline"))
    // SPK-MD-05 review fixes (Vignesh 1, 2, 5, notes f; Yazhini 5): every reproduction from the reviews, mapper-only rows.
    c.append(e("r-refdef-before-inline", Array("[a]: /u\nfoo *b*\n".utf8), inl: true, note: "cmark counts inline columns after the definition was removed"))
    c.append(e("r-refdef-in-quote", Array("> [a]: /u\n> foo *b*\n".utf8), inl: true))
    c.append(e("r-refdef-in-list", Array("- [a]: /u\n  foo *b*\n".utf8), inl: true))
    c.append(e("r-unknown-entity-emph", Array("x &Aacute; y *b* z\n".utf8), inl: true, note: "unknown named entity: the literal check fails alone (no other opaque rule applies), so the emph after it is opaque"))
    c.append(e("r-unknown-entity-table-cell", Array("| a | b |\n|---|---|\n| x &Aacute; y *b* z | c |\n".utf8), inl: true, note: "same as r-unknown-entity-emph inside a table cell"))
    c.append(e("r-refdef-after-paragraph", Array("[a]\n\n[a]: /u\nfoo *b*\n".utf8), inl: true, note: "a plain [a] paragraph stays mapped; the definition paragraph is opaque"))
    c.append(e("r-escaped-pipe-emph", Array("| h | h |\n|---|---|\n| \\| \\| x *y* z | k |\n".utf8), inl: true, note: "each escaped pipe shifts later cell columns by -1"))
    c.append(e("r-escaped-pipe-code", Array("| h |\n|---|\n| \\| x `c` y |\n".utf8), inl: true))
    c.append(e("r-extended-autolink", Array("see www.x.com\n".utf8), inl: true, note: "cmark reports the link at the space before www"))
    c.append(e("r-link-after-text", Array("[x](y) *e*\n".utf8), inl: true))
    c.append(e("r-code-span", Array("a `b` c\n".utf8), inl: true, note: "cmark reports the content column; the span starts at the backtick"))
    c.append(e("r-code-span-double-run", Array("x ``a`b`` y\n".utf8), inl: true))
    c.append(e("r-code-escape-entity-multibyte", Array("é `c` \\*q\\* &amp;z &#x41;Q *e*\n".utf8), inl: true, note: "text start proven through escapes and entities"))
    c.append(e("r-refdef-before-setext", Array("[a]: *\nabcde*b*\n===\n".utf8), inl: true, note: "Vignesh re-review: setext heading after a definition; emph must not map to the definition"))
    c.append(e("r-refdef-before-setext-quote", Array("> [a]: *\n> abcde*b*\n> ===\n".utf8), inl: true))
    c.append(e("r-refdef-before-setext-list", Array("- x\n\n  [a]: *\n  abcde*b*\n  ===\n".utf8), inl: true))
    c.append(e("r-list-two-blank-lines", Array("- a\n\n\n- b\n".utf8), inl: true, note: "falls back to opaque (endDisagrees), safe"))
    c.append(e("r-unclosed-fence-trailing-blanks", Array("```\nabc\n\n\n".utf8), note: "falls back to opaque (endDisagrees), safe"))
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

/// Hand-counted byte-span expectations for the position mapper (DR-K8-PARSER-002 item 2). "x" = exact
/// [start, end) from the tiling span, "s" = start only, "ls" = start only from the line start (column not
/// trusted), "o=reason" = opaque. Offsets were counted by hand from the document text, not taken from the mapper.
let handSpanExpectations: [String: [String]] = [
    "r-unknown-entity-emph": ["document:x0-19", "paragraph:x0-19", "text:o=literalMismatch", "emph:o=literalMismatch", "text:o=ancestorOpaque", "text:o=literalMismatch"],
    "r-unknown-entity-table-cell": ["document:x0-47", "table:x0-47", "table_header:s0", "table_cell:s1", "text:s2", "table_cell:s5", "text:s6", "table_row:s20", "table_cell:s21", "text:o=literalMismatch", "emph:o=literalMismatch", "text:o=ancestorOpaque", "text:o=literalMismatch", "table_cell:s42", "text:s43"],
    "r-refdef-before-inline": ["document:x0-16", "paragraph:x0-16", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-refdef-in-quote": ["document:x0-20", "block_quote:x0-20", "paragraph:s2", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-refdef-in-list": ["document:x0-20", "list:x0-20", "item:x0-20", "paragraph:s2", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-refdef-after-paragraph": ["document:x0-21", "paragraph:x0-4", "link:s0", "text:s1", "paragraph:x5-21", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-escaped-pipe-emph": ["document:x0-42", "table:x0-42", "table_header:s0", "table_cell:s1", "text:s2", "table_cell:s5", "text:s6", "table_row:s20", "table_cell:o=escapedPipeInCell", "text:o=ancestorOpaque", "emph:o=ancestorOpaque", "text:o=ancestorOpaque", "text:o=ancestorOpaque", "table_cell:o=escapedPipeInCell", "text:o=ancestorOpaque"],
    "r-escaped-pipe-code": ["document:x0-27", "table:x0-27", "table_header:s0", "table_cell:s1", "text:s2", "table_row:s12", "table_cell:o=escapedPipeInCell", "text:o=ancestorOpaque", "code:o=ancestorOpaque", "text:o=ancestorOpaque"],
    "r-extended-autolink": ["document:x0-14", "paragraph:x0-14", "text:s0", "link:o=unexpectedStartByte", "text:o=ancestorOpaque"],
    "r-link-after-text": ["document:x0-11", "paragraph:x0-11", "link:s0", "text:s1", "text:s6", "emph:s7", "text:s8"],
    "r-code-span": ["document:x0-8", "paragraph:x0-8", "text:s0", "code:s2", "text:s5"],
    "r-code-span-double-run": ["document:x0-12", "paragraph:x0-12", "text:s0", "code:s2", "text:s9"],
    "r-code-escape-entity-multibyte": ["document:x0-32", "paragraph:x0-32", "text:s0", "code:s3", "text:s6", "emph:s28", "text:s29"],
    "r-refdef-before-setext": ["document:x0-20", "heading:x0-20", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-refdef-before-setext-quote": ["document:x0-26", "block_quote:x0-26", "heading:s2", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-refdef-before-setext-list": ["document:x0-31", "list:x0-31", "item:x0-31", "paragraph:s2", "text:s2", "heading:s7", "text:o=linkRefDefParagraph", "emph:o=linkRefDefParagraph", "text:o=ancestorOpaque"],
    "r-list-two-blank-lines": ["document:x0-10", "list:x0-10", "item:o=endDisagrees", "paragraph:o=ancestorOpaque", "text:o=ancestorOpaque", "item:x6-10", "paragraph:s8", "text:s8"],
    "r-unclosed-fence-trailing-blanks": ["document:x0-10", "code_block:o=endDisagrees"],
    "m-two-nuls-before-emph": ["document:x0-9", "paragraph:x0-9", "text:s0", "emph:s5", "text:s6"],
    "m-nul-line1-heading-line2": ["document:x0-7", "paragraph:x0-3", "heading:x3-7"],
    "m-bom-and-front-matter": ["document:x0-20", "heading:x16-20"],
    "m-indented-atx-heading": ["document:x0-7", "heading:x0-7"],
    "m-lazy-line-inline": ["document:x0-10", "list:x0-10", "item:x0-10", "paragraph:s2", "text:s2", "softbreak:o=noPosition", "text:o=inlineAfterLineBreak", "emph:o=inlineAfterLineBreak", "text:o=ancestorOpaque"],
    "m-crlf-nested-list": ["document:x0-12", "list:x0-12", "item:x0-12", "paragraph:s2", "list:s7", "item:s7", "paragraph:s9"],
    "m-list-then-text-no-eol": ["document:x0-7", "list:x0-7", "item:x0-4", "paragraph:s2", "item:x4-7", "paragraph:s6"],
    "p1-invalid-utf8-before-emph": ["document:x0-5", "paragraph:x0-5", "text:s0", "emph:s1", "text:s2"],
    "p1-nul-before-emph": ["document:x0-5", "paragraph:x0-5", "text:s0", "emph:s1", "text:s2"],
    "p1-invalid-line1-heading-line2": ["document:x0-12", "paragraph:x0-8", "heading:x8-12"],
    "p2-bom-heading": ["document:x0-7", "heading:x3-7"],
    "p3-lone-cr": ["document:x0-11", "heading:x0-4", "heading:x4-9", "paragraph:x9-11"],
    "p3-crlf": ["document:x0-20", "heading:x0-5", "paragraph:x7-13", "list:x15-20", "item:x15-20", "paragraph:s17"],
    "p3-mixed": ["document:x0-17", "heading:x0-4", "paragraph:x6-11", "paragraph:x12-17"],
    "p3-cr-at-eof": ["document:x0-5", "paragraph:x0-5"],
    "p3-lone-cr-in-code-fence": ["document:x0-14", "code_block:x0-10", "heading:x10-14"],
    "p4-lazy-continuation": ["document:x0-34", "list:x0-34", "item:x0-24", "paragraph:s2", "item:x25-34", "paragraph:s27"],
    "p4-quote-lazy": ["document:x0-16", "block_quote:x0-9", "paragraph:s2", "paragraph:x10-16"],
    "p4-nested-list": ["document:x0-24", "list:x0-24", "item:x0-19", "paragraph:s3", "list:s8", "item:s8", "paragraph:s10", "item:s15", "paragraph:s17", "item:x19-24", "paragraph:s22"],
    "p5-backslash-hardbreak": ["document:x0-9", "paragraph:x0-9", "text:s0", "linebreak:o=noPosition", "text:o=inlineAfterLineBreak", "emph:o=inlineAfterLineBreak", "text:o=ancestorOpaque"],
    "p5-multiline-strike": ["document:x0-10", "paragraph:x0-10", "strikethrough:s0", "text:s2", "softbreak:o=noPosition", "text:o=inlineAfterLineBreak", "text:o=inlineAfterLineBreak"],
    "svg-inline-html": ["document:x0-28", "paragraph:x0-22", "paragraph:x23-28"],
    "table-after-para-no-blank": ["document:x0-35", "paragraph:o=noPosition", "table:o=tileKindMismatch", "table_header:o=ancestorOpaque", "table_cell:o=ancestorOpaque", "table_cell:o=ancestorOpaque", "table_row:o=ancestorOpaque", "table_cell:o=ancestorOpaque", "table_cell:o=ancestorOpaque"],
    "p6-tab-indented-code": ["document:x0-6", "code_block:x0-6"],
    "p6-tab-in-list": ["document:x0-18", "list:x0-18", "item:x0-18", "paragraph:s2", "list:s9", "item:s9", "paragraph:s11"],
    "p6-multibyte-column": ["document:x0-9", "paragraph:x0-9", "text:s0", "strong:s3", "text:s5"],
    "p6-tamil-column": ["document:x0-8", "paragraph:x0-8", "text:s0", "emph:s4", "text:s5"],
    "front-matter": ["document:x0-22", "heading:x18-22"],
    "empty": ["document:x0-0"],
    "only-blank-lines": ["document:x0-3"],
    "fence-unterminated": ["document:x0-22", "code_block:x0-22"],
    "html-block-and-comment": ["document:x0-17", "html_block:o=endDisagrees", "paragraph:x12-17"],
    "footnote": ["document:x0-23", "paragraph:x0-10", "footnote_definition:x11-23", "paragraph:s17"],
    "link-ref-def-consumed": ["document:x0-13", "heading:x9-13"],
    "setext": ["document:x0-18", "heading:x0-12", "paragraph:x13-18"],
    "thematic-vs-list": ["document:x0-9", "thematic_break:x0-4", "list:x5-9", "item:x5-9", "paragraph:s7"],
    "mermaid-fence": ["document:x0-36", "code_block:x0-30", "paragraph:x31-36"],
    "indented-fence-in-list": ["document:x0-28", "list:x0-28", "item:x0-24", "paragraph:s2", "code_block:ls5", "item:x24-28", "paragraph:s26"],
    "heading-in-quote-in-list": ["document:x0-8", "list:x0-8", "item:x0-8", "block_quote:s2", "heading:s4"],
]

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
    for i in hand.indices { hand[i].expectedSpans = handSpanExpectations[hand[i].name] }
    var docs = hand
    var i = 0
    // Hand-written rows ADD to the 200 generated documents (they must not replace any).
    while docs.count < 200 + hand.count {
        docs.append(generatedDoc(index: i, seed: seed))
        i += 1
    }
    return docs
}

/// Which top-level opaque outcomes the generated corpus accepts. Only the types where cmark's end line is known to be
/// unreliable (audit rule 4) may fall back; everything else must map exactly.
func allowedOpaque(type: String, reason: OpaqueReason) -> Bool {
    (type == "list" || type == "block_quote") && reason == .endDisagrees
}

struct CorpusReport { var frontMatterDocs = 0; var opaqueTop: [String: Int] = [:]; var exactTop = 0; var passed = 0; var failed: [String] = []; var notes: [String] = []; var deviations: [String] = [] }

func runCorpus(seed: UInt64, verbose: Bool) -> CorpusReport {
    var rep = CorpusReport()
    for doc in buildCorpus(seed: seed) {
        do {
            let a = try CmarkGFM.parse(doc.bytes, includeInlines: doc.includeInlines)
            let b = try CmarkGFM.parse(doc.bytes, includeInlines: doc.includeInlines)
            guard a.nodes == b.nodes else { rep.failed.append("\(doc.name): non-deterministic parse"); continue }
            var problems: [String] = []
            var mapProblems: [String] = []   // never waived, not even for rows with a known upstream deviation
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
            for n in a.nodes where n.startLine < 0 || n.startLine > lines + 1 || (n.startLine > 0 && n.startColumn < 1) {   // line 0 is the known 0:0 quirk, handled by the mapper
                problems.append("position out of range: \(n)")
                break
            }
            // Full-span check: the mapper's output (start AND end bytes) against hand-counted or by-construction spans.
            let mapped = try CmarkGFM.parseMapped(doc.bytes, tiles: tiles(for: doc.bytes), includeInlines: doc.includeInlines)
            if let bad = mappedInvariantViolation(doc.bytes, mapped) { mapProblems.append("mapper invariant: \(bad)") }
            let again = try CmarkGFM.parseMapped(doc.bytes, tiles: tiles(for: doc.bytes), includeInlines: doc.includeInlines)
            if again.nodes != mapped.nodes { mapProblems.append("mapper is not deterministic") }
            let gotSpans = mapped.nodes.map(fmt)
            if let exp = doc.expectedSpans, gotSpans != exp { mapProblems.append("span mismatch: expected \(exp) got \(gotSpans)") }
            if let all = doc.expectedTopSpans {
                // A document that starts with "---" ... "---" has YAML front matter for the tiling layer; cmark never sees it.
                let exp = all.filter { $0.1 >= mapped.bodyOffset }
                if mapped.bodyOffset > 0 { rep.frontMatterDocs += 1 }
                // Safety: every exact top-level span must be right. Opaque is allowed only for the reasons below.
                let top = mapped.nodes.filter { $0.depth == 1 }
                if top.count != exp.count { mapProblems.append("top-level count \(top.count) expected \(exp.count)") }
                else {
                    for (n, e) in zip(top, exp) {
                        switch n.span {
                        case .exact(let s, let en): if s != e.1 || en != e.2 { mapProblems.append("WRONG exact span \(e.0): got \(s)-\(en) expected \(e.1)-\(e.2)") }
                        case .opaque(let r):
                            rep.opaqueTop[e.0 + ":" + r.rawValue, default: 0] += 1
                            if !allowedOpaque(type: e.0, reason: r) { mapProblems.append("unexpected opaque \(e.0) \(r.rawValue) at \(e.1)") }
                        case .startOnly: mapProblems.append("top-level node is start-only: \(fmt(n))")
                        }
                        if case .exact = n.span { rep.exactTop += 1 }
                    }
                }
            }
            if verbose && doc.expectedAll != nil {
                rep.notes.append("\(doc.name): " + a.nodes.map { "\($0.type)@\($0.startLine):\($0.startColumn)-\($0.endLine):\($0.endColumn)" }.joined(separator: " "))
            }
            if let want = doc.expectPreflight, !CmarkGFM.preflight(doc.bytes).contains(want) { problems.append("preflight did not flag \(want)") }
            if let dev = doc.knownDeviation {
                if problems.isEmpty { rep.notes.append("\(doc.name): known deviation did NOT occur (upstream may have changed): \(dev)") }
                rep.deviations.append("\(doc.name): \(dev)")
                if mapProblems.isEmpty { rep.passed += 1 } else { rep.failed.append("\(doc.name) [mapper, upstream deviation does not excuse this]: \(mapProblems.joined(separator: "; "))") }
                continue
            }
            problems += mapProblems
            if problems.isEmpty { rep.passed += 1 }
            else { rep.failed.append("\(doc.name)\(doc.note.isEmpty ? "" : " [\(doc.note)]"): \(problems.joined(separator: "; "))") }
        } catch {
            rep.failed.append("\(doc.name): threw \(error)")
        }
    }
    return rep
}
