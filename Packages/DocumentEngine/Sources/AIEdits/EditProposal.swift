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
// Model output is data: it is never run, and it is never read as instructions (AC-AI-013). A key that is written twice
// in one object is not detected: the later one wins (the Foundation reader), and the person reviews the result anyway.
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
    /// The JSON is nested deeper than `maxJSONDepth`.
    case tooDeep
    /// The document is not valid UTF-8 text.
    case documentNotText
    /// A found text starts or ends inside a character (a combining mark, a joiner, a line break pair).
    case insideCharacter(change: Int)
    /// A change has an empty new text (use "delete" to remove text).
    case emptyText(change: Int)
    /// The new text (or the summary) has a control, bidirectional or invisible separator character.
    case controlCharacter(change: Int?)
    /// The searches would take too long (changes times document size).
    case tooMuchWork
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
    public static let maxJSONDepth = 8
    /// Changes times document bytes searched, at most.
    public static let maxScanBytes = 64 * 1024 * 1024

    public let summary: String
    /// The editor version the proposal was made for: applying to any other version is refused (no rebasing).
    public let baseVersion: Int
    /// The length and a 64 bit checksum (FNV-1a, a guard against a changed text, not a security feature) of the
    /// document the proposal was made for. Apply refuses any other bytes, so an insert, which has no old text of its
    /// own to compare, cannot land in a text the model never saw.
    public let baseLength: Int
    public let baseChecksum: UInt64
    /// In document order.
    public let hunks: [Hunk]

    /// Checks `output` (the model's JSON) against `document` (the bytes the model saw) and builds the hunks.
    public static func parse(output: [UInt8], document: [UInt8], baseVersion: Int) throws -> EditProposal {
        guard output.count <= maxOutputBytes else { throw ProposalError.outputTooLarge }
        guard document.count <= maxDocumentBytes else { throw ProposalError.documentTooLarge }
        guard Self.depth(of: output) <= maxJSONDepth else { throw ProposalError.tooDeep }
        guard String(bytes: document, encoding: .utf8) != nil else { throw ProposalError.documentNotText }
        let object: Any
        do { object = try JSONSerialization.jsonObject(with: Data(output), options: []) } catch { throw ProposalError.notJSON }
        guard let top = object as? [String: Any] else { throw ProposalError.wrongShape("The answer is not an object.") }
        if top.keys.contains(where: { $0 != "summary" && $0 != "changes" }) { throw ProposalError.wrongShape("The answer has a key that is not allowed.") }
        guard let summary = top["summary"] as? String else { throw ProposalError.wrongShape("The summary is missing or not text.") }
        guard summary.utf8.count <= maxSummaryBytes, !summary.utf8.contains(0) else { throw ProposalError.wrongShape("The summary is too long.") }
        guard !Self.hasUnsafeCharacter(summary) else { throw ProposalError.controlCharacter(change: nil) }
        guard let list = top["changes"] as? [Any] else { throw ProposalError.wrongShape("The changes are missing or not a list.") }
        guard !list.isEmpty else { throw ProposalError.noChanges }
        guard list.count <= maxChanges else { throw ProposalError.tooManyChanges }
        guard list.count * max(document.count, 1) <= maxScanBytes else { throw ProposalError.tooMuchWork }
        let crlf = Self.usesCRLF(document)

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
            var findBytes = Array(find.utf8)
            guard !findBytes.isEmpty else { throw ProposalError.emptyFind(change: index) }
            var textBytes: [UInt8] = []
            if kind == .delete {
                guard change["text"] == nil else { throw ProposalError.unexpectedText(change: index) }
            } else {
                guard let text = change["text"] else { throw ProposalError.missingText(change: index) }
                guard let s = text as? String else { throw ProposalError.wrongShape("The new text of a change is not text.") }
                guard !s.isEmpty else { throw ProposalError.emptyText(change: index) }
                guard !Self.hasUnsafeCharacter(s) else { throw ProposalError.controlCharacter(change: index) }
                textBytes = Array(s.utf8)
            }
            totalText += textBytes.count + findBytes.count
            guard findBytes.count <= maxFindBytes, textBytes.count <= maxTextBytes, totalText <= maxOutputBytes else {
                throw ProposalError.limitExceeded(change: index)
            }
            guard !findBytes.contains(0), !textBytes.contains(0) else { throw ProposalError.containsNul(change: index) }
            var matches = Self.occurrences(of: findBytes, in: document, upTo: 2)
            if matches.isEmpty, findBytes.contains(0x0A) || findBytes.contains(0x0D) {
                // One more try in the line ending style of the document (a model writes "\n", a Windows file has "\r\n").
                let retry = Self.convertLineEndings(findBytes, toCRLF: crlf)
                if retry != findBytes, retry.count <= maxFindBytes * 2 {
                    findBytes = retry
                    matches = Self.occurrences(of: findBytes, in: document, upTo: 2)
                }
            }
            guard let first = matches.first else { throw ProposalError.notFound(change: index) }
            guard matches.count == 1 else { throw ProposalError.ambiguous(change: index) }
            let end = first + findBytes.count
            guard Self.isCharacterBoundary(document, first, asEnd: false), Self.isCharacterBoundary(document, end, asEnd: true) else {
                throw ProposalError.insideCharacter(change: index)
            }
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
        return EditProposal(summary: summary, baseVersion: baseVersion, baseLength: document.count,
                            baseChecksum: Self.checksum(document), hunks: hunks)
    }

    // MARK: checks

    /// 64 bit FNV-1a.
    static func checksum(_ bytes: [UInt8]) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in bytes { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return h
    }

    /// The deepest nesting of `[` and `{` outside strings. A cheap scan before the JSON reader sees the bytes.
    static func depth(of bytes: [UInt8]) -> Int {
        var depth = 0, deepest = 0
        var inString = false, escaped = false
        for b in bytes {
            if inString {
                if escaped { escaped = false } else if b == 0x5C { escaped = true } else if b == 0x22 { inString = false }
                continue
            }
            switch b {
            case 0x22: inString = true
            case 0x5B, 0x7B: depth += 1; deepest = max(deepest, depth)
            case 0x5D, 0x7D: depth = max(depth - 1, 0)
            default: break
            }
        }
        return deepest
    }

    static func usesCRLF(_ bytes: [UInt8]) -> Bool {
        var crlf = 0, lf = 0
        var previous: UInt8 = 0
        for b in bytes {
            if b == 0x0A { if previous == 0x0D { crlf += 1 } else { lf += 1 } }
            previous = b
        }
        return crlf > lf
    }

    static func convertLineEndings(_ bytes: [UInt8], toCRLF: Bool) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count + 8)
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x0D, i + 1 < bytes.count, bytes[i + 1] == 0x0A {
                if toCRLF { out.append(contentsOf: [0x0D, 0x0A]) } else { out.append(0x0A) }
                i += 2; continue
            }
            if b == 0x0A, toCRLF { out.append(contentsOf: [0x0D, 0x0A]) } else { out.append(b) }
            i += 1
        }
        return out
    }

    /// Control characters (except tab and line feed), bidirectional controls, invisible separators and a byte order mark.
    static func hasUnsafeCharacter(_ s: String) -> Bool {
        s.unicodeScalars.contains { u in
            switch u.value {
            case 0x09, 0x0A: return false
            case 0x00...0x1F, 0x7F...0x9F: return true
            case 0x200B, 0x200E, 0x200F, 0x2028, 0x2029, 0x202A...0x202E, 0x2060...0x2064, 0x2066...0x2069, 0x061C, 0x180E, 0xFEFF,
                 0xE0000...0xE007F: return true
            default: return false
            }
        }
    }

    /// False when `offset` is inside a character: a combining mark, a joiner, an emoji modifier or the second half of a
    /// carriage return and line feed pair would be cut off from what it belongs to. `asEnd` is true for the end of a range.
    static func isCharacterBoundary(_ bytes: [UInt8], _ offset: Int, asEnd: Bool) -> Bool {
        if offset <= 0 || offset >= bytes.count { return true }
        if bytes[offset] & 0xC0 == 0x80 { return false }                      // inside a UTF-8 sequence
        if bytes[offset] == 0x0A, bytes[offset - 1] == 0x0D { return false }   // between CR and LF
        guard let next = scalar(bytes, at: offset) else { return false }
        if continuesCluster(next) { return false }
        var back = offset - 1
        while back > 0, bytes[back] & 0xC0 == 0x80 { back -= 1 }
        if let previous = scalar(bytes, at: back), previous.value == 0x200D { return false }   // a joiner glues the next one
        return true
    }

    private static func scalar(_ bytes: [UInt8], at i: Int) -> Unicode.Scalar? {
        String(decoding: bytes[i..<min(i + 4, bytes.count)], as: UTF8.self).unicodeScalars.first
    }

    private static func continuesCluster(_ u: Unicode.Scalar) -> Bool {
        if u.value == 0x200D || (0x1F3FB...0x1F3FF).contains(u.value) { return true }
        switch u.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: return true
        default: return false
        }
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
