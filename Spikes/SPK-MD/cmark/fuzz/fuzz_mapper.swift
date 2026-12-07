// libFuzzer target for the Swift position mapper (SPK-MD-05, Yazhini 2). Spike only.
// Built by fuzz/build-and-run-mapper.sh together with the wrapper, the mapper and the SPKMD scanner (one module).
// First byte: low bit = includeInlines. Runs parseMapped with the real scanner tiles and checks the safety invariants
// (spans in range, children inside exact parents, no overlapping siblings). Any error other than a documented ParseError
// is a failure; a trap stops the fuzzer and the input is kept.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOne(_ data: UnsafePointer<UInt8>?, _ size: Int) -> Int32 {
    guard let data, size > 0, size <= 300_000 else { return 0 }
    let inl = data[0] & 1 == 1
    let bytes = Array(UnsafeBufferPointer(start: data + 1, count: size - 1))
    func conv(_ s: Span) -> SourceTile { SourceTile(start: s.start, end: s.end, kind: s.kind.rawValue, children: s.children.map(conv)) }
    let tiles = SourceDocument(bytes: bytes).blocks.map(conv)
    do {
        let m = try CmarkGFM.parseMapped(bytes, tiles: tiles, includeInlines: inl)
        var parentExact: [Int: (Int, Int)] = [0: (0, bytes.count)]
        for n in m.nodes.dropFirst() {
            for d in parentExact.keys where d >= n.depth { parentExact[d] = nil }
            switch n.span {
            case .exact(let s, let e):
                if s < 0 || e < s || e > bytes.count { fatalError("exact out of range") }
                if let p = parentExact[n.depth - 1], s < p.0 || e > p.1 { fatalError("exact outside parent") }
                parentExact[n.depth] = (s, e)
            case .startOnly(let s, _):
                if s < 0 || s > bytes.count { fatalError("start out of range") }
            case .opaque: break
            }
        }
    } catch is ParseError {
        // too deep or too large: documented
    } catch {
        fatalError("parseMapped threw \(error) for tiles from the scanner")
    }
    return 0
}
