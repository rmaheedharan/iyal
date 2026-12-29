// FR-DOC-002 / AC-DOC-009: Edit > Transformations > Make Upper Case, Make Lower Case, Capitalize Words. Changes the case
// of the selected text and keeps it selected. Pure text in, one edit out (`FormatEdit`). The text is changed the same
// way on every Mac (no language setting is used); letters without case, such as Tamil, are left as they are. Nothing
// happens when nothing is selected or when the result is the same text.
import Foundation

enum TextTransformer {
    enum Transform: CaseIterable { case upperCase, lowerCase, capitalizeWords }

    static func edit(in ns: NSString, selection: NSRange, transform: Transform) -> FormatEdit? {
        guard selection.location != NSNotFound, selection.location >= 0, selection.length > 0,
              selection.location + selection.length <= ns.length else { return nil }
        let original = ns.substring(with: selection)
        let changed = apply(transform, to: original)
        guard changed != original else { return nil }
        return FormatEdit(range: selection, replacement: changed,
                          selection: NSRange(location: selection.location, length: changed.utf16.count))
    }

    static func apply(_ transform: Transform, to text: String) -> String {
        let posix = Locale(identifier: "en_US_POSIX")
        switch transform {
        case .upperCase: return text.uppercased(with: posix)
        case .lowerCase: return text.lowercased(with: posix)
        case .capitalizeWords: return text.capitalized(with: posix)
        }
    }
}
