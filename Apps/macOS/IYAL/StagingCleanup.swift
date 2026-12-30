// REL-1226-F1-F1 (UXC-QUIT-01-D03): removes the temporary save folders that an earlier run of the app left in the system's
// temporary folder (a save dropped by "Quit Anyway"). Safe save never stages in the workspace, so nothing is cleaned there. The
// choice of what to remove is `StaleStagingFolders` (Linux tests); this file only reads the folder and removes what it chose.
//
// Known limit: only the system's main temporary folder is looked at. A save to another disk stages on that disk, and a leftover
// there is not found (it is hidden on that disk and the system removes it in time).
import Foundation
import MarkdownParser

enum StagingCleanup {
    /// Blocking: call it off the main thread. Returns the names that were removed.
    @discardableResult
    static func sweep(fileManager: FileManager = .default, now: Date = Date(), minimumAge: Double = StaleStagingFolders.defaultMinimumAge) -> [String] {
        // The system names its staging folders itself. Ask for one, learn the name pattern and the parent, then remove it.
        guard let probe = try? fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                               appropriateFor: URL(fileURLWithPath: NSTemporaryDirectory()), create: true) else { return [] }
        let parent = probe.deletingLastPathComponent()
        try? fileManager.removeItem(at: probe)
        guard let prefix = StaleStagingFolders.prefix(ofStagingName: probe.lastPathComponent),
              let names = try? fileManager.contentsOfDirectory(atPath: parent.path) else { return [] }
        let entries: [StagingEntry] = names.compactMap { name in
            guard name.hasPrefix(prefix) else { return nil }
            var info = stat()
            guard lstat(parent.appendingPathComponent(name).path, &info) == 0 else { return nil }
            let kind = info.st_mode & S_IFMT
            let modified = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000
            return StagingEntry(name: name, isFolder: kind == S_IFDIR, isLink: kind == S_IFLNK, ageSeconds: now.timeIntervalSince1970 - modified)
        }
        var removed: [String] = []
        for name in StaleStagingFolders.select(from: entries, prefix: prefix, minimumAge: minimumAge) {
            if (try? fileManager.removeItem(at: parent.appendingPathComponent(name))) != nil { removed.append(name) }
        }
        return removed
    }
}
