// NEXT-01 (FR-AI-003, FR-AI-004; AC-AI-007 to AC-AI-011): an AI change to a document is a typed proposal, never a
// direct write. A model answers in one strict JSON shape; this file checks it, finds each change in the document
// and turns the proposal into hunks that a person can read, accept or reject one by one. Nothing here touches a
// file, a network or the editor. `ProposalApply.swift` applies the accepted hunks.
//
// The shape (every other key, type or value is refused, the whole proposal then does nothing):
//   { "summary": "short text",
//     "changes": [ { "op": "replace" | "insert_after" | "insert_before" | "delete",
//                    "find": "exact text that is in the document exactly once",
//                    "text": "new text" } ] }       // "text" for every op except "delete", where it must be absent
//
// A model does not know byte positions, so it names the text. A change whose text is missing, or is there more
// than once, is refused: the model must give more context. Two changes that touch the same bytes are refused.
// Model output is data: it is never run, and it is never read as instructions (AC-AI-013).
import Foundation

public enum ProposalError: Error, Equatable, Sendable {
    case outputTooLarge
    case documentTooLarge
    case notJSON
    /// The JSON is not the shape above. The text names the first problem (no document content in it).
    case wrongShape(String)
    case tooManyChanges
    case noChanges
    case badOperation(change: Int)
    case emptyFind(change: Int)
    case missingText(change: Int)
    case unexpectedText(change: Int)
    case limitExceeded(change: Int)
    case containsNul(change: Int)
    case notFound(change: Int)
    case ambiguous(change: Int)
    case overlap(change: Int, other: Int)
}

public enum ChangeKind: String, Sendable, Equatable { case replace, insertAfter = "insert_after", insertBefore = "insert_before", delete }

/// One reviewable change, in the coordinates of the document the proposal was made for.
public struct Hunk: Equatable, Sendable {
    /// 0, 1, 2 ... in document order: the number a person accepts or rejects.
    public let id: Int
    /// The position of this change in the model's list (0 based), for messages.
    public let change: Int
    public let kind: ChangeKind
    public let start: Int
    public let end: Int
    /// The bytes now in `start..<end`: the edit is refused when they are not there any more.
    public let expected: [UInt8]
    public let replacement: [UInt8]
    /// 1 based line number of `start`.
    public let line: Int
    public var oldText: String { String(decoding: expected, as: UTF8.self) }
    public var newText: String { String(decoding: replacement, as: UTF8.self) }
}

public struct EditProposal: Equatable, Sendable {
    public static let maxOutputBytes = 1024 * 1024
    public static let maxDocumentBytes = 5 * 1024 * 1024
    public static let maxChanges = 200
    public static let maxFindBytes = 20_000
    public static let maxTextBytes = 100_000
    public static let maxSummaryBytes = 500

    public let summary: String
    /// The editor version the proposal was made for: applying to any other version is refused (no rebasing).
    public let baseVersion: Int
    /// In document order.
    public let hunks: [Hunk]

