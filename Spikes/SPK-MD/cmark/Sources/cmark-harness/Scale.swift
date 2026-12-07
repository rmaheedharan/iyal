import Foundation
import CmarkGFMWrapper

/// Timing-curve probe (DR-K8-PARSER-002 item 1). Parses each shape at doubling sizes and prints
/// ms and the growth exponent between consecutive sizes (log2 of the time ratio; 1.0 = linear, 2.0 = quadratic).
nonisolated(unsafe) private var lastPeakRSS = 0
struct Shape: Sendable { let name: String; let make: @Sendable (Int) -> [UInt8] }

private func rep(_ unit: String, _ n: Int, suffix: String = "") -> [UInt8] {
    let u = Array(unit.utf8)
    var out: [UInt8] = []
    out.reserveCapacity(n)
    while out.count < n { out.append(contentsOf: u) }
    return Array(out.prefix(n)) + Array(suffix.utf8)
}

let scaleShapes: [Shape] = [
    Shape(name: "[a](") { rep("[a](", $0) },
    Shape(name: "[a](\\n") { rep("[a](\n", $0) },
    Shape(name: "[a](b") { rep("[a](b", $0) },
    Shape(name: "[a](<") { rep("[a](<", $0) },
    Shape(name: "[a](b \"") { rep("[a](b \"", $0) },
    Shape(name: "[a]") { rep("[a]", $0) },
    Shape(name: "[a][b") { rep("[a][b", $0) },
    Shape(name: "[") { rep("[", $0) },
    Shape(name: "[]") { rep("[]", $0) },
    Shape(name: "![a](") { rep("![a](", $0) },
    Shape(name: "[[[ then ]]]") { [UInt8](repeating: 0x5B, count: $0 / 2) + [UInt8](repeating: 0x5D, count: $0 / 2) },
    Shape(name: "[a](b) ok links") { rep("[a](b) ", $0) },
    Shape(name: "[^1]") { rep("[^1]", $0) },
    Shape(name: "*a ") { rep("*a ", $0) },
    Shape(name: "**a ") { rep("**a ", $0) },
    Shape(name: "_a ") { rep("_a ", $0) },
    Shape(name: "*a_ mixed") { rep("*a_b ", $0) },
    Shape(name: "~~a ") { rep("~~a ", $0) },
    Shape(name: "* only") { rep("*", $0) },
    Shape(name: "` single") { rep("`", $0) },
    Shape(name: "`` double") { rep("``", $0) },
    Shape(name: "`a growing") {
        var out: [UInt8] = []; var k = 1
        while out.count < $0 { out += [UInt8](repeating: 0x60, count: k) + [0x61]; k += 1 }
        return Array(out.prefix($0))
    },
    Shape(name: "<a ") { rep("<a ", $0) },
    Shape(name: "<") { rep("<", $0) },
    Shape(name: "&") { rep("&", $0) },
    Shape(name: "www.a.") { rep("www.a.", $0) },
    Shape(name: "http://a.b/(") { rep("http://a.b/(", $0) },
    Shape(name: "refdefs") { rep("[a]: /u\n", $0) },
    Shape(name: "refdefs unique") {
        var out: [UInt8] = []; var k = 0
        while out.count < $0 { out += Array("[r\(k)]: /u\n".utf8); k += 1 }
        return Array(out.prefix($0))
    },
    Shape(name: "refdefs + uses") {
        var out: [UInt8] = []; var k = 0
        while out.count < $0 / 2 { out += Array("[r\(k)]: /u\n".utf8); k += 1 }
        out += Array("\n".utf8)
        for j in 0..<k { out += Array("[r\(j)] ".utf8) }
        return out
    },
    Shape(name: "table rows") { rep("|a|b|c|\n", $0, suffix: "") .count > 0 ? Array("|a|b|c|\n|-|-|-|\n".utf8) + rep("|a|b|c|\n", $0) : [] },
    Shape(name: "table 1 wide row") { Array("|a|\n|-|\n".utf8) + rep("|a", $0) },
    Shape(name: "table short rows") { Array("|a|b|c|d|e|f|g|h|\n|-|-|-|-|-|-|-|-|\n".utf8) + rep("|a\n", $0) },
    Shape(name: "> lines") { rep("> a\n", $0) },
    Shape(name: "- items") { rep("- a\n", $0) },
    Shape(name: "1. items") { rep("1. a\n", $0) },
    Shape(name: "para lines") { rep("a b c\n", $0) },
    Shape(name: "one long line") { rep("word ", $0) },
    Shape(name: "dense -\\n") { rep("-\n", $0) },
    Shape(name: "dense >\\n") { rep(">\n", $0) },
    Shape(name: "dense #\\n") { rep("#\n", $0) },
    Shape(name: "dense a\\n\\n") { rep("a\n\n", $0) },
    Shape(name: "dense *a*") { rep("*a*", $0) },
    Shape(name: "dense `a`") { rep("`a`", $0) },
    Shape(name: "dense [a]: x") { rep("[a]: x\n", $0) },
    Shape(name: "dense ***") { rep("***\n", $0) },
    Shape(name: "dense [a](b)") { rep("[a](b)", $0) },
    Shape(name: "dense <a>") { rep("<a>", $0) },
    Shape(name: "dense |-") { Array("|a|\n|-|\n".utf8) + rep("|\n", $0) },
    // Memory-heavy shapes from the SPK-MD-05 security review (neutral names; recipes are built here at run time).
    Shape(name: "tbl-A") { Array("|a|\n|-|\n".utf8) + rep("a\n", $0) },
    Shape(name: "tbl-B") { Array("|a|b|\n|-|-|\n".utf8) + rep("a\n", $0) },
    Shape(name: "rep !") { rep("!", $0) },
    Shape(name: "rep ]") { rep("]", $0) },
    Shape(name: "refbomb 1 big def") { n in Array("[a]: /".utf8) + [UInt8](repeating: 0x75, count: n / 2) + Array("\n\n".utf8) + rep("[a]", n / 2 - 8) },
    Shape(name: "refbomb unused defs") { n in rep("[a]: /uuuuuuuuuu\n", n) },
    Shape(name: "footnote bomb") { n in Array("[^a]: ".utf8) + [UInt8](repeating: 0x75, count: n / 2) + Array("\n\n".utf8) + rep("[^a]", n / 2 - 8) },
    Shape(name: "wide table, short rows") { n in Array(("|a" as String).utf8) + rep("|a", 2000) + Array("|\n".utf8) + rep("|-", 2000) + Array("|\n".utf8) + rep("|a\n", n) },
    Shape(name: "nested parens") { n in Array("[a](".utf8) + [UInt8](repeating: 0x28, count: n) },
    Shape(name: "email a@") { rep("a@", $0) },
    Shape(name: "email a.b@") { rep("a.b@c.", $0) },
    Shape(name: "http:// runs") { rep("http://", $0) },
    Shape(name: "https://a.b/_") { rep("https://a.b/_", $0) },
    Shape(name: "table |`a") { n in Array("|a|\n|-|\n".utf8) + rep("|`a", n) },
    Shape(name: "closers after openers") { n in rep("*a ", n / 2) + rep("a* ", n / 2) },
    Shape(name: "_ then closers") { n in rep("_a ", n / 2) + rep("_ ", n / 2) },
    Shape(name: "[x](y) after [[") { n in rep("[", n / 2) + rep("](y)", n / 2) },
    Shape(name: "![ nested images") { n in rep("![", n / 2) + rep("](y)", n / 2) },
    Shape(name: "\\ escapes") { rep("\\", $0) },
    Shape(name: "---- setext") { rep("a\n---\n", $0) },
    Shape(name: "code fences") { rep("```\na\n```\n", $0) },
    Shape(name: "html blocks") { rep("<div>\n\n", $0) },
    Shape(name: "<!-- unterminated") { rep("<!-- ", $0) },
    Shape(name: "entities &amp;") { rep("&amp;", $0) },
]

