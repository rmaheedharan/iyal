// R5-08 (FR-WS-003, AC-WORK-007): the name of a duplicate. "note.md" gives "note copy.md", then "note copy 2.md", "note copy 3.md".
// Duplicating a copy does not stack the word: "note copy.md" gives "note copy 2.md" (as Finder does). A name that starts with
// a dot and has no other dot (".gitignore") has no extension, so it gives ".gitignore copy". Pure: nothing is read or written.
// Names are compared the way a Mac disk does: ignoring letter case and Unicode form.

import Foundation

public enum CopyName {
    /// The highest number tried; after this the caller reports "too many copies".
    public static let maxNumber = 9_999

    /// The same rule as the app's `FileNames.folded`: case and Unicode form do not matter.
    public static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: nil).decomposedStringWithCanonicalMapping
    }

    /// The copy name for `original` with `number` (1 = "name copy", 2 = "name copy 2", ...).
    public static func name(for original: String, isFolder: Bool, number: Int) -> String {
        let (stem, suffix) = split(original, isFolder: isFolder)
        let base = baseStem(stem)
        return number <= 1 ? "\(base) copy\(suffix)" : "\(base) copy \(number)\(suffix)"
    }

    /// The first copy name that no sibling has. `siblings` are the names in the folder (any case or form).
    /// Returns nil when 9,999 copies exist.
    public static func first(for original: String, isFolder: Bool, siblings: some Sequence<String>) -> String? {
        let taken = Set(siblings.map(folded))
        for number in 1...maxNumber {
            let candidate = name(for: original, isFolder: isFolder, number: number)
            if !taken.contains(folded(candidate)) { return candidate }
        }
        return nil
    }

    /// Splits a name into stem and ".ext". A folder, a name without a dot, or a name whose only dot is the first
    /// character has no extension.
    private static func split(_ name: String, isFolder: Bool) -> (String, String) {
        guard !isFolder, let dot = name.lastIndex(of: "."), dot != name.startIndex,
              name.index(after: dot) != name.endIndex else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }

    /// "note copy" and "note copy 7" give "note"; any other stem is unchanged. "copy" alone is not a copy of nothing.
    private static func baseStem(_ stem: String) -> String {
        var words = stem.split(separator: " ", omittingEmptySubsequences: false)
        if words.count >= 3, let last = words.last, last.allSatisfy(\.isASCII), last.allSatisfy(\.isNumber),
           words[words.count - 2] == "copy" {
            words.removeLast(2)
        } else if words.count >= 2, words.last == "copy" {
            words.removeLast()
        } else {
            return stem
        }
        let base = words.joined(separator: " ")
        return base.isEmpty ? stem : base
    }
}
