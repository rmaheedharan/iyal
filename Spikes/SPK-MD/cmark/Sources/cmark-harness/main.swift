import Foundation
import CmarkGFMWrapper

// cmark-harness corpus [--seed N] [-v]
// cmark-harness fuzz   [--seed N] [--iterations N] [--max-seconds S] [--stall-dir DIR] [--stall-seconds S]
// cmark-harness bench  [--seed N] [--bytes N] [--runs N]
// Exit code 0 = all checks passed, 1 = a check failed, 3 = hard stall.

let allArgs = Array(CommandLine.arguments.dropFirst())
let command = allArgs.first ?? "help"
let args = Array(allArgs.dropFirst())
func opt(_ name: String, _ def: String) -> String {
    if let i = args.firstIndex(of: name), i + 1 < args.count { return args[i + 1] }
    return def
}
let seed = UInt64(opt("--seed", "20261206")) ?? 20261206

switch command {
case "corpus":
    let rep = runCorpus(seed: seed, verbose: args.contains("-v"))
    for n in rep.notes { print("note: \(n)") }
    print("corpus: \(rep.passed + rep.failed.count) documents, \(rep.passed) passed, \(rep.failed.count) failed")
    print("corpus: generated top-level blocks mapped exactly: \(rep.exactTop) (\(rep.frontMatterDocs) documents had front matter or a BOM tile); opaque fallbacks: \(rep.opaqueTop.isEmpty ? "none" : rep.opaqueTop.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))")
    for dv in rep.deviations { print("DEVIATION (wrapper must handle) \(dv)") }
    for f in rep.failed { print("FAIL \(f)") }
    exit(rep.failed.isEmpty ? 0 : 1)
case "fuzz":
    let rep = runFuzz(seed: seed, iterations: Int(opt("--iterations", "20000")) ?? 20000,
                      maxSeconds: Double(opt("--max-seconds", "120")) ?? 120, stallDir: args.contains("--stall-dir") ? opt("--stall-dir", "") : nil,
                      stallSeconds: Double(opt("--stall-seconds", "2")) ?? 2)
    print("fuzz: seed \(seed) iterations \(rep.iterations) ok \(rep.ok) tooDeep \(rep.tooDeep) tooLarge \(rep.tooLarge) otherErrors \(rep.otherErrors)")
    print("fuzz: badPositions \(rep.badPositions) nondeterministic \(rep.nondeterministic) stalls(>2s) \(rep.stalls) maxParse \(String(format: "%.1f", rep.maxMillis)) ms maxInput \(rep.maxInput) bytes")
    print("fuzz: nodes with position 0:0 (known upstream deviation): \(rep.zeroPositionNodes); inline nodes with negative column (known): \(rep.negativeInlineColumns)")
    print("fuzz: mapper runs \(rep.mapperRuns) violations \(rep.mapperViolations); nodes exact \(rep.mappedExact) startOnly \(rep.mappedStartOnly) opaque \(rep.mappedOpaque) (\(rep.opaqueReasons.sorted { $0.value > $1.value }.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")))")
    for (ms, n, l) in rep.slowest.sorted(by: { $0.0 > $1.0 }).prefix(10) { print("slow: \(String(format: "%.1f", ms)) ms for \(n) bytes (\(l))") }
    exit(rep.badPositions + rep.nondeterministic + rep.stalls + rep.otherErrors + rep.mapperViolations == 0 ? 0 : 1)
case "bench":
    let rep = runBench(seed: seed, targetBytes: Int(opt("--bytes", "1000000")) ?? 1_000_000, runs: Int(opt("--runs", "15")) ?? 15)
    print("bench: \(rep.bytes) bytes, \(rep.nodes) block nodes")
    print("bench blocks only : \(summary(rep.blockMs))")
    print("bench with inlines: \(summary(rep.inlineMs))")
case "scale":
    // cmark-harness scale [--shape NAME] [--min-kb N] [--max-bytes N] [--runs N] [--sizes a,b,c] [--gate]
    let explicit = args.contains("--sizes") ? opt("--sizes", "").split(separator: ",").compactMap { Int($0) } : nil
    let bad = runScale(filter: args.contains("--shape") ? opt("--shape", "") : nil, minKB: Int(opt("--min-kb", "16")) ?? 16,
                       maxBytes: Int(opt("--max-bytes", "2097152")) ?? 2097152, runs: Int(opt("--runs", "3")) ?? 3, sizes: explicit, gate: args.contains("--gate"))
    exit(bad == 0 ? 0 : 1)
case "parsefile":
    // cmark-harness parsefile PATH [--runs N]: times CmarkGFM.parse (blocks only, then with inlines) on one file.
    guard let path = args.first, let data = FileManager.default.contents(atPath: path) else { print("usage: parsefile PATH"); exit(2) }
    let bytes = [UInt8](data)
    for inl in [false, true] {
        var ms: [Double] = []
        for _ in 0..<(Int(opt("--runs", "10")) ?? 10) { let t = nowNanos(); _ = try? CmarkGFM.parse(bytes, includeInlines: inl); ms.append(millis(nowNanos() - t)) }
        print("parsefile \(bytes.count) bytes inlines=\(inl): \(summary(ms))")
    }
    #if os(macOS)
    var ru = rusage(); getrusage(RUSAGE_SELF, &ru)
    print("parsefile peak RSS: \(ru.ru_maxrss / 1_048_576) MiB")
    #else
    if let st = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8), let l = st.split(separator: "\n").first(where: { $0.hasPrefix("VmHWM") }) { print("parsefile peak RSS: \(l)") }
    #endif
case "writegen":
    // cmark-harness writegen INDEX PATH: writes generated corpus document INDEX to PATH.
    if args.count == 2 {
        if let i = Int(args[0]) { FileManager.default.createFile(atPath: args[1], contents: Data(generatedDoc(index: i, seed: seed).bytes)) }
        else if let d = buildCorpus(seed: seed).first(where: { $0.name == args[0] }) { FileManager.default.createFile(atPath: args[1], contents: Data(d.bytes)) }
    }
case "writecorpus":
    // cmark-harness writecorpus DIR: writes every corpus document (and the Fixtures) to DIR as seed inputs for the fuzzers.
    // Each file is prefixed with one selector byte (include_inlines) because fuzz/fuzz_parse.c reads it.
    guard let dir = args.first else { print("usage: writecorpus DIR"); exit(2) }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (i, d) in buildCorpus(seed: seed).enumerated() {
        for sel in [UInt8(0), 1] { FileManager.default.createFile(atPath: "\(dir)/c\(i)-\(sel)", contents: Data([sel] + d.bytes)) }
    }
    print("writecorpus: seeds written to \(dir)")
case "dump":
    // cmark-harness dump PATH [--inlines]: raw cmark nodes next to the mapped spans.
    guard let path = args.first, let data = FileManager.default.contents(atPath: path) else { print("usage: dump PATH"); exit(2) }
    let bytes = [UInt8](data)
    let inl = args.contains("--inlines")
    let raw = try CmarkGFM.parse(bytes, includeInlines: inl)
    let mapped = try CmarkGFM.parseMapped(bytes, tiles: tiles(for: bytes), includeInlines: inl)
    for (r, m) in zip(raw.nodes, mapped.nodes) {
        print(String(repeating: "  ", count: r.depth) + "\(r.type) cmark \(r.startLine):\(r.startColumn)-\(r.endLine):\(r.endColumn) -> \(fmt(m))")
    }
default:
    print("usage: cmark-harness corpus|fuzz|bench|scale|parsefile|dump|writegen [options]")
}