/// Returns the number of gate violations (0 = every shape is linear within tolerance and under the 2 MiB bound).
@discardableResult
func runScale(filter: String?, minKB: Int, maxBytes: Int, runs: Int = 3, sizes explicit: [Int]? = nil, gate: Bool = false) -> Int {
    var sizes: [Int] = explicit ?? []
    if explicit == nil {
        var s = minKB * 1024
        while s <= maxBytes { sizes.append(s); s *= 2 }
    }
    print("shape".padding(toLength: 24, withPad: " ", startingAt: 0) + sizes.map { String(format: "%9dK", $0 / 1024) }.joined())
    var violations = 0
    if let f = filter, !scaleShapes.contains(where: { $0.name.contains(f) }) {
        print("error: no scale shape matches '\(f)'")
        return 1
    }
    var rssShapes: [String] = []
    for shape in scaleShapes where filter == nil || shape.name.contains(filter!) {
        var cells: [String] = []
        var prev: Double?
        var times: [Int: Double] = [:]
        for n in sizes {
            let input = Array(shape.make(n).prefix(n))   // never over the requested size, so 2048K is exactly the 2 MiB cap
            var ms = Double.infinity
            var failed = ""
            for _ in 0..<runs {   // minimum of `runs` parses removes scheduler and page-fault noise
                let t0 = nowNanos()
                let r = Result { try CmarkGFM.parse(input) }
                ms = min(ms, millis(nowNanos() - t0))
                if case .failure(let e) = r { failed = String("\(e)".prefix(4)) }
            }
            times[n] = ms
            let exp = prev.map { p in p > 3 && ms > 3 ? String(format: "^%.1f", log2(ms / p)) : "" } ?? ""
            cells.append(String(format: "%7.1f%@", ms, (failed + exp).padding(toLength: 4, withPad: " ", startingAt: 0)))
            prev = ms
        }
        let rssBefore = lastPeakRSS
        lastPeakRSS = max(lastPeakRSS, peakRSSMiB())
        let rssNote = lastPeakRSS > rssBefore ? "  [process peak RSS now \(lastPeakRSS) MiB (+\(lastPeakRSS - rssBefore))]" : ""
        if lastPeakRSS > rssBefore { rssShapes.append("\(shape.name)=\(lastPeakRSS)") }
        print(shape.name.padding(toLength: 24, withPad: " ", startingAt: 0) + cells.joined(separator: " ") + rssNote)
        if gate, let big = sizes.last, big >= 2_000_000, let tb = times[big] {
            // Bound 1: absolute time at 2 MiB (measured worst 0.9 s on Linux; 4 s leaves room for slower runners).
            if tb > 4000 { violations += 1; print("GATE FAIL \(shape.name): \(tb) ms at \(big) bytes exceeds 4000 ms") }
            // Bound 2: growth between 128 KiB and 512 KiB, where the working set still mostly fits in cache. 4x input:
            // linear = 4x time, quadratic = 16x. Wall time above 512 KiB grows faster than the instruction count because of
            // cache and page-fault costs (instruction counts are linear to 1% up to 2 MiB, see VENDOR.md), so it is not gated there.
            if let t1 = times[big / 16], let t2 = times[big / 4], t1 >= 3, t2 / t1 > 10 {
                violations += 1; print("GATE FAIL \(shape.name): \(String(format: "%.1f", t2 / t1))x time for 4x input (linear 4x, quadratic 16x)")
            }
        }
    }
    // Memory is MONITORED, not gated (owner decision PARSER-MEM-001: no node or memory limit).
    print("scale monitor: process peak RSS \(peakRSSMiB()) MiB; shapes that raised the peak, in order: \(rssShapes.joined(separator: ", "))")
    if gate { print("scale gate: \(violations) violation(s) (time over 4 s at 2 MiB, or super-linear growth; memory is not gated)") }
    return violations
}
