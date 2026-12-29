// FR-DOC-008, AC-WORK-007 (UXC-FILEOPS-01 Q3, owner decision FILEOPS-LINKS-002 of 2026-12-27: ask first, preview, then
// update links): plans and applies the changes to link destinations when files or folders are renamed or moved. Pure:
// it works on bytes and workspace paths, never on the file system.
//
// Flow: `plan` finds every link that must change and returns a preview (document, line, old text, new text). Nothing
// changes yet. After the person agrees, `apply` makes the new bytes of all changed documents at once, or none when any
// changed document is not the one that was planned. `undo` puts the old bytes back, again all or none. Only the
// destination bytes of a link are replaced; every other byte stays, also bytes that are not valid UTF-8.
//
// What is NOT changed, and is said so in the plan:
//   - text in fenced code (Mermaid included), front matter and code spans: not links (see `LinkScanner`);
//   - a link on an indented line (4 spaces or a tab) that is not a list item: it may be indented code or a list continuation, so
//     it is listed in `notChanged` and the person decides by hand;
//   - a destination with a backslash before `?` or `#`: odd escape, listed in `notChanged`;
//   - links that leave the workspace, web addresses, mail addresses and `#anchor` links;
//   - HTML `href` and `src` attributes: they are only counted (`unseenLinks`), so the sheet can say "N links were not checked".
//
// Documents are keyed by their path BEFORE the move. A moved document's own relative links are also planned, since
// they must point to the same files from the new place. Documents without an edit are not fingerprinted: a change in
// them after the plan does not matter, because nothing in them is written.
//
// Cost: moves are indexed and names are folded once; the work is linear in the size of the documents. At most 1,000
// moves and 100,000 edits per plan; more is refused with a clear error.

/// One rename or move: workspace paths without a leading "/". A folder move also moves everything inside it.
public struct LinkMove: Sendable, Equatable {
    public let from: String
    public let to: String
    public init(from: String, to: String) { self.from = from; self.to = to }
}

public enum LinkRewriteError: Error, Sendable, Equatable {
    /// A path is empty, has `.` or `..` parts, or a NUL.
    case invalidPath(String)
    /// The same source is moved twice, or one source is inside another moved source.
    case overlappingMoves(String)
    /// Two moves end at the same place, or one ends inside another's destination.
    case collidingDestinations(String)
    /// More moves than `LinkRewrite.maxMoves`.
    case tooManyMoves(Int)
    /// More link changes than `LinkRewrite.maxEdits`. Nothing is planned; the person is told to move fewer files.
    case tooManyEdits(Int)
    /// A document changed since the plan was made (or is not in the set).
    case documentChanged(String)
    /// More document bytes than `LinkRewrite.maxTotalBytes` to read in one plan.
    case tooMuchData
    /// The caller asked to stop.
    case cancelled
}

/// One planned change of one link destination.
public struct PlannedLinkEdit: Sendable, Equatable {
    /// The document before the move.
    public let document: String
    public let line: Int
    public let kind: LinkReference.Kind
    /// For the preview. The bytes below are the truth.
    public let oldDestination: String
    public let newDestination: String
    /// The destination exactly as it is in the document, and what replaces it.
    public let oldBytes: [UInt8]
    public let newBytes: [UInt8]
    /// Byte range of the old destination in the document before the change.
    public let range: Range<Int>
}

/// A link that was found but is not changed, with the reason, so that the person can look at it.
public struct UnchangedLink: Sendable, Equatable {
    public enum Reason: String, Sendable, Equatable { case indentedLine, oddEscape }
    public let document: String
    public let line: Int
    public let destination: String
    public let reason: Reason
}

struct Fingerprint: Sendable, Equatable, Codable {
    let count: Int
    let hash: UInt64
    init(_ bytes: [UInt8]) {
        count = bytes.count
        var h: UInt64 = 0xcbf29ce484222325
        for b in bytes { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        hash = h
    }
}

public struct LinkRewritePlan: Sendable, Equatable {
    /// Edits per document (path before the move), each list in document order.
    public var editsByDocument: [String: [PlannedLinkEdit]] = [:]
    /// All edits, by document name and then position.
    public var edits: [PlannedLinkEdit] { changedDocuments.flatMap { editsByDocument[$0] ?? [] } }
    /// Documents too big to scan; their links are not judged and not changed. The person must be told.
    public var skippedDocuments: [String] = []
    /// Links that were found and left alone (the first `LinkRewrite.maxListed`), and how many there are in all.
    public var notChanged: [UnchangedLink] = []
    public var notChangedCount = 0
    /// Per document: HTML `href` and `src` attributes, which are not read. "N links were not checked."
    public var unseenLinks: [String: Int] = [:]
    public var unseenLinkCount: Int { unseenLinks.values.reduce(0, +) }
    /// Documents that will change, in order.
    public var changedDocuments: [String] { editsByDocument.filter { !$0.value.isEmpty }.keys.sorted() }
    public var editCount: Int { editsByDocument.values.reduce(0) { $0 + $1.count } }
    /// Length and checksum of each changed document as planned. A changed document that differs at apply time was
    /// edited after the plan (a new link in it would be missed), so the apply stops.
    var fingerprints: [String: Fingerprint] = [:]
    public init() {}
}

/// The result of `apply`: the bytes before and after, for each changed document, keyed by path before the move.
public struct LinkRewriteResult: Sendable, Equatable {
    public var before: [String: [UInt8]]
    public var after: [String: [UInt8]]
}

public enum LinkRewrite {
    public static let maxMoves = 1000
    public static let maxEdits = 100_000
    public static let maxListed = 1000
    /// All documents together. A bigger workspace is planned in parts or refused.
    public static let maxTotalBytes = 512 * 1024 * 1024

