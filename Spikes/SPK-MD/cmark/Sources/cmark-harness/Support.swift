import Foundation
import CmarkGFMWrapper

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

func nowNanos() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func millis(_ ns: UInt64) -> Double { Double(ns) / 1_000_000 }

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

/// Stall watchdog. The parse is a synchronous C call and cannot be cancelled, so this only
/// flags (and records the input); a hard exit follows after `hardExitSeconds`.
final class Watchdog: @unchecked Sendable {
    private let lock = NSLock()
    private var startedAt: UInt64 = 0
    private var active = false
    private var flagged = false
    private var current: [UInt8] = []
    private(set) var stallCount = 0
    let flagSeconds: Double
    let hardExitSeconds: Double
    let dir: String?

    init(flagSeconds: Double = 2, hardExitSeconds: Double = 30, dir: String?) {
        self.flagSeconds = flagSeconds
        self.hardExitSeconds = hardExitSeconds
        self.dir = dir
        let t = Thread { [self] in
            while true {
                Thread.sleep(forTimeInterval: 0.05)
                check()
            }
        }
        t.start()
    }

    func begin(_ input: [UInt8]) {
        lock.lock(); startedAt = nowNanos(); active = true; flagged = false; current = input; lock.unlock()
    }
    func end() { lock.lock(); active = false; current = []; lock.unlock() }

    private func check() {
        lock.lock(); defer { lock.unlock() }
        guard active else { return }
        let elapsed = Double(nowNanos() - startedAt) / 1e9
        if elapsed > flagSeconds && !flagged {
            flagged = true
            stallCount += 1
            var path = "(no stall dir)"
            if let dir {
                try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                path = "\(dir)/stall-\(stallCount).md"
                FileManager.default.createFile(atPath: path, contents: Data(current))
            }
            FileHandle.standardError.write(Data("STALL: parse running > \(flagSeconds)s, input \(current.count) bytes saved to \(path)\n".utf8))
        }
        if elapsed > hardExitSeconds {
            FileHandle.standardError.write(Data("STALL-HARD-EXIT after \(hardExitSeconds)s\n".utf8))
            exit(3)
        }
    }
}
