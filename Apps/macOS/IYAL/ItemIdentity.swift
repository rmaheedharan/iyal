// Which file or folder it is, not only where it is: the device and inode number (SHIP-12-F10, Yazhini). Undo and redo
// of a file action check it, so a different item that now has the old name is never moved, trashed or restored by
// mistake. A link is identified as itself, never its target. Nothing is stored in the workspace.
//
// Known limit (Yazhini, check then act): the check and the rename that follows are two steps, so another program can
// swap the item between them. The rename itself never replaces anything (RENAME_EXCL, and a Trash restore is refused
// when the name is taken), so the worst case is that the swapped item is moved: it is never overwritten or deleted.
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

    /// True only when the item at `url` is the recorded one. Nothing recorded (the item could not be read) is a
    /// "no": undo and redo fail closed instead of trusting the path alone.
    static func holds(_ expected: ItemIdentity?, at url: URL) -> Bool {
        guard let expected else { return false }
        return of(url) == expected
    }
}
