// L15: when a clean open document is read again from disk (a link update, a reload), the window keeps the place
// the user was reading if the text above that place did not change. Pure rules; the editor applies them.
import Foundation

enum ReloadPosition {
    /// How many UTF-16 units at the start of both texts are the same.
    static func commonPrefixLength(_ old: String, _ new: String) -> Int {
        var a = old.utf16.makeIterator()
        var b = new.utf16.makeIterator()
        var count = 0
        while let x = a.next(), let y = b.next(), x == y { count += 1 }
        return count
    }

    /// True when the first visible character (`topOffset`, UTF-16) lies inside the unchanged start of the text, so the
    /// scroll position still shows the same words. A different file (nothing in common) never keeps the position.
    static func keepsScroll(old: String, new: String, topOffset: Int) -> Bool {
        guard !old.isEmpty, !new.isEmpty else { return false }
        return topOffset <= commonPrefixLength(old, new)
    }
}