    /// Checks `output` (the model's JSON) against `document` (the bytes the model saw) and builds the hunks.
    public static func parse(output: [UInt8], document: [UInt8], baseVersion: Int) throws -> EditProposal {
        guard output.count <= maxOutputBytes else { throw ProposalError.outputTooLarge }
        guard document.count <= maxDocumentBytes else { throw ProposalError.documentTooLarge }
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: Data(output), options: []) } catch { throw ProposalError.notJSON }
        guard let top = object as? [String: Any] else { throw ProposalError.wrongShape("The answer is not an object.") }
        if top.keys.contains(where: { $0 != "summary" && $0 != "changes" }) { throw ProposalError.wrongShape("The answer has a key that is not allowed.") }
        guard let summary = top["summary"] as? String else { throw ProposalError.wrongShape("The summary is missing or not text.") }
        guard summary.utf8.count <= maxSummaryBytes, !summary.utf8.contains(0) else { throw ProposalError.wrongShape("The summary is too long.") }
        guard let list = top["changes"] as? [Any] else { throw ProposalError.wrongShape("The changes are missing or not a list.") }
        guard !list.isEmpty else { throw ProposalError.noChanges }
        guard list.count <= maxChanges else { throw ProposalError.tooManyChanges }

        struct Found { let index: Int; let kind: ChangeKind; let start: Int; let end: Int; let replacement: [UInt8] }
        var found: [Found] = []
        var totalText = 0
        for (index, item) in list.enumerated() {
            guard let change = item as? [String: Any] else { throw ProposalError.wrongShape("A change is not an object.") }
            if change.keys.contains(where: { $0 != "op" && $0 != "find" && $0 != "text" }) {
                throw ProposalError.wrongShape("A change has a key that is not allowed.")
            }
            guard let opName = change["op"] as? String, let kind = ChangeKind(rawValue: opName) else { throw ProposalError.badOperation(change: index) }
            guard let find = change["find"] as? String else { throw ProposalError.wrongShape("A change has no text to find.") }
            let findBytes = Array(find.utf8)
            guard !findBytes.isEmpty else { throw ProposalError.emptyFind(change: index) }
            var textBytes: [UInt8] = []
            if kind == .delete {
                guard change["text"] == nil else { throw ProposalError.unexpectedText(change: index) }
            } else {
                guard let text = change["text"] else { throw ProposalError.missingText(change: index) }
                guard let s = text as? String else { throw ProposalError.wrongShape("The new text of a change is not text.") }
                textBytes = Array(s.utf8)
            }
            totalText += textBytes.count + findBytes.count
            guard findBytes.count <= maxFindBytes, textBytes.count <= maxTextBytes, totalText <= maxOutputBytes else {
                throw ProposalError.limitExceeded(change: index)
            }
            guard !findBytes.contains(0), !textBytes.contains(0) else { throw ProposalError.containsNul(change: index) }
            let matches = Self.occurrences(of: findBytes, in: document, upTo: 2)
            guard let first = matches.first else { throw ProposalError.notFound(change: index) }
            guard matches.count == 1 else { throw ProposalError.ambiguous(change: index) }
            let end = first + findBytes.count
            switch kind {
            case .replace: found.append(Found(index: index, kind: kind, start: first, end: end, replacement: textBytes))
            case .delete: found.append(Found(index: index, kind: kind, start: first, end: end, replacement: []))
            case .insertAfter: found.append(Found(index: index, kind: kind, start: end, end: end, replacement: textBytes))
            case .insertBefore: found.append(Found(index: index, kind: kind, start: first, end: first, replacement: textBytes))
            }
        }
        found.sort { ($0.start, $0.end, $0.index) < ($1.start, $1.end, $1.index) }
        if found.count > 1 {
            for i in 1..<found.count {
                let prev = found[i - 1], cur = found[i]
                if cur.start < prev.end || cur.start == prev.start { throw ProposalError.overlap(change: cur.index, other: prev.index) }
            }
        }
        let lines = Self.lineStarts(document)
        let hunks = found.enumerated().map { n, f in
            Hunk(id: n, change: f.index, kind: f.kind, start: f.start, end: f.end, expected: Array(document[f.start..<f.end]),
                 replacement: f.replacement, line: Self.line(of: f.start, in: lines))
        }
        return EditProposal(summary: summary, baseVersion: baseVersion, hunks: hunks)
    }

    // MARK: search and lines

    /// Start offsets of `needle` in `hay` (at most `limit`), by Knuth-Morris-Pratt: linear in both sizes, so a hostile
    /// document or answer cannot make the search slow.
    static func occurrences(of needle: [UInt8], in hay: [UInt8], upTo limit: Int) -> [Int] {
        guard !needle.isEmpty, needle.count <= hay.count else { return [] }
        var fail = [Int](repeating: 0, count: needle.count)
        var k = 0
        for i in 1..<needle.count {
            while k > 0, needle[i] != needle[k] { k = fail[k - 1] }
            if needle[i] == needle[k] { k += 1 }
            fail[i] = k
        }
        var out: [Int] = []
        k = 0
        for (i, b) in hay.enumerated() {
            while k > 0, b != needle[k] { k = fail[k - 1] }
            if b == needle[k] { k += 1 }
            if k == needle.count {
                out.append(i - needle.count + 1)
                if out.count >= limit { break }
                k = fail[k - 1]
            }
        }
        return out
    }

    private static func lineStarts(_ bytes: [UInt8]) -> [Int] {
        var starts = [0]
        for (i, b) in bytes.enumerated() where b == 0x0A { starts.append(i + 1) }
        return starts
    }

    private static func line(of offset: Int, in starts: [Int]) -> Int {
        var lo = 0, hi = starts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if starts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo + 1
    }
}
