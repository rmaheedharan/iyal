import Foundation
import SPKMD

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
func hwmKB() -> Int {
    guard let s = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return -1 }
    for l in s.split(separator: "\n") where l.hasPrefix("VmHWM:") {
        return Int(l.split(separator: " ").dropFirst().first ?? "-1") ?? -1
    }
    return -1
}
let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "perf"

if mode == "perf" {
    for (label, size) in [("1 MB", 1_000_000), ("5 MB", 5_000_000)] {
        let bytes = Gen.large(target: size, seed: 42)
        var parse = [Double](), ser = [Double]()
        var blocks = 0
        for _ in 0..<7 {
            let t0 = now(); let d = SourceDocument(bytes: bytes); let t1 = now()
            let out = d.serialize(); let t2 = now()
            precondition(out == bytes && tilingViolation(d) == nil)
            parse.append(t1 - t0); ser.append(t2 - t1); blocks = d.blocks.count
        }
        parse.sort(); ser.sort()
        print("\(label): bytes=\(bytes.count) topBlocks=\(blocks) parse min/median/max ms = \(Int(parse[0]*1000*10)/10)/\(Int(parse[3]*1000*10)/10)/\(Int(parse[6]*1000*10)/10), serialize median ms = \(Int(ser[3]*1000*10)/10), VmHWM KB=\(hwmKB())")
    }
} else if mode == "fuzz" {
    let n = args.count > 2 ? Int(args[2])! : 100_000
    let seed = args.count > 3 ? UInt64(args[3])! : 1
    var rng = SeededRNG(seed: seed)
    let fx = (try? FileManager.default.contentsOfDirectory(atPath: args[4])) ?? []
    let corpus = fx.filter { $0.hasSuffix(".md") }.sorted().compactMap { FileManager.default.contents(atPath: args[4] + "/" + $0) }.map { [UInt8]($0) }.filter { $0.count < 100_000 }
    var failures = 0, bytesTotal = 0
    let t0 = now()
    for it in 0..<n {
        let input: [UInt8] = (it % 2 == 0 || corpus.isEmpty)
            ? Gen.document(rng: &rng, fragmentCount: Int(rng.next() % 40 + 1))
            : Gen.mutate(corpus[Int(rng.next() % UInt64(corpus.count))], rng: &rng)
        let d = SourceDocument(bytes: input)
        bytesTotal += input.count
        if d.serialize() != input { failures += 1; print("INV-1 FAIL iter \(it)") }
        if let v = tilingViolation(d) { failures += 1; print("INV-2 FAIL iter \(it): \(v)") }
    }
    print("fuzz seed=\(seed) iterations=\(n) bytes=\(bytesTotal) failures=\(failures) elapsed=\(Int((now()-t0)*100)/100)s")
}

if mode == "edit" {
    // p50/p95 latency of one typed intent (emit + read-back + full re-parse + INV-5 gate), whole-document re-parse.
    for (label, size) in [("1 MB", 1_000_000), ("5 MB", 5_000_000)] {
        var d = SourceDocument(bytes: Gen.large(target: size, seed: 42))
        let paras = d.blocks.indices.filter { d.blocks[$0].kind == .paragraph }
        var rng = SeededRNG(seed: 99)
        var lat = [Double](), rejected = 0
        for _ in 0..<100 {
            let bi = paras[Int(rng.next() % UInt64(paras.count))]
            let t0 = now()
            switch d.apply(.setParagraphText(block: bi, text: Array("edited text \(rng.next() % 1000)".utf8))) {
            case .applied(let a): lat.append(now() - t0); d = a.document
            case .rejected: rejected += 1
            }
        }
        lat.sort()
        print("\(label): edits=\(lat.count) rejected=\(rejected) p50=\(Int(lat[lat.count/2]*1000*10)/10) ms p95=\(Int(lat[lat.count*95/100]*1000*10)/10) ms max=\(Int(lat.last!*1000*10)/10) ms (full re-parse, Linux Xeon, NOT a Mac)")
    }
}