    /// Moves are checked, then every link of every document is read. The documents dictionary holds all candidate
    /// documents (paths before the move). Hidden folders are not given by the caller, so they are not touched.
    public static func plan(moves: [LinkMove], documents: [String: [UInt8]], isCancelled: () -> Bool = { false }) throws -> LinkRewritePlan {
        let index = try MoveIndex(moves)
        var plan = LinkRewritePlan()
        var total = 0
        var bytesRead = 0
        for path in documents.keys.sorted() {
            if isCancelled() { throw LinkRewriteError.cancelled }
            guard let bytes = documents[path] else { continue }
            bytesRead += bytes.count
            if bytesRead > maxTotalBytes { throw LinkRewriteError.tooMuchData }
            if bytes.count > LinkScanner.maxBytes { plan.skippedDocuments.append(path); continue }
            let newDocument = index.mapped(path) ?? path
            var edits: [PlannedLinkEdit] = []
            var lineStarts: [Int]?
            // The same destination written again in one document gets the same answer, so it is worked out once.
            var memo: [[UInt8]: Decision] = [:]
            for ref in LinkScanner.scan(bytes) {
                let raw = Array(bytes[ref.range])
                let decision: Decision
                if let known = memo[raw] { decision = known } else {
                    decision = decide(raw, document: path, newDocument: newDocument, index: index)
                    if memo.count < 100_000 { memo[raw] = decision }
                }
                let newBytes: [UInt8]
                switch decision {
                case .skip: continue
                case .oddEscape: note(&plan, path, ref, .oddEscape); continue
                case .change(let b): newBytes = b
                }
                if startsIndented(bytes, at: ref.range.lowerBound, lineStarts: &lineStarts) { note(&plan, path, ref, .indentedLine); continue }
                total += 1
                if total % 1024 == 0, isCancelled() { throw LinkRewriteError.cancelled }
                if total > maxEdits { throw LinkRewriteError.tooManyEdits(maxEdits) }
                edits.append(PlannedLinkEdit(document: path, line: ref.line, kind: ref.kind,
                                             oldDestination: String(decoding: raw, as: UTF8.self),
                                             newDestination: String(decoding: newBytes, as: UTF8.self),
                                             oldBytes: raw, newBytes: newBytes, range: ref.range))
            }
            let unseen = countHTMLAttributes(bytes)
            if unseen > 0 { plan.unseenLinks[path] = unseen }
            if !edits.isEmpty {
                plan.editsByDocument[path] = edits
                plan.fingerprints[path] = Fingerprint(bytes)
            }
        }
        return plan
    }

    enum Decision { case skip, oddEscape, change([UInt8]) }

    /// What to do with one destination as written in `document`, which moves to `newDocument`.
    private static func decide(_ raw: [UInt8], document: String, newDocument: String, index: MoveIndex) -> Decision {
        let cleaned = unescape(String(decoding: raw, as: UTF8.self))
        guard case .path(let target, _) = LinkResolver.resolve(cleaned, from: document) else { return .skip }
        let newTarget = index.mapped(target) ?? target
        // Read from the new place, the same text still reaches the same file: nothing to change.
        if case .path(let again, _) = LinkResolver.resolve(cleaned, from: newDocument), again == newTarget { return .skip }
        if hasOddEscape(raw) { return .oddEscape }
        let newBytes = rebuilt(raw, newDocument: newDocument, newTarget: newTarget)
        return newBytes == raw ? .skip : .change(newBytes)
    }

