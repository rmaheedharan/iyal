import Foundation
// FR-DOC-008, FR-EXP-005 (first part): finds links that point nowhere. Pure: the caller passes the documents'
// bytes and the list of workspace paths. Nothing is read from disk, nothing is written.

/// One link that does not work.
public struct LinkDiagnostic: Sendable, Equatable, Identifiable {
    public enum Problem: String, Sendable, Equatable {
        /// The file or folder does not exist.
        case missingTarget
        /// The file exists but has no such heading (`#name`).
        case missingAnchor
        /// The path only matches when upper and lower case are ignored: it works on a Mac but not on GitHub or Linux.
        case caseMismatch
        /// The path climbs above the workspace folder.
        case outsideWorkspace
    }
    public let document: String
    public let line: Int
    public let destination: String
    public let problem: Problem
    /// Byte offset of the destination in the document (makes two equal links on one line different).
    public let offset: Int
    public var id: String { "\(document):\(offset):\(problem.rawValue)" }
}

/// The result of one check.
public struct LinkCheckResult: Sendable, Equatable {
    public var diagnostics: [LinkDiagnostic] = []
    /// Links that were looked at (web addresses are not counted).
    public var checkedLinks = 0
    /// Documents that were not scanned (too big).
    public var skippedDocuments: [String] = []
    public init() {}
}

/// What the checker keeps of one document: its links and its heading anchors, not its text. Built one document at a time,
/// so a run over many big documents does not hold them all in memory.
public struct DocumentLinks: Sendable, Equatable {
    public let path: String
    public let references: [LinkReference]
    public let anchors: Set<String>
    public let skipped: Bool

    /// A summary read back from the workspace index (WSINDEX-1); the same fields `init(path:bytes:)` makes.
    public init(path: String, references: [LinkReference], anchors: Set<String>, skipped: Bool) {
        self.path = path; self.references = references; self.anchors = anchors; self.skipped = skipped
    }

    public init(path: String, bytes: [UInt8]) {
        self.path = path
        if bytes.count > LinkScanner.maxBytes {
            references = []; anchors = []; skipped = true
        } else {
            references = LinkScanner.scan(bytes); anchors = HeadingAnchors.anchors(in: bytes); skipped = false
        }
    }
}

/// One link from one document to a file or folder, as shown in "Linked From".
public struct Backlink: Sendable, Equatable, Identifiable {
    public let document: String
    public let line: Int
    public let destination: String
    public let offset: Int
    public var id: String { "\(document):\(offset)" }
}

public enum LinkChecker {
    /// Every link in `summaries` that points at `target` (a file, or anything inside a folder), in document order.
    /// Links from inside the target itself are left out (they move with it). `target` is a workspace path.
    public static func backlinks(to target: String, in summaries: [DocumentLinks]) -> [Backlink] {
        let wanted = fold(target)
        var out: [Backlink] = []
        for doc in summaries.sorted(by: { $0.path < $1.path }) where !doc.skipped {
            let own = fold(doc.path)
            if own == wanted || own.hasPrefix(wanted + "/") { continue }
            for ref in doc.references {
                guard case .path(let t, _) = LinkResolver.resolve(ref.destination, from: doc.path) else { continue }
                let f = fold(t)
                if f == wanted || f.hasPrefix(wanted + "/") {
                    out.append(Backlink(document: doc.path, line: ref.line, destination: ref.destination, offset: ref.range.lowerBound))
                }
            }
        }
        return out
    }

    /// `documents`: workspace path to bytes, for Markdown files. `existing`: every file and folder path of the
    /// workspace (folders may be listed without a trailing "/"). Result order: document path, then line.
    public static func check(documents: [String: [UInt8]], existing: Set<String>, opaque: Set<String> = []) -> LinkCheckResult {
        check(summaries: documents.keys.sorted().map { DocumentLinks(path: $0, bytes: documents[$0]!) }, existing: existing, opaque: opaque)
    }

