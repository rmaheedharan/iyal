// FR-DOC-008, AC-WORK-007 (UXC-FILEOPS-01 Q3, owner decision of 2026-12-27: ask first, preview, then update links):
// plans and applies the changes to link destinations when files or folders are renamed or moved. Pure: it works on
// bytes and workspace paths, never on the file system.
//
// Flow: `plan` finds every link that must change and returns a preview (document, line, old text, new text). Nothing
// changes yet. After the person agrees, `apply` makes the new bytes of all changed documents at once, or none when any
// document no longer matches the plan. `undo` puts the old bytes back, again all or none. Only the destination bytes
// of a link are replaced; every other byte stays. Text in fenced code (Mermaid included), front matter and code spans
// is not a link (see `LinkScanner`), so it is never changed.
//
// Documents are keyed by their path BEFORE the move. A moved document's own relative links are also planned, since
// they must point to the same files from the new place.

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
    /// A document changed since the plan was made (or is not in the set).
    case documentChanged(String)
}

/// One planned change of one link destination.
public struct PlannedLinkEdit: Sendable, Equatable {
    /// The document before the move.
    public let document: String
    public let line: Int
    public let kind: LinkReference.Kind
    public let oldDestination: String
    public let newDestination: String
    /// Byte range of the old destination in the document before the change.
    public let range: Range<Int>
}

struct Fingerprint: Sendable, Equatable {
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
    public var edits: [PlannedLinkEdit] = []
    /// Documents too big to scan; their links are not judged and not changed. The person must be told.
    public var skippedDocuments: [String] = []
    /// Length and checksum of each changed document as planned. A document that differs at apply time was edited
    /// after the plan (a new link in it would be missed), so the apply stops.
    var fingerprints: [String: Fingerprint] = [:]
    /// Documents that will change, in order.
    public var changedDocuments: [String] { Array(Set(edits.map(\.document))).sorted() }
    public init() {}
}

/// The result of `apply`: the bytes before and after, for each changed document, keyed by path before the move.
public struct LinkRewriteResult: Sendable, Equatable {
    public var before: [String: [UInt8]]
    public var after: [String: [UInt8]]
}

public enum LinkRewrite {
    /// Moves are checked, then every link of every document is read. The documents dictionary holds all candidate
    /// documents (paths before the move). Hidden folders are not given by the caller, so they are not touched.
    public static func plan(moves: [LinkMove], documents: [String: [UInt8]]) throws -> LinkRewritePlan {
        try validate(moves)
        var plan = LinkRewritePlan()
        for path in documents.keys.sorted() {
            guard let bytes = documents[path] else { continue }
            if bytes.count > LinkScanner.maxBytes { plan.skippedDocuments.append(path); continue }
            let newDocument = mapped(path, moves) ?? path
            for ref in LinkScanner.scan(bytes) {
                guard case .path(let target, _) = LinkResolver.resolve(ref.destination, from: path) else { continue }
                let newTarget = mapped(target, moves) ?? target
                // Read from the new place, the same text still reaches the same file: nothing to change.
                if case .path(let again, _) = LinkResolver.resolve(ref.destination, from: newDocument), again == newTarget { continue }
                let text = rebuilt(ref.destination, newDocument: newDocument, newTarget: newTarget)
                if text == ref.destination { continue }
                plan.edits.append(PlannedLinkEdit(document: path, line: ref.line, kind: ref.kind, oldDestination: ref.destination,
                                                  newDestination: text, range: ref.range))
            }
        }
        for path in plan.changedDocuments { if let b = documents[path] { plan.fingerprints[path] = Fingerprint(b) } }
        return plan
    }

    /// New bytes for every changed document. Nothing is returned unless every edit still matches its document.
    public static func apply(_ plan: LinkRewritePlan, to documents: [String: [UInt8]]) throws -> LinkRewriteResult {
        var before: [String: [UInt8]] = [:]
        var after: [String: [UInt8]] = [:]
        for path in plan.changedDocuments {
            guard let bytes = documents[path], plan.fingerprints[path] == Fingerprint(bytes) else { throw LinkRewriteError.documentChanged(path) }
            // Edits in descending order, so earlier ranges stay valid.
            let edits = plan.edits.filter { $0.document == path }.sorted { $0.range.lowerBound > $1.range.lowerBound }
            var out = bytes
            var previousStart = Int.max
            for e in edits {
                guard e.range.upperBound <= previousStart, e.range.upperBound <= out.count,
                      Array(out[e.range]) == Array(e.oldDestination.utf8) else { throw LinkRewriteError.documentChanged(path) }
                out.replaceSubrange(e.range, with: Array(e.newDestination.utf8))
                previousStart = e.range.lowerBound
            }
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

    // MARK: moves

    static func validate(_ moves: [LinkMove]) throws {
        func parts(_ p: String) -> [Substring]? {
            guard !p.isEmpty, !p.contains("\0"), !p.hasPrefix("/") else { return nil }
            let s = p.split(separator: "/", omittingEmptySubsequences: false)
            return s.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) ? nil : s
        }
        for m in moves {
            guard parts(m.from) != nil else { throw LinkRewriteError.invalidPath(m.from) }
            guard parts(m.to) != nil else { throw LinkRewriteError.invalidPath(m.to) }
        }
        func inside(_ a: String, _ b: String) -> Bool { let x = LinkChecker.fold(a), y = LinkChecker.fold(b); return x == y || x.hasPrefix(y + "/") }
        for (i, a) in moves.enumerated() {
            for b in moves[(i + 1)...] {
                if inside(a.from, b.from) || inside(b.from, a.from) { throw LinkRewriteError.overlappingMoves(a.from) }
                if inside(a.to, b.to) || inside(b.to, a.to) { throw LinkRewriteError.collidingDestinations(a.to) }
            }
        }
    }

    /// The new path of `path` when a move covers it (the file itself or a folder above it).
    static func mapped(_ path: String, _ moves: [LinkMove]) -> String? {
        let f = LinkChecker.fold(path)
        for m in moves {
            let from = LinkChecker.fold(m.from)
            if f == from { return m.to }
            if f.hasPrefix(from + "/") {
                // Cut by parts, not by characters: folding can change the length of a name.
                let depth = m.from.split(separator: "/").count
                let rest = path.split(separator: "/", omittingEmptySubsequences: true).dropFirst(depth)
                return ([m.to] + rest.map(String.init)).joined(separator: "/")
            }
        }
        return nil
    }

    /// The destination text for `newTarget` as read from `newDocument`. The part from the first `?` or `#` stays as
    /// written. A destination that began with "/" stays rooted. The path is encoded only where Markdown needs it.
    static func rebuilt(_ old: String, newDocument: String, newTarget: String) -> String {
        let trimmed = old.trimmingASCIISpaces()
        let cut = trimmed.firstIndex(where: { $0 == "?" || $0 == "#" }) ?? trimmed.endIndex
        let suffix = String(trimmed[cut...])
        var path: String
        if trimmed.hasPrefix("/") {
            path = "/" + LinkBuilder.encode(newTarget)
        } else {
            path = LinkBuilder.encode(LinkBuilder.relativePath(from: newDocument, to: newTarget))
            if let first = path.split(separator: "/", omittingEmptySubsequences: false).first, first.contains(":") { path = "./" + path }
        }
        return path + suffix
    }
}
