// M1-18 (DR-K8-PARSER-003 condition 4): monitoring only. Reads the resident memory of this process so the parse
// service can record a peak. Nothing here limits memory or stops work.

import Foundation
#if canImport(Darwin)
import Darwin
#endif

enum ProcessMemory {
    /// Resident set size in bytes, or nil when the platform gives no answer.
    static func residentBytes() -> Int? {
        #if canImport(Darwin)
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? Int(info.resident_size) : nil
        #else
        // Linux: the second field of /proc/self/statm is the resident size in pages.
        guard let text = try? String(contentsOfFile: "/proc/self/statm", encoding: .utf8) else { return nil }
        let parts = text.split(separator: " ")
        guard parts.count > 1, let pages = Int(parts[1]) else { return nil }
        return pages * Int(sysconf(Int32(_SC_PAGESIZE)))
        #endif
    }
}