    /// Same as `check(documents:existing:)` for documents that were read one at a time.
    /// `opaque`: folders the caller could not list (a link to a folder elsewhere, a folder it did not open). A path
    /// below one of them, or with a hidden part (a name starting with "."), is not judged: it may exist.
    public static func check(summaries: [DocumentLinks], existing: Set<String>, opaque: Set<String> = []) -> LinkCheckResult {
        var result = LinkCheckResult()
        var exact = Set<String>()        // NFC spelling: APFS treats canonically equal names as the same name
        var foldedAll = Set<String>()    // NFC and lower case
        var folders = Set<String>()
        for p in existing {
            exact.insert(nfc(p)); foldedAll.insert(fold(p))
            var parts = p.split(separator: "/").map(String.init)
            while parts.count > 1 { parts.removeLast(); let f = parts.joined(separator: "/"); folders.insert(nfc(f)); foldedAll.insert(fold(f)) }
        }
        let opaqueFolded = opaque.map(fold)
        // Keyed by the NFC spelling, built once: a link with a #fragment finds its document without scanning (LINKS-F8).
        let byPath = Dictionary(summaries.map { (nfc($0.path), $0) }, uniquingKeysWith: { a, _ in a })
        for doc in summaries.sorted(by: { $0.path < $1.path }) {
            if doc.skipped { result.skippedDocuments.append(doc.path); continue }
            for ref in doc.references {
                func report(_ p: LinkDiagnostic.Problem) {
                    result.diagnostics.append(LinkDiagnostic(document: doc.path, line: ref.line, destination: ref.destination,
                                                             problem: p, offset: ref.range.lowerBound))
                }
                switch LinkResolver.resolve(ref.destination, from: doc.path) {
                case .external, .empty: continue
                case .outsideWorkspace:
                    result.checkedLinks += 1; report(.outsideWorkspace)
                case .anchor(let name):
                    result.checkedLinks += 1
                    if !matches(name, doc.anchors) { report(.missingAnchor) }
                case .path(let target, let fragment):
                    let key = nfc(target)
                    if exact.contains(key) || folders.contains(key) {
                        result.checkedLinks += 1
                        if let f = fragment, !f.isEmpty, let d = byPath[key], !d.skipped, !matches(f, d.anchors), !isLineAnchor(f) {
                            report(.missingAnchor)
                        }
                    } else if isUnjudgeable(target, opaque: opaqueFolded) {
                        continue
                    } else {
                        result.checkedLinks += 1
                        report(foldedAll.contains(fold(target)) ? .caseMismatch : .missingTarget)
                    }
                }
            }
        }
        result.diagnostics.sort { ($0.document, $0.offset) < ($1.document, $1.offset) }
        return result
    }

    /// A path with a hidden part, or below a folder the caller could not list.
    static func isUnjudgeable(_ path: String, opaque: [String]) -> Bool {
        if path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { return true }
        let f = fold(path)
        return opaque.contains { f == $0 || f.hasPrefix($0 + "/") }
    }

    /// Documents (workspace paths) that link to `target` (a file, or anything inside a folder), not counting links from
    /// inside the target itself. This is the scan behind "N documents link to this" (UXC-FILEOPS-01-L01).
    public static func documents(linkingTo targets: [String], in documents: [String: [UInt8]]) -> [String] {
        let wanted = targets.map(fold)
        func inTargets(_ p: String) -> Bool {
            let f = fold(p)
            return wanted.contains { f == $0 || f.hasPrefix($0 + "/") }
        }
        var found: [String] = []
        for path in documents.keys.sorted() where !inTargets(path) {
            guard let bytes = documents[path], bytes.count <= LinkScanner.maxBytes else { continue }
            let hit = LinkScanner.scan(bytes).contains { ref in
                if case .path(let t, _) = LinkResolver.resolve(ref.destination, from: path) { return inTargets(t) }
                return false
            }
            if hit { found.append(path) }
        }
        return found
    }

    static func matches(_ fragment: String, _ anchors: Set<String>) -> Bool {
        anchors.contains(fragment) || anchors.contains(fragment.lowercased())
    }

    /// `#L10` and `#L10-L20` point at lines of source files, not at headings.
    static func isLineAnchor(_ f: String) -> Bool {
        guard f.first == "L" else { return false }
        return f.dropFirst().allSatisfy { $0.isNumber || $0 == "-" || $0 == "L" }
    }

    /// Canonical (NFC) spelling, then lower case: a Tamil name typed in another Unicode form still matches, as on APFS.
    static func fold(_ s: String) -> String { nfc(s).lowercased() }
    static func nfc(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }
}
