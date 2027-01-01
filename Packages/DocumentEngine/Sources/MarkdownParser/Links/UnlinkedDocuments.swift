// R4-WS-1 (FR-DOC-008, AC-WORK-002): which Markdown notes no other note links to. Pure and read only: the caller gives the links
// of every document (`DocumentLinks`); nothing is read, changed or deleted here.
//
// Rules (checked by `UnlinkedDocumentsTests`):
//   - A note is linked when a different note has a link, image or reference definition that resolves to it (`LinkResolver`:
//     `%20`, `./`, `../`, a leading `/` and `#heading` work). A link to itself does not count.
//   - Names are compared as on APFS: canonical Unicode form, any letter case.
//   - `excluding` (for example `README.md` or an index) leaves notes out of the answer, but their links still count: a note
//     that only the index links to is linked.
//   - Hidden notes (a name or folder starting with ".") are not listed.
//   - A note too big to scan makes the answer `incomplete`: the notes it might link to cannot be known. A screen that shows this
//     list must say so when `incomplete` is true.
//   - Known limit: wiki-style links (`[[note]]`) are not read by the link scanner, so a note linked only that way is listed. The
//     list is a suggestion for the person to check, never a list to delete from.

import Foundation

public struct UnlinkedDocumentsResult: Sendable, Equatable {
    /// Workspace paths of the notes nothing links to, sorted.
    public let unlinked: [String]
    /// True when a note could not be scanned; `unlinked` may then hold notes that are linked.
    public let incomplete: Bool
}

public enum UnlinkedDocuments {
    public static func find(summaries: [DocumentLinks], excluding: Set<String> = []) -> UnlinkedDocumentsResult {
        var linkedFrom: [String: Set<String>] = [:]   // folded target -> folded paths of the notes that link to it
        var incomplete = false
        for doc in summaries {
            if doc.skipped { incomplete = true; continue }
            let own = fold(doc.path)
            for reference in doc.references {
                guard case .path(let target, _) = LinkResolver.resolve(reference.destination, from: doc.path) else { continue }
                let key = fold(target)
                if key != own { linkedFrom[key, default: []].insert(own) }
            }
        }
        let skipped = Set(excluding.map(fold))
        var seen = Set<String>()
        var out: [String] = []
        for doc in summaries {
            let key = fold(doc.path)
            guard seen.insert(key).inserted else { continue }
            if doc.path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
            if skipped.contains(key) { continue }
            if linkedFrom[key]?.isEmpty == false { continue }
            out.append(doc.path)
        }
        return UnlinkedDocumentsResult(unlinked: out.sorted(), incomplete: incomplete)
    }

    private static func fold(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
}