    /// New bytes for every changed document, built in one pass over each. Nothing is returned unless every changed
    /// document is exactly the one that was planned.
    public static func apply(_ plan: LinkRewritePlan, to documents: [String: [UInt8]]) throws -> LinkRewriteResult {
        var before: [String: [UInt8]] = [:]
        var after: [String: [UInt8]] = [:]
        for path in plan.changedDocuments {
            guard let bytes = documents[path], plan.fingerprints[path] == Fingerprint(bytes),
                  let edits = plan.editsByDocument[path] else { throw LinkRewriteError.documentChanged(path) }
            var out: [UInt8] = []
            out.reserveCapacity(bytes.count + 64)
            var position = 0
            for e in edits {
                guard e.range.lowerBound >= position, e.range.upperBound <= bytes.count,
                      bytes[e.range].elementsEqual(e.oldBytes) else { throw LinkRewriteError.documentChanged(path) }
                out.append(contentsOf: bytes[position..<e.range.lowerBound])
                out.append(contentsOf: e.newBytes)
                position = e.range.upperBound
            }
            out.append(contentsOf: bytes[position...])
            before[path] = bytes
            after[path] = out
        }
        return LinkRewriteResult(before: before, after: after)
    }

    /// The old bytes again, for one undo. Nothing is returned unless every document still holds exactly the
    /// bytes that `apply` made.
    public static func undo(_ result: LinkRewriteResult, current documents: [String: [UInt8]]) throws -> [String: [UInt8]] {
        for (path, after) in result.after where documents[path] != after { throw LinkRewriteError.documentChanged(path) }
        return result.before
    }

    // MARK: reading links

    private static func note(_ plan: inout LinkRewritePlan, _ document: String, _ ref: LinkReference, _ reason: UnchangedLink.Reason) {
        plan.notChangedCount += 1
        if plan.notChanged.count < maxListed {
            plan.notChanged.append(UnchangedLink(document: document, line: ref.line, destination: ref.destination, reason: reason))
        }
    }

    /// A backslash escapes a punctuation character: `my\_file.md` is `my_file.md`.
    static func unescape(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        var it = s.makeIterator()
        while let c = it.next() {
            if c == "\\", let n = it.next() {
                if n.isASCII, n.isPunctuation || n.isSymbol { out.append(n) } else { out.append(c); out.append(n) }
            } else { out.append(c) }
        }
        return out
    }

    /// A backslash before `?` or `#` changes where the path ends, so the suffix cannot be cut safely.
    static func hasOddEscape(_ raw: [UInt8]) -> Bool {
        var i = 0
        while i + 1 < raw.count {
            if raw[i] == 0x5C {
                if raw[i + 1] == 0x3F || raw[i + 1] == 0x23 { return true }
                i += 2
            } else { i += 1 }
        }
        return false
    }

