import AppKit
import SPKEditor
import XCTest

/// SPK-ED-03 (performance part): open time and per-keystroke cost on the ED-FX-10 size ladder.
///
/// What is measured: from the key's insertText call until the visible part is laid out and the window is
/// drawn (`displayIfNeeded`). This is main-thread work for one keystroke, not true keydown-to-photon latency
/// (that needs Instruments on a real Mac). The runner is a virtual Mac without a real GPU, so numbers are
/// indicative. Gates from TECHNICAL_SPIKE_PLAN: p95 <= 33 ms (M), <= 50 ms (L), no stall > 100 ms.
final class TypingSpeedTests: XCTestCase {

    @MainActor
    func testTypingSpeedOnSizeLadder() throws {
        let sizes: [(String, Int, Double)] = [("S", 1_000, 33), ("M", 10_000, 33), ("L", 50_000, 50)]
        var rows: [[String: Any]] = []
        var allPass = true
        for (label, lines, gate) in sizes {
            let text = SpikeFixtures.ladder(lines: lines)
            let h = EditorHarness()
            defer { h.close() }
            let rssBefore = Measure.residentBytes()

            let t0 = Measure.now()
            h.load(text)
            h.display()
            let openMs = Measure.ms(t0, Measure.now())
            let rssAfter = Measure.residentBytes()

            // Caret in the middle of the document, at a line start, scrolled into view.
            let ns = h.text as NSString
            let mid = ns.lineRange(for: NSRange(location: ns.length / 2, length: 0)).location
            h.textView.setSelectedRange(NSRange(location: mid, length: 0))
            h.textView.scrollRangeToVisible(NSRange(location: mid, length: 0))
            h.display()

            let latin = Array("the quick brown fox jumps over the lazy dog ").map(String.init)
            let tamil = ["த", "ம", "ி", "ழ", "்", " ", "இ", "ய", "ல", "்", " ", "க", "ொ", "ட", "ு", " "]
            func run(_ keys: [String], count: Int) -> [Double] {
                var out: [Double] = []
                out.reserveCapacity(count)
                for k in 0..<(count + 20) {
                    let key = (k % 60 == 59) ? "\n" : keys[k % keys.count]
                    let s = Measure.now()
                    h.type(key)
                    h.display()
                    let e = Measure.ms(s, Measure.now())
                    if k >= 20 { out.append(e) }  // first 20 keys warm up caches
                }
                return out
            }
            let latinMs = run(latin, count: 300)
            let tamilMs = run(tamil, count: 300)
            let all = latinMs + tamilMs
            let p95 = Measure.percentile(all, 95)
            let maxMs = Measure.round2(all.max() ?? 0)
            let pass = p95 <= gate && maxMs <= 100
            allPass = allPass && pass
            XCTAssertTrue(h.usesTextKit2, "\(label): fell back to TextKit 1")
            rows.append([
                "size": label, "lines": lines, "bytes": text.utf8.count,
                "open_ms": Measure.round2(openMs),
                "rss_growth_mb": Measure.round2(Double(Int64(rssAfter) - Int64(rssBefore)) / 1_048_576),
                "keys": all.count,
                "latin_p50_ms": Measure.percentile(latinMs, 50), "latin_p95_ms": Measure.percentile(latinMs, 95),
                "tamil_p50_ms": Measure.percentile(tamilMs, 50), "tamil_p95_ms": Measure.percentile(tamilMs, 95),
                "p95_ms": p95, "max_ms": maxMs, "gate_p95_ms": gate, "pass": pass,
                "textkit2": h.usesTextKit2,
            ])
        }
        Evidence.write("SPK-ED-03-typing-speed", [
            "method": "insertText + viewport layout + window displayIfNeeded, main thread, per key",
            "rows": rows, "all_pass": allPass,
        ])
        // Recorded, not asserted: a shared virtual runner is not a stable timing host. The note reads the numbers.
    }
}
