import Foundation
import CmarkGFMWrapper

private let tokens = ["#", "# ", "## ", "> ", ">", "- ", "* ", "+ ", "1. ", "1) ", "[", "]", "](", ")", "[^1]", "[^1]: ", "![", "`", "```", "~~~",
                      "**", "*", "_", "__", "~~", "~", "|", "|---|", ":--", "<", ">", "<a ", "<!--", "-->", "<div>", "</div>", "&amp;", "&#x0;",
                      "\\", "\n", "\n\n", "\r", "\r\n", "\t", "    ", " ", "www.", "http://", "https://a.b/", "@", "$$", ":::", "---", "===", "***", "[ ]", "[x]",
                      "é", "இ", "\u{FFFD}", "\u{0}"]

nonisolated(unsafe) var lastLabel = ""

private func pathological(_ r: inout SplitMix64, size: Int) -> [UInt8] {
    let units = ["[a](", "<a ", "*a ", "_a ", "[", "(", "<", "`", "``", "![", "[^1]", "&", "~~a ", "> ", "- ", "1. ", "|a", "\\", "**", "www.a.", "http://a.b/(", "<!--"]
    let unit = units.randomElement(using: &r)!
    lastLabel = "repeat(\(unit.debugDescription))"
    let u = Array(unit.utf8)
    var out: [UInt8] = []
    out.reserveCapacity(size)
    while out.count < size { out.append(contentsOf: u) }
    if Bool.random(using: &r) { out.append(contentsOf: Array("\n\n# end\n".utf8)) }
    return Array(out.prefix(max(size, 1)))
}

private func deepNesting(_ r: inout SplitMix64) -> [UInt8] {
    let depth = [10, 100, 127, 128, 129, 200, 1000, 5000, 50_000][Int.random(in: 0..<9, using: &r)]
    switch Int.random(in: 0..<6, using: &r) {
    case 0: return Array((String(repeating: "> ", count: depth) + "x\n").utf8)
    case 1: return Array((String(repeating: ">", count: depth) + "x\n").utf8)
    case 2: return Array((0..<min(depth, 1000)).map { String(repeating: " ", count: $0 * 2) + "- x\n" }.joined().utf8)
    case 3: return Array((String(repeating: "- ", count: depth) + "x\n").utf8)
    case 4: return Array((String(repeating: "[", count: depth) + "x" + String(repeating: "]", count: depth) + "\n").utf8)
    default: return Array((String(repeating: "*a ", count: depth) + String(repeating: "*", count: depth) + "\n").utf8)
    }
}

private func mutate(_ base: [UInt8], _ r: inout SplitMix64) -> [UInt8] {
    var b = base
    for _ in 0..<Int.random(in: 1...8, using: &r) {
        switch Int.random(in: 0..<6, using: &r) {
        case 0 where !b.isEmpty: b[Int.random(in: 0..<b.count, using: &r)] = UInt8.random(in: 0...255, using: &r)
        case 1: b.insert(contentsOf: Array(tokens.randomElement(using: &r)!.utf8), at: Int.random(in: 0...b.count, using: &r))
        case 2 where b.count > 2:
            let i = Int.random(in: 0..<b.count - 1, using: &r), j = Int.random(in: i..<b.count, using: &r)
            b.removeSubrange(i..<j)
        case 3 where b.count > 2:
            let i = Int.random(in: 0..<b.count - 1, using: &r), j = Int.random(in: i..<b.count, using: &r)
            b.insert(contentsOf: b[i..<j], at: Int.random(in: 0...b.count, using: &r))
        case 4: b = Array(b.prefix(Int.random(in: 0...b.count, using: &r)))
        default: b.insert(UInt8.random(in: 0...255, using: &r), at: Int.random(in: 0...b.count, using: &r))
        }
    }
    return b
}

