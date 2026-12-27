// Which file or folder it is, not only where it is: the device and inode number (SHIP-12-F10, Yazhini). Undo and redo
// of a file action check it, so a different item that now has the old name is never moved, trashed or restored by
// mistake. A link is identified as itself, never its target. Nothing is stored in the workspace.
import Foundation

struct ItemIdentity: Equatable, Sendable {
    let device: Int64
    let inode: UInt64

    /// The identity of the item at `url`, or nil when nothing is there or it cannot be read.
    static func of(_ url: URL) -> ItemIdentity? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        return ItemIdentity(device: Int64(info.st_dev), inode: UInt64(info.st_ino))
    }

    /// True when nothing was recorded (the older path-only check applies), or when the item at `url` is the recorded one.
    static func holds(_ expected: ItemIdentity?, at url: URL) -> Bool {
        guard let expected else { return true }
        return of(url) == expected
    }
}
