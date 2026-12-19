import Foundation

public enum SpikeFixtures {
    /// Repository root, found by walking up from this source file to the folder that holds Tests/Fixtures/Markdown.
    public static func repoRoot(file: String = #filePath) -> URL {
        var url = URL(fileURLWithPath: file)
        while url.path != "/" {
            url.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: url.appendingPathComponent("Tests/Fixtures/Markdown").path) {
                return url
            }
        }
        fatalError("SPK-ED: repository root not found above \(file)")
    }

    /// The M0-18 Markdown corpus (read only; this spike never writes there).
    public static var markdownDir: URL { repoRoot().appendingPathComponent("Tests/Fixtures/Markdown") }

    /// Every .md file of the corpus, as (relative path, URL), sorted by path.
    public static func markdownFiles() -> [(String, URL)] {
        let base = markdownDir.standardizedFileURL
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        var out: [(String, URL)] = []
        if let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) {
            for case let url as URL in e where url.pathExtension == "md" {
                let p = url.standardizedFileURL.path
                out.append((p.hasPrefix(prefix) ? String(p.dropFirst(prefix.count)) : p, url))
            }
        }
        return out.sorted { $0.0 < $1.0 }
    }

    public static func load(_ relative: String) throws -> Data {
        try Data(contentsOf: markdownDir.appendingPathComponent(relative))
    }

    /// ED-FX-10 size ladder: deterministic Markdown with the ED-FX-01 block mix and some Tamil.
    /// S = 1,000 lines, M = 10,000 lines, L = 50,000 lines.
    public static func ladder(lines: Int, seed: UInt64 = 0x1A7A1) -> String {
        var rng = SplitMix64(seed: seed)
        let words = ["note", "idea", "draft", "the", "quick", "brown", "fox", "writing", "space", "visual",
                     "native", "editor", "source", "block", "Markdown", "tamil", "line", "text", "keeps", "bytes"]
        let tamil = ["தமிழ்", "இயல்", "எழுத்து", "வணக்கம்", "க்ஷ", "ஸ்ரீ", "கொடு", "நூல்", "கணினி", "அஃது"]
        func sentence(_ n: Int, _ pool: [String]) -> String {
            (0..<n).map { _ in pool[Int(rng.next() % UInt64(pool.count))] }.joined(separator: " ")
        }
        var out: [String] = []
        out.reserveCapacity(lines + 16)
        var section = 0
        while out.count < lines {
            section += 1
            out.append("## Section \(section) \(sentence(3, words))")
            out.append("")
            switch rng.next() % 6 {
            case 0:
                for _ in 0..<4 { out.append(sentence(9, words) + ".") }
            case 1:
                for d in 0..<4 { out.append(String(repeating: "  ", count: d) + "- " + sentence(5, words)) }
            case 2:
                out.append("| a | b | c |")
                out.append("|:--|:-:|--:|")
                for _ in 0..<3 { out.append("| \(sentence(2, words)) | `x` | \(rng.next() % 1000) |") }
            case 3:
                out.append("```swift")
                out.append("let value = \(rng.next() % 1000)")
                out.append("print(value)")
                out.append("```")
            case 4:
                for _ in 0..<3 { out.append(sentence(6, tamil) + ".") }
            default:
                out.append("> " + sentence(8, words))
                out.append("> > " + sentence(4, tamil))
            }
            out.append("")
        }
        return out.prefix(lines).joined(separator: "\n") + "\n"
    }
}

/// Small deterministic generator, so every run edits the same places.
public struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