struct FuzzReport {
    var iterations = 0, ok = 0, tooDeep = 0, tooLarge = 0, otherErrors = 0
    var badPositions = 0, nondeterministic = 0, stalls = 0
    var maxMillis = 0.0, maxInput = 0
    var slowest: [(Double, Int, String)] = []
    var zeroPositionNodes = 0, negativeInlineColumns = 0
    var mapperRuns = 0, mapperViolations = 0, mappedExact = 0, mappedStartOnly = 0, mappedOpaque = 0
    var opaqueReasons: [String: Int] = [:]
}

/// `stallSeconds`: a parse running longer is flagged as a stall (2 s normally; sanitizer builds are 3x to 5x slower, so CI raises it there).
func runFuzz(seed: UInt64, iterations: Int, maxSeconds: Double, stallDir: String?, stallSeconds: Double = 2) -> FuzzReport {
    var r = SplitMix64(seed: seed)
    let corpus = buildCorpus(seed: seed).map(\.bytes)
    let dog = Watchdog(flagSeconds: stallSeconds, hardExitSeconds: max(30, stallSeconds * 3), dir: stallDir)
    var rep = FuzzReport()
    var retimed = 0
    let started = nowNanos()
    for i in 0..<iterations {
        if Double(nowNanos() - started) / 1e9 > maxSeconds { break }
        let input: [UInt8]
        let strategy = Int.random(in: 0..<100, using: &r)
        switch strategy {
        case 0..<45: input = mutate(corpus.randomElement(using: &r)!, &r)
        case 45..<65:
            var b: [UInt8] = []
            for _ in 0..<Int.random(in: 1...4000, using: &r) { b.append(contentsOf: Array(tokens.randomElement(using: &r)!.utf8)) }
            input = b
        case 65..<80: input = deepNesting(&r)
        case 80..<92: input = pathological(&r, size: Int.random(in: 100...200_000, using: &r))
        case 92..<94: input = pathological(&r, size: CmarkGFM.maxInputBytes)          // exactly the cap
        case 94..<95: input = pathological(&r, size: CmarkGFM.maxInputBytes + 1)      // one over the cap
        case 95..<97: input = (0..<Int.random(in: 0...2000, using: &r)).map { _ in UInt8.random(in: 0...255, using: &r) }
        default: input = mutate(mutate(corpus.randomElement(using: &r)!, &r), &r)
        }
        rep.iterations += 1
        rep.maxInput = max(rep.maxInput, input.count)
        let inl = Bool.random(using: &r)
        let label = strategy >= 80 && strategy < 95 ? lastLabel : "strategy \(strategy)"
        dog.begin(input)
        let t0 = nowNanos()
        let result = Result { try CmarkGFM.parse(input, includeInlines: inl) }
        let ms = millis(nowNanos() - t0)
        dog.end()
        if ms > rep.maxMillis { rep.maxMillis = ms }
        if ms > 250 {
            // Re-time the very same input right away. A real cost repeats; a scheduler stall or a first-touch page-fault
            // storm does not (this is how the 148 KB outlier of macOS run 47679672501 is told apart).
            // Inputs under 600 KB are always re-timed (a slow small input is the suspicious case); big ones only the first 3 times.
            var again = Double.infinity
            retimed += input.count < 600_000 ? 0 : 1
            for _ in 0..<((input.count < 600_000 || retimed <= 3) ? 3 : 0) { let t = nowNanos(); _ = try? CmarkGFM.parse(input, includeInlines: inl); again = min(again, millis(nowNanos() - t)) }
            rep.slowest.append((ms, input.count, "\(label), same input again: \(again.isFinite ? "min of 3 = " + String(format: "%.1f", again) + " ms" : "not re-timed")"))
        }
        switch result {
        case .success(let res):
            rep.ok += 1
            let lines = commonMarkLineCount(input)
            if input.count > CmarkGFM.maxInputBytes { rep.badPositions += 1 }  // must have been rejected
            // Position 0:0 is a known upstream deviation (see corpus DEVIATION rows); counted, not failed.
            rep.zeroPositionNodes += res.nodes.filter { $0.startLine == 0 }.count
            // Negative inline columns are a known upstream defect (Fixtures/inline-negative-column.md): counted, not failed.
            let inlineTypes: Set<String> = ["text", "softbreak", "linebreak", "code", "html_inline", "emph", "strong", "link", "image", "strikethrough", "footnote_reference", "custom_inline"]
            rep.negativeInlineColumns += res.nodes.filter { $0.startColumn < 0 && inlineTypes.contains($0.type) }.count
            if let bad = res.nodes.first(where: { $0.startLine < 0 || $0.startLine > lines + 1 || ($0.startColumn < 0 && !inlineTypes.contains($0.type)) }) {
                rep.badPositions += 1
                print("badPosition: iteration \(i) lines \(lines) bytes \(input.count) node \(bad)")
                if let d = stallDir {
                    try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
                    FileManager.default.createFile(atPath: "\(d)/bad-\(i).md", contents: Data(input))
                }
            }
            // Position mapper (inputs up to 300 KB, every third iteration: the spike scanner is linear but not free).
            if input.count <= 300_000 && i % 3 == 0 {   // every third iteration keeps the plain-parse iteration count high
                rep.mapperRuns += 1
                if let m = try? CmarkGFM.parseMapped(input, tiles: tiles(for: input), includeInlines: inl) {
                    if let bad = mappedInvariantViolation(input, m) {
                        rep.mapperViolations += 1
                        print("mapperViolation: iteration \(i) bytes \(input.count): \(bad)")
                        if let d = stallDir {
                            try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
                            FileManager.default.createFile(atPath: "\(d)/mapper-\(i).md", contents: Data(input))
                        }
                    }
                    for n in m.nodes {
                        switch n.span {
                        case .exact: rep.mappedExact += 1
                        case .startOnly: rep.mappedStartOnly += 1
                        case .opaque(let r): rep.mappedOpaque += 1; rep.opaqueReasons[r.rawValue, default: 0] += 1
                        }
                    }
                } else { rep.mapperViolations += 1; print("mapperViolation: iteration \(i) parseMapped threw where parse succeeded") }
            }
            if i % 50 == 0, let again = try? CmarkGFM.parse(input, includeInlines: inl), again.nodes != res.nodes { rep.nondeterministic += 1 }
        case .failure(let e as ParseError):
            switch e {
            case .tooDeep: rep.tooDeep += 1
            case .inputTooLarge: rep.tooLarge += 1; if input.count <= CmarkGFM.maxInputBytes { rep.otherErrors += 1 }
            case .internalFailure: rep.otherErrors += 1
            }
        case .failure: rep.otherErrors += 1
        }
    }
    rep.stalls = dog.stallCount
    return rep
}

