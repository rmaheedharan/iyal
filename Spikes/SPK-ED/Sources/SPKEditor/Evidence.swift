import Darwin
import Foundation

/// Writes one JSON evidence file per check to $SPK_ED_OUT (CI uploads that folder) and prints one line.
public enum Evidence {
    public static func write(_ name: String, _ payload: [String: Any]) {
        var p = payload
        p["evidence"] = name
        p["os"] = ProcessInfo.processInfo.operatingSystemVersionString
        guard JSONSerialization.isValidJSONObject(p),
              let line = try? JSONSerialization.data(withJSONObject: p, options: [.sortedKeys]),
              let pretty = try? JSONSerialization.data(withJSONObject: p, options: [.sortedKeys, .prettyPrinted])
        else {
            print("SPK-ED-EVIDENCE \(name) <payload is not valid JSON>")
            return
        }
        print("SPK-ED-EVIDENCE \(name) \(String(decoding: line, as: UTF8.self))")
        if let dir = ProcessInfo.processInfo.environment["SPK_ED_OUT"], !dir.isEmpty {
            let folder = URL(fileURLWithPath: dir)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? pretty.write(to: folder.appendingPathComponent("\(name).json"))
        }
    }
}

public enum Measure {
    public static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

    public static func ms(_ from: UInt64, _ to: UInt64) -> Double { Double(to &- from) / 1_000_000 }

    /// Nearest-rank percentile of milliseconds, rounded to 0.01 ms.
    public static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        let rank = max(0, min(s.count - 1, Int((p / 100 * Double(s.count)).rounded(.up)) - 1))
        return round2(s[rank])
    }

    public static func round2(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    /// Resident memory of this process in bytes (0 if the call fails).
    public static func residentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? UInt64(info.resident_size) : 0
    }
}
