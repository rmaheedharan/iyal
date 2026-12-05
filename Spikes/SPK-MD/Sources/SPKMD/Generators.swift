// Deterministic generators for fuzz and perf documents.

public enum Gen {
    static let fragments: [String] = [
        "# Heading\n", "## இயல் தலைப்பு\n", "Setext\n======\n", "Sub\n---\n", "Plain paragraph text.\n",
        "Para line one\nlazy line two\n", "\n", "\n\n", "---\n", "***\n", "- item\n", "- item\n  continued\n",
        "  - nested\n", "1. one\n", "2) two\n", "10. ten\n", "> quote\n", "> quote\nlazy\n", ">\n",
        "```\ncode\n```\n", "```swift\nlet x = 1\n", "~~~\n~~~\n", "````\n```\n````\n", "    indented\n",
        "\tcode\n", "<div>\nhtml\n</div>\n", "<!-- comment\n", "-->\n", "<script>\n", "</script>\n", "<br>\n",
        "| a | b |\n|---|:-:|\n| 1 | 2 |\n", "[^1]: note\n    more\n", "[ref]: <http://x> \"t\"\n",
        "---\ntitle: x\n---\n", "+++\n", ":::note\n", "$$ x $$\n", "[[wiki]]\n", "%% c %%\n",
        "இயல் ‍ZWJ 👨‍👩‍👧 \u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}\n", "e\u{0301} caf\u{00E9}\n",
        "trailing  \n", "tab\there\n", "#nospace\n", "####### seven\n", "\\\n", "    \n", "\u{FEFF}\n",
    ]
    static let eols: [String] = ["\n", "\r\n", "\r"]

    /// Random document from fragments; EOLs rewritten per line according to `mode`.
    public static func document(rng: inout SeededRNG, fragmentCount: Int) -> [UInt8] {
        var out = [UInt8]()
        if rng.next() % 16 == 0 { out += [0xEF, 0xBB, 0xBF] }
        let mode = rng.next() % 3 // 0 LF, 1 CRLF, 2 mixed
        for _ in 0..<fragmentCount {
            let f = fragments[Int(rng.next() % UInt64(fragments.count))]
            for ch in f.utf8 {
                if ch == 0x0A {
                    let e = mode == 0 ? eols[0] : mode == 1 ? eols[1] : eols[Int(rng.next() % 3)]
                    out += Array(e.utf8)
                } else { out.append(ch) }
            }
        }
        if rng.next() % 4 == 0, !out.isEmpty { out.removeLast(Int(rng.next() % UInt64(min(3, out.count)) + 1)) }
        return out
    }

    /// 1..8 random byte-level mutations (may produce invalid UTF-8, NUL, lone CR).
    public static func mutate(_ input: [UInt8], rng: inout SeededRNG) -> [UInt8] {
        var d = input
        let interesting: [UInt8] = [0x00, 0x0D, 0x0A, 0x09, 0x20, 0x60, 0x7E, 0x3E, 0x2D, 0x23, 0x3C, 0x7C, 0xFF, 0xC0, 0x80, 0xEF, 0xBB, 0xBF, 0x5B, 0x5D]
        for _ in 0..<Int(rng.next() % 8 + 1) {
            let op = rng.next() % 6
            if d.isEmpty { d.append(interesting[Int(rng.next() % UInt64(interesting.count))]); continue }
            let p = Int(rng.next() % UInt64(d.count))
            switch op {
            case 0: d[p] = UInt8(truncatingIfNeeded: rng.next())
            case 1: d.insert(interesting[Int(rng.next() % UInt64(interesting.count))], at: p)
            case 2: d.remove(at: p)
            case 3: // duplicate a chunk
                let len = min(Int(rng.next() % 64) + 1, d.count - p)
                d.insert(contentsOf: d[p..<p + len], at: p)
            case 4: d.removeSubrange(p..<min(d.count, p + Int(rng.next() % 32) + 1))
            default: d.removeSubrange(p...) // truncate
            }
        }
        return d
    }

    /// Repeat-and-vary document of at least `target` bytes (FX-MD-023 style).
    public static func large(target: Int, seed: UInt64) -> [UInt8] {
        var rng = SeededRNG(seed: seed)
        var out = [UInt8]()
        out.reserveCapacity(target + 4096)
        let safe = fragments.filter { !$0.hasPrefix("```swift") && $0 != "<!-- comment\n" && $0 != "<script>\n" && $0 != "---\ntitle: x\n---\n" }
        while out.count < target {
            let f = safe[Int(rng.next() % UInt64(safe.count))]
            out += Array(f.utf8)
            if rng.next() % 8 == 0 { // a longer prose paragraph
                for _ in 0..<Int(rng.next() % 6 + 2) { out += Array("Lorem ipsum dolor sit amet, இயல் consectetur adipiscing elit \(rng.next() % 1000).\n".utf8) }
                out.append(0x0A)
            }
        }
        return out
    }
}
