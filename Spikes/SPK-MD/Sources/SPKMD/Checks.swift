// Invariant checkers shared by tests and the bench executable.

/// FNV-1a 64 (deterministic, unlike Swift's seeded Hasher).
public func fnv1a(_ s: ArraySlice<UInt8>) -> UInt64 {
    var h: UInt64 = 0xcbf29ce484222325
    for x in s { h ^= UInt64(x); h = h &* 0x100000001b3 }
    return h
}

/// INV-2. Returns nil if OK, else a description with the offending offset.
public func tilingViolation(_ d: SourceDocument) -> String? {
    let n = d.bytes.count
    var pos = 0
    for (idx, s) in d.blocks.enumerated() {
        if s.start != pos { return "top-level block \(idx) starts at \(s.start), expected \(pos)" }
        if s.end <= s.start { return "top-level block \(idx) empty/negative at \(s.start)" }
        if let v = childViolation(s) { return v }
        pos = s.end
    }
    if pos != n { return "blocks end at \(pos), file size \(n)" }
    return nil
}

func childViolation(_ s: Span) -> String? {
    if s.children.isEmpty { return nil }
    var pos = s.start
    for c in s.children {
        if c.start != pos { return "child starts at \(c.start), expected \(pos) in parent \(s.start)..<\(s.end)" }
        if c.end <= c.start { return "empty child at \(c.start)" }
        if let v = childViolation(c) { return v }
        pos = c.end
    }
    if pos != s.end { return "children end at \(pos), parent ends at \(s.end)" }
    return nil
}

/// INV-3 + INV-5 check after replacing `range` of `old` by `new`.
public struct ReparseReport: Sendable {
    public var outsideBytesIdentical: Bool      // INV-3 (prefix/suffix compare)
    public var blockCountExpected: Bool
    public var uneditedBlocksStable: Bool       // same kind + same bytes (hash)
    public var editedKindUnchanged: Bool
    public var stable: Bool { outsideBytesIdentical && blockCountExpected && uneditedBlocksStable && editedKindUnchanged }
}

/// `blockIndex` is the top-level block of `old` that `range` lies inside.
/// `expectSameCount`: true for edits that must not change block structure.
public func reparseReport(old: SourceDocument, blockIndex: Int, range: Range<Int>,
                          new replacement: [UInt8], result: SourceDocument,
                          expectSameCount: Bool = true) -> ReparseReport {
    let delta = replacement.count - range.count
    let a = old.bytes, c = result.bytes
    var outside = c.count == a.count + delta
    if outside {
        outside = a[0..<range.lowerBound].elementsEqual(c[0..<range.lowerBound])
            && a[range.upperBound...].elementsEqual(c[(range.upperBound + delta)...])
    }
    let countOK = !expectSameCount || old.blocks.count == result.blocks.count
    var stable = true
    var kindOK = true
    if old.blocks.count == result.blocks.count {
        for (i, ob) in old.blocks.enumerated() {
            let nb = result.blocks[i]
            if i == blockIndex { kindOK = nb.kind == ob.kind; continue }
            let shift = i > blockIndex ? delta : 0
            if nb.kind != ob.kind || nb.start != ob.start + shift || nb.end != ob.end + shift
                || fnv1a(a[ob.range]) != fnv1a(c[nb.range]) { stable = false; break }
        }
    } else { stable = false; kindOK = false }
    return ReparseReport(outsideBytesIdentical: outside, blockCountExpected: countOK,
                         uneditedBlocksStable: stable, editedKindUnchanged: kindOK)
}

/// Deterministic xorshift64* PRNG (seeded, reproducible).
public struct SeededRNG: RandomNumberGenerator, Sendable {
    var s: UInt64
    public init(seed: UInt64) { s = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    public mutating func next() -> UInt64 {
        s ^= s >> 12; s ^= s << 25; s ^= s >> 27
        return s &* 2685821657736338717
    }
}
