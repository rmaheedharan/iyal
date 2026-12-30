// REL-1226-F1-F1 (UXC-QUIT-01-D03): after "Quit Anyway" a hung save can leave its temporary copy behind. Safe save stages the new
// text in the system's own temporary item folder, never in the workspace, so only the system's temporary folder holds it. On the
// next launch the app removes the folders that its own earlier saves left there. This file decides, without touching a disk,
// which entries of that folder are such leftovers.
//
// Rules (checked by `StaleStagingFoldersTests`):
//   - Only a real folder (not a link, not a file) whose name starts with the app's own prefix is chosen.
//   - Only a folder that nothing has touched for `minimumAge` seconds is chosen (`ageSeconds` is the age of the newest change in
//     the folder or in what it holds), so the save of another running copy of the app is never taken away.
//   - A name that is only the prefix, or has a path part in it, is never chosen.

import Foundation

public struct StagingEntry: Sendable, Equatable {
    public let name: String
    public let isFolder: Bool
    public let isLink: Bool
    /// Seconds since the folder, or anything directly in it, last changed (the newest of them).
    public let ageSeconds: Double

    public init(name: String, isFolder: Bool, isLink: Bool, ageSeconds: Double) {
        self.name = name; self.isFolder = isFolder; self.isLink = isLink; self.ageSeconds = ageSeconds
    }
}

public enum StaleStagingFolders {
    /// Five minutes: longer than any save, shorter than the next launch.
    public static let defaultMinimumAge: Double = 300

    /// The names to remove, sorted.
    public static func select(from entries: [StagingEntry], prefix: String, minimumAge: Double = StaleStagingFolders.defaultMinimumAge) -> [String] {
        guard !prefix.isEmpty else { return [] }
        return entries.filter { entry in
            entry.isFolder && !entry.isLink
                && entry.name.hasPrefix(prefix) && entry.name.count > prefix.count
                && !entry.name.contains("/") && !entry.name.contains("\0")
                && entry.ageSeconds >= minimumAge
        }.map(\.name).sorted()
    }

    /// The part of a staging folder's name that every folder of this app shares: everything up to and including the last "_"
    /// (for a name like `NSIRD_IYAL_a1B2c3` the prefix is `NSIRD_IYAL_`). Nil unless the name is in the system's own shape:
    /// it starts with `NSIRD_`, then a non-empty app name, then `_`, then the random part. If the system ever changes the shape,
    /// nothing is swept (a prefix like `NSIRD_` alone could match other apps).
    public static func prefix(ofStagingName name: String) -> String? {
        guard name.hasPrefix("NSIRD_"), let underscore = name.lastIndex(of: "_"), name.index(after: underscore) != name.endIndex else { return nil }
        let prefix = String(name[...underscore])
        let app = prefix.dropFirst("NSIRD_".count).dropLast()
        guard !app.isEmpty else { return nil }
        return prefix
    }
}