    /// The link is on a line that begins with 4 or more columns of spaces or tabs (indented code, or a list
    /// continuation). It is left alone and listed. Line starts are found once per document and searched by halving,
    /// so a document of one very long line costs no more than any other.
    static func startsIndented(_ bytes: [UInt8], at offset: Int, lineStarts: inout [Int]?) -> Bool {
        if lineStarts == nil {
            var starts = [0]
            for (i, b) in bytes.enumerated() where b == 0x0A { starts.append(i + 1) }
            lineStarts = starts
        }
        var lo = 0, hi = lineStarts!.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts![mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        var columns = 0
        var p = lineStarts![lo]
        while p < offset, bytes[p] == 0x20 || bytes[p] == 0x09 {
            columns += bytes[p] == 0x09 ? 4 : 1
            p += 1
        }
        guard columns >= 4 else { return false }
        // A nested list item or a table of contents is a real link line, not code.
        return !startsListItem(bytes, from: p)
    }

    /// `- `, `* `, `+ ` or `12. ` / `12) ` (also `-` alone at the end of the line).
    static func startsListItem(_ bytes: [UInt8], from p: Int) -> Bool {
        guard p < bytes.count else { return false }
        func spaceAfter(_ i: Int) -> Bool { i >= bytes.count || bytes[i] == 0x20 || bytes[i] == 0x09 || bytes[i] == 0x0A || bytes[i] == 0x0D }
        if bytes[p] == 0x2D || bytes[p] == 0x2A || bytes[p] == 0x2B { return spaceAfter(p + 1) }
        var q = p
        while q < bytes.count, bytes[q] >= 0x30, bytes[q] <= 0x39, q - p < 9 { q += 1 }
        return q > p && q < bytes.count && (bytes[q] == 0x2E || bytes[q] == 0x29) && spaceAfter(q + 1)
    }

    /// Counts `href=` and `src=` outside code, front matter and code spans (HTML links are not read by the scanner).
    static func countHTMLAttributes(_ bytes: [UInt8]) -> Int {
        // Most documents have none: one cheap pass finds out before the code masking is paid for.
        var maybe = false
        var k = 3
        while k < bytes.count {
            if bytes[k] == 0x3D, (bytes[k - 1] | 0x20 == 0x66 && bytes[k - 2] | 0x20 == 0x65) || (bytes[k - 1] | 0x20 == 0x63 && bytes[k - 2] | 0x20 == 0x72) { maybe = true; break }
            k += 1
        }
        guard maybe else { return 0 }
        let text = LinkScanner.mask(bytes)
        func lower(_ i: Int) -> UInt8 { text[i] | 0x20 }
        var count = 0
        var i = 0
        while i + 4 < text.count {
            let c = lower(i)
            let href = c == 0x68 && i + 5 < text.count && lower(i + 1) == 0x72 && lower(i + 2) == 0x65 && lower(i + 3) == 0x66 && text[i + 4] == 0x3D
            let src = c == 0x73 && lower(i + 1) == 0x72 && lower(i + 2) == 0x63 && text[i + 3] == 0x3D
            if href || src, i == 0 || text[i - 1] == 0x20 || text[i - 1] == 0x0A || text[i - 1] == 0x09 { count += 1 }
            i += 1
        }
        return count
    }

    // MARK: moves

    /// The checked moves, folded once, with a table for the exact match and the walk up through folders.
    struct MoveIndex {
        private var byFrom: [String: String] = [:]   // folded source -> new path

        init(_ moves: [LinkMove]) throws {
            guard moves.count <= LinkRewrite.maxMoves else { throw LinkRewriteError.tooManyMoves(LinkRewrite.maxMoves) }
            func valid(_ p: String) -> Bool {
                guard !p.isEmpty, !p.contains("\0"), !p.hasPrefix("/") else { return false }
                return !p.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
            }
            for m in moves {
                guard valid(m.from) else { throw LinkRewriteError.invalidPath(m.from) }
                guard valid(m.to) else { throw LinkRewriteError.invalidPath(m.to) }
            }
            // Equal or nested paths, found with sets of folded folder prefixes in linear time.
            func check(_ paths: [String], _ error: (String) -> LinkRewriteError) throws {
                let folded = paths.map { LinkChecker.fold($0) }
                var whole = Set<String>(), folders = Set<String>()
                for (n, f) in folded.enumerated() {
                    if whole.contains(f) || folders.contains(f) { throw error(paths[n]) }
                    var prefix = ""
                    let parts = f.split(separator: "/")
                    for part in parts.dropLast() {
                        prefix = prefix.isEmpty ? String(part) : prefix + "/" + part
                        if whole.contains(prefix) { throw error(paths[n]) }
                    }
                    whole.insert(f)
                    prefix = ""
                    for part in parts.dropLast() { prefix = prefix.isEmpty ? String(part) : prefix + "/" + part; folders.insert(prefix) }
                }
            }
            try check(moves.map(\.from)) { .overlappingMoves($0) }
            try check(moves.map(\.to)) { .collidingDestinations($0) }
            for m in moves { byFrom[LinkChecker.fold(m.from)] = m.to }
        }

        /// The new path of `path` when a move covers it (the file itself or a folder above it).
        func mapped(_ path: String) -> String? {
            if byFrom.isEmpty { return nil }
            let parts = path.split(separator: "/", omittingEmptySubsequences: true)
            var prefix = ""
            for (i, part) in parts.enumerated() {
                let f = LinkChecker.fold(String(part))
                prefix = prefix.isEmpty ? f : prefix + "/" + f
                if let to = byFrom[prefix] {
                    // Cut by parts, not by characters: folding can change the length of a name.
                    return ([to] + parts[(i + 1)...].map(String.init)).joined(separator: "/")
                }
            }
            return nil
        }
    }

    /// The destination bytes for `newTarget` as read from `newDocument`. The part from the first `?` or `#` stays as
    /// written, byte for byte. A destination that began with "/" stays rooted, and one that ended with "/" keeps it.
    /// The path is encoded only where Markdown needs it, and `|` too (a table cell would end there).
    static func rebuilt(_ raw: [UInt8], newDocument: String, newTarget: String) -> [UInt8] {
        var start = 0, end = raw.count
        while start < end, raw[start] == 0x20 { start += 1 }
        while end > start, raw[end - 1] == 0x20 { end -= 1 }
        let body = raw[start..<end]
        let cut = body.firstIndex(where: { $0 == 0x3F || $0 == 0x23 }) ?? body.endIndex
        let pathPart = body[body.startIndex..<cut]
        let suffix = Array(body[cut...])
        var path: String
        if pathPart.first == 0x2F {
            path = "/" + LinkBuilder.encode(newTarget)
        } else {
            path = LinkBuilder.encode(LinkBuilder.relativePath(from: newDocument, to: newTarget))
            if let first = path.split(separator: "/", omittingEmptySubsequences: false).first, first.contains(":") { path = "./" + path }
        }
        if pathPart.last == 0x2F, !path.hasSuffix("/") { path += "/" }
        path = path.split(separator: "|", omittingEmptySubsequences: false).joined(separator: "%7C")
        return Array(raw[0..<start]) + Array(path.utf8) + suffix + Array(raw[end...])
    }
}
