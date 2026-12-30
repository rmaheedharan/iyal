// R3-UI-3 (UXC-SHELL-01-S23, FR-WS-002, AC-WORK-002): the text of Copy Path and Copy Relative Path. Pure: builds a string, touches no file.
//
// Rules:
//   - The relative path starts below the workspace folder, uses "/", has no leading slash, and never holds the home folder
//     or any folder above the workspace.
//   - A file outside the workspace (or the workspace folder itself) has no relative path: the answer is nil.
//   - Names are kept as they are: spaces, Tamil and emoji stay whole, and "." and ".." parts are settled first.
import Foundation

enum FilePathText {
    /// The path of `file` below `root`, or nil when `file` is the folder itself or is not inside it.
    static func relativePath(of file: URL, in root: URL) -> String? {
        let base = components(root)
        let target = components(file)
        guard target.count > base.count, Array(target.prefix(base.count)) == base else { return nil }
        return target.dropFirst(base.count).joined(separator: "/")
    }

    /// The full path, as the system writes it.
    static func absolutePath(of file: URL) -> String { file.standardizedFileURL.path }

    /// Name parts without "." and ".." (settled), without the empty parts and without the leading "private" the system adds
    /// for temporary folders. Names are compared in their composed form, so a precomposed and a combined spelling match.
    private static func components(_ url: URL) -> [String] {
        var parts: [String] = []
        for part in url.path.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { if !parts.isEmpty { parts.removeLast() }; continue }
            parts.append(String(part).precomposedStringWithCanonicalMapping)
        }
        if parts.first == "private" { parts.removeFirst() }
        return parts
    }
}
