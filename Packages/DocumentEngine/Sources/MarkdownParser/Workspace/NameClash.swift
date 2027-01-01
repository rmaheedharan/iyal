// R3-WS-2 (AC-WORK-007, FILEOPS-CLASH-001): does a new name for a file or folder clash with a sibling? A Mac disk (APFS, the
// default) treats names that differ only in letter case or in Unicode form (a composed é or e plus an accent) as the same
// name, so "Notes.md" and "notes.md" cannot live in one folder. Pure check: nothing is read or written. The same rule as the
// app's `FileNames.folded`, so the later screen can use this answer in place of its own comparison.
//
// Rules (checked by `NameClashTests`):
//   - The item being renamed or moved is not a clash with itself: pass its current name as `ignoring`. A rename that only
//     changes the case of its own name is allowed.
//   - Any other sibling with the same name, in any case and any Unicode form, is a clash. The most exact kind is reported
//     when several siblings clash, and equal kinds are reported in sorted order, so the answer does not depend on listing order.

import Foundation

public struct NameClash: Sendable, Equatable {
    public enum Kind: Int, Sendable, Equatable, Comparable {
        /// The very same name.
        case exact
        /// The same letters in another Unicode form (for example `é` composed and `é` as e plus an accent).
        case unicodeForm
        /// The same letters in another case (`Notes.md` and `notes.md`).
        case caseOnly
        /// Both differ.
        case caseAndUnicodeForm

        public static func < (a: Kind, b: Kind) -> Bool { a.rawValue < b.rawValue }
    }

    /// The sibling that has the name already.
    public let existing: String
    public let kind: Kind

    /// `name`: the name to give. `siblings`: the names in the target folder. `ignoring`: the current name of the item that
    /// is renamed or moved inside this folder (it never clashes with itself).
    public static func find(_ name: String, among siblings: [String], ignoring own: String? = nil) -> NameClash? {
        var best: NameClash?
        for sibling in siblings.sorted() {
            if let own, sameScalars(sibling, own) { continue }
            guard let kind = kind(of: name, sibling) else { continue }
            if best == nil || kind < best!.kind { best = NameClash(existing: sibling, kind: kind) }
        }
        return best
    }

    static func kind(of a: String, _ b: String) -> Kind? {
        // Swift's `==` on String treats canonically equal text as equal, so the scalars are compared here.
        if sameScalars(a, b) { return .exact }
        if sameScalars(a.precomposedStringWithCanonicalMapping, b.precomposedStringWithCanonicalMapping) { return .unicodeForm }
        if sameScalars(a.lowercased(), b.lowercased()) { return .caseOnly }
        return sameScalars(folded(a), folded(b)) ? .caseAndUnicodeForm : nil
    }

    static func sameScalars(_ a: String, _ b: String) -> Bool { a.unicodeScalars.elementsEqual(b.unicodeScalars) }

    /// The same form as `FileNames.folded` in the app.
    static func folded(_ name: String) -> String {
        name.folding(options: [.caseInsensitive], locale: nil).decomposedStringWithCanonicalMapping
    }
}
