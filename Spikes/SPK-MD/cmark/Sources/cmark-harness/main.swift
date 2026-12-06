import Foundation
import CmarkGFMWrapper

// cmark-harness corpus [--seed N] [-v]
// cmark-harness fuzz   [--seed N] [--iterations N] [--max-seconds S] [--stall-dir DIR]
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
    for dv in rep.deviations { print("DEVIATION (wrapper must handle) \(dv)") }
    for f in rep.failed { print("FAIL \(f)") }
    exit(rep.failed.isEmpty ? 0 : 1)
case "fuzz":
    let rep = runFuzz(seed: seed, iterations: Int(opt("--iterations", "20000")) ?? 20000,
                      maxSeconds: Double(opt("--max-seconds", "120")) ?? 120, stallDir: args.contains("--stall-dir") ? opt("--stall-dir", "") : nil)
    print("fuzz: seed \(seed) iterations \(rep.iterations) ok \(rep.ok) tooDeep \(rep.tooDeep) tooLarge \(rep.tooLarge) otherErrors \(rep.otherErrors)")
    print("fuzz: badPositions \(rep.badPositions) nondeterministic \(rep.nondeterministic) stalls(>2s) \(rep.stalls) maxParse \(String(format: "%.1f", rep.maxMillis)) ms maxInput \(rep.maxInput) bytes")
    print("fuzz: nodes with position 0:0 (known upstream deviation): \(rep.zeroPositionNodes); inline nodes with negative column (known): \(rep.negativeInlineColumns)")
    for (ms, n, l) in rep.slowest.sorted(by: { $0.0 > $1.0 }).prefix(10) { print("slow: \(String(format: "%.1f", ms)) ms for \(n) bytes (\(l))") }
    exit(rep.badPositions + rep.nondeterministic + rep.stalls + rep.otherErrors == 0 ? 0 : 1)
case "bench":
    let rep = runBench(seed: seed, targetBytes: Int(opt("--bytes", "1000000")) ?? 1_000_000, runs: Int(opt("--runs", "15")) ?? 15)
    print("bench: \(rep.bytes) bytes, \(rep.nodes) block nodes")
    print("bench blocks only : \(summary(rep.blockMs))")
    print("bench with inlines: \(summary(rep.inlineMs))")
default:
    print("usage: cmark-harness corpus|fuzz|bench [options]")
}