struct BenchReport { var bytes = 0; var blockMs: [Double] = []; var inlineMs: [Double] = []; var nodes = 0 }

func runBench(seed: UInt64, targetBytes: Int, runs: Int) -> BenchReport {
    var text = ""
    var i = 0
    while text.utf8.count < targetBytes {
        text += String(decoding: generatedDoc(index: i, seed: seed).bytes, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        text += "\n"
        i += 1
    }
    let bytes = Array(Array(text.utf8).prefix(targetBytes))
    var rep = BenchReport(bytes: bytes.count)
    _ = try? CmarkGFM.parse(bytes)  // warm-up
    for _ in 0..<runs {
        let t0 = nowNanos(); let a = try? CmarkGFM.parse(bytes); rep.blockMs.append(millis(nowNanos() - t0)); rep.nodes = a?.totalNodeCount ?? -1
        let t1 = nowNanos(); _ = try? CmarkGFM.parse(bytes, includeInlines: true); rep.inlineMs.append(millis(nowNanos() - t1))
    }
    return rep
}

func summary(_ xs: [Double]) -> String {
    let s = xs.sorted()
    guard !s.isEmpty else { return "n/a" }
    return String(format: "min %.1f ms, median %.1f ms, max %.1f ms", s.first!, s[s.count / 2], s.last!)
}
