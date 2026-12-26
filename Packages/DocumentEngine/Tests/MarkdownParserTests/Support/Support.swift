// M1-17: helpers from the SPK-MD spike harness (spike/md-01 dd3efc3, cmark/Sources/cmark-harness/Support.swift);
// timing, watchdog and RSS helpers stay with the fuzz work (M1-18).

import Foundation
@testable import MarkdownParser

/// Runs seconds of plain computing on a thread of its own. Swift Testing runs tests side by side on the few threads
/// of the concurrency pool; heavy tests that fill them all delay every timer, and the watchdog tests of `ParseService`
/// then see a late answer (CI run 51897728309, 3 cores).
func onOwnThread<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { done in
        Thread.detachNewThread { done.resume(with: Result { try work() }) }
    }
}

/// Deterministic RNG (SplitMix64) so every run with the same seed is identical.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Counts lines the way CommonMark does: LF, CRLF and a lone CR are all line endings.
func commonMarkLineCount(_ b: [UInt8]) -> Int {
    var n = 1
    var i = 0
    while i < b.count {
        if b[i] == 0x0A { n += 1 }
        else if b[i] == 0x0D {
            if i + 1 < b.count && b[i + 1] == 0x0A { i += 1 }
            n += 1
        }
        i += 1
    }
    return n
}

/// Tiling spans of the spike scanner (test oracle only, `SpikeScanner.swift`), converted for the position mapper.
func tiles(for bytes: [UInt8]) -> [SourceTile] {
    func conv(_ s: Span) -> SourceTile { SourceTile(start: s.start, end: s.end, kind: s.kind.rawValue, children: s.children.map(conv)) }
    return SourceDocument(bytes: bytes).blocks.map(conv)
}

/// Compact text form used by the corpus: "type:x0-9" exact, "type:s17" start only, "type:ls5" start only
/// from the line start (column not trusted), "type:o=reason" opaque.
func fmt(_ n: MappedNode) -> String {
    switch n.span {
    case .exact(let s, let e): return "\(n.type):x\(s)-\(e)"
    case .startOnly(let s, let lineOnly): return "\(n.type):\(lineOnly ? "ls" : "s")\(s)"
    case .opaque(let r): return "\(n.type):o=\(r.rawValue)"
    }
}

/// Safety invariants that must hold for ANY input, whatever cmark reported. Returns the first violation.
func mappedInvariantViolation(_ bytes: [UInt8], _ m: MappedDocument) -> String? {
    guard let first = m.nodes.first, first.type == "document", first.span == .exact(start: 0, end: bytes.count) else { return "first node is not the whole-file document node" }
    var parentExact: [Int: (Int, Int)] = [0: (0, bytes.count)]   // depth -> exact range of the latest node there
    var lastEnd: [Int: Int] = [:]
    for n in m.nodes.dropFirst() {
        for d in parentExact.keys where d >= n.depth { parentExact[d] = nil }
        for d in lastEnd.keys where d / 2 > n.depth { lastEnd[d] = nil }
        switch n.span {
        case .exact(let s, let e):
            if s < 0 || e < s || e > bytes.count { return "exact out of range \(fmt(n))" }
            if let p = parentExact[n.depth - 1], s < p.0 || e > p.1 { return "exact outside parent \(fmt(n)) parent \(p)" }
            // cmark moves footnote definitions to the end of the document: they keep their own relative order.
            let key = n.depth * 2 + (n.type == "footnote_definition" ? 1 : 0)
            if let le = lastEnd[key], s < le { return "exact overlaps previous sibling \(fmt(n)) prevEnd \(le)" }
            lastEnd[key] = e
            parentExact[n.depth] = (s, e)
        case .startOnly(let s, _):
            if s < 0 || s > bytes.count { return "start out of range \(fmt(n))" }
            if let p = parentExact[n.depth - 1], s < p.0 || s > p.1 { return "start outside parent \(fmt(n)) parent \(p)" }
        case .opaque: break
        }
    }
    return nil
}
