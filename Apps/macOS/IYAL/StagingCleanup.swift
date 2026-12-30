// REL-1226-F1-F1 (UXC-QUIT-01-D03): removes the temporary save folders that an earlier run of the app left in the system's
// temporary folder (a save dropped by "Quit Anyway"). Safe save never stages in the workspace, so nothing is cleaned there. The
// choice of what to remove is `StaleStagingFolders` (Linux tests); this file only reads the folder and removes what it chose.
//
// Because it deletes folders, it has hard guards:
//   - It runs only when the system's staging parent is a folder named `TemporaryItems` and the probe's name has the system's own
//     shape (`NSIRD_<app>_<random>`); otherwise nothing is swept.
//   - It does not run while another copy of the app is running (its save may be in progress there).
//   - A folder counts as old by its newest change, the folder's own or any item directly in it: writing into a file in the folder
//     does not change the folder's own date, but it does change the file's.
//   - Links and plain files are never removed or followed.
//
// Known limit: only the system's main temporary folder is looked at. A save to another disk stages on that disk; a leftover
// there is not found (it is hidden on that disk and the system removes it in time).
import AppKit
import Foundation
import MarkdownParser

enum StagingCleanup {
    /// Another copy of this app is running (this process is not counted).
    static func anotherCopyIsRunning() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return true }   // unknown: be careful and do not sweep
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0.processIdentifier != me }
    }

    /// Blocking: call it off the main thread. Returns the names that were removed. `copyRunning` is a seam for tests.
    @discardableResult
    static func sweep(fileManager: FileManager = .default, now: Date = Date(), minimumAge: Double = StaleStagingFolders.defaultMinimumAge,
                      copyRunning: () -> Bool = StagingCleanup.anotherCopyIsRunning) -> [String] {
        if copyRunning() { return [] }
        // The system names its staging folders itself. Ask for one, learn the name pattern and the parent, then remove it.
        guard let probe = try? fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                               appropriateFor: URL(fileURLWithPath: NSTemporaryDirectory()), create: true) else { return [] }
        let parent = probe.deletingLastPathComponent()
        try? fileManager.removeItem(at: probe)
        guard parent.lastPathComponent == "TemporaryItems",
              let prefix = StaleStagingFolders.prefix(ofStagingName: probe.lastPathComponent),
              let names = try? fileManager.contentsOfDirectory(atPath: parent.path) else { return [] }
        let entries: [StagingEntry] = names.compactMap { name in
            guard name.hasPrefix(prefix) else { return nil }
            let path = parent.appendingPathComponent(name).path
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            let kind = info.st_mode & S_IFMT
            var newest = modified(info)
            if kind == S_IFDIR, let children = try? fileManager.contentsOfDirectory(atPath: path) {
                for child in children {
                    var childInfo = stat()
                    if lstat(path + "/" + child, &childInfo) == 0 { newest = max(newest, modified(childInfo)) }
                }
            }
            return StagingEntry(name: name, isFolder: kind == S_IFDIR, isLink: kind == S_IFLNK, ageSeconds: now.timeIntervalSince1970 - newest)
        }
        var removed: [String] = []
        for name in StaleStagingFolders.select(from: entries, prefix: prefix, minimumAge: minimumAge) {
            if (try? fileManager.removeItem(at: parent.appendingPathComponent(name))) != nil { removed.append(name) }
        }
        return removed
    }

    private static func modified(_ info: stat) -> Double {
        Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1_000_000_000
    }
}
