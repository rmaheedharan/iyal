import Foundation

/// How many names a file has (HARDLINK-001, M1-24-F1). A save replaces the file with a new one, so every other name
/// of a file with more than one name keeps the old bytes. The app saves as usual and shows a warning (owner decision:
/// warn, never refuse). Looking never opens or changes the file, and never follows a link at the path.
public enum HardLinks {
    /// The link count of an ordinary file at `path`, or nil when there is no ordinary file there (missing, a
    /// folder, a symlink, a device) or it cannot be looked at.
    public static func linkCount(atPath path: String) -> Int? {
        var info = stat()
        guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        return Int(info.st_nlink)
    }

    /// True when a save over this file would split a hard link.
    public static func saveWouldSplit(atPath path: String) -> Bool { (linkCount(atPath: path) ?? 1) > 1 }

    /// The warning text shown after a save that split a hard link. Plain words, no path.
    public static let warning = "This file has other names (hard links). The save made a new file, so the other names still hold the old text."
}
