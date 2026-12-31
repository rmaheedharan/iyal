// R7-08 (FR-DOC-008, FR-WS-007, AC-IO-001): link numbers for the whole workspace, from the link scan that already exists. Read only: no file
// is written. Not the same as the list of files nobody links to (R4-WS-1).
//
// Rules (checked by `LinkStatisticsTests`):
//   - Only links (`[a](b.md)`) and reference definitions (`[1]: b.md`) count. Images do not. Web addresses, mail addresses, `#anchor`-only
//     links, empty links and links that climb out of the workspace are not workspace links.
//   - A link counts only when its target is a file that exists (`existing`). A link to a missing file is in neither number, so a broken
//     link never makes a file look popular. A link to a folder is not counted.
//   - A link from a file to itself (with or without `#fragment`) is ignored.
//   - `linksOut` and `linksIn` count links; `filesIn` counts the different files that link in.
//   - `mostLinked`: files with at least one incoming link, most `linksIn` first, then more `filesIn`, then by path; at most 10.
//   - `noLinksOut`: files (that were scanned) with `linksOut == 0`, by path. A file the scan skipped is not listed.
//   - Paths are compared in canonical (NFC) spelling, as APFS does, and the path in the result is the one in `summaries`.

import Foundation

public enum LinkStatistics {
    public struct FileStat: Sendable, Equatable {
        public let path: String
        public let linksOut: Int
        public let linksIn: Int
        public let filesIn: Int
    }

    public struct Result: Sendable, Equatable {
        /// Every scanned file, by path.
        public let files: [FileStat]
        /// At most 10, the most linked first.
        public let mostLinked: [FileStat]
        public let noLinksOut: [String]
    }

    public static let topCount = 10

    public static func compute(summaries: [DocumentLinks], existing: Set<String>) -> Result {
        let known = Set(existing.map(nfc))
        var out: [String: Int] = [:]
        var inLinks: [String: Int] = [:]
        var inFrom: [String: Set<String>] = [:]
        for doc in summaries where !doc.skipped {
            let me = nfc(doc.path)
            for ref in doc.references where ref.kind == .link || ref.kind == .definition {
                guard case .path(let target, _) = LinkResolver.resolve(ref.destination, from: doc.path) else { continue }
                let key = nfc(target)
                guard key != me, known.contains(key) else { continue }
                out[me, default: 0] += 1
                inLinks[key, default: 0] += 1
                inFrom[key, default: []].insert(me)
            }
        }
        var seen = Set<String>()
        var stats: [FileStat] = []
        for doc in summaries.sorted(by: { $0.path < $1.path }) where !doc.skipped {
            let key = nfc(doc.path)
            guard seen.insert(key).inserted else { continue }
            stats.append(FileStat(path: doc.path, linksOut: out[key] ?? 0, linksIn: inLinks[key] ?? 0, filesIn: inFrom[key]?.count ?? 0))
        }
        let top = stats.filter { $0.linksIn > 0 }.sorted {
            ($0.linksIn, $0.filesIn) != ($1.linksIn, $1.filesIn) ? ($0.linksIn, $0.filesIn) > ($1.linksIn, $1.filesIn) : $0.path < $1.path
        }
        return Result(files: stats, mostLinked: Array(top.prefix(topCount)), noLinksOut: stats.filter { $0.linksOut == 0 }.map(\.path))
    }

    private static func nfc(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }
}
