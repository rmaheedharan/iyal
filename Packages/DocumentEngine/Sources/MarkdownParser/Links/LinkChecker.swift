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
    public var id: String { "\(document):\(line):\(destination):\(problem.rawValue)" }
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

public enum LinkChecker {
    /// `documents`: workspace path to bytes, for Markdown files. `existing`: every file and folder path of the
    /// workspace (folders may be listed without a trailing "/"). Result order: document path, then line.
    public static func check(documents: [String: [UInt8]], existing: Set<String>) -> LinkCheckResult {
        var result = LinkCheckResult()
        var folded: [String: Int] = [:]
        for p in existing { folded[fold(p), default: 0] += 1 }
        var folders = Set<String>()
        for p in existing {
            var parts = p.split(separator: "/").map(String.init)
            while parts.count > 1 { parts.removeLast(); folders.insert(parts.joined(separator: "/")) }
        }
        var foldedFolders = Set(folders.map(fold))
        foldedFolders.formUnion(existing.map(fold))  // an explicit entry may itself be a folder
        var anchorCache: [String: Set<String>] = [:]
        func anchors(of path: String) -> Set<String>? {
            if let c = anchorCache[path] { return c }
            guard let bytes = documents[path] else { return nil }
            let a = HeadingAnchors.anchors(in: bytes)
            anchorCache[path] = a
            return a
        }
        for path in documents.keys.sorted() {
            let bytes = documents[path]!
            if bytes.count > LinkScanner.maxBytes { result.skippedDocuments.append(path); continue }
            for ref in LinkScanner.scan(bytes) {
                func report(_ p: LinkDiagnostic.Problem) {
                    result.diagnostics.append(LinkDiagnostic(document: path, line: ref.line, destination: ref.destination, problem: p))
                }
                switch LinkResolver.resolve(ref.destination, from: path) {
                case .external, .empty: continue
                case .outsideWorkspace:
                    result.checkedLinks += 1; report(.outsideWorkspace)
                case .anchor(let name):
                    result.checkedLinks += 1
                    if let a = anchors(of: path), !matches(name, a) { report(.missingAnchor) }
                case .path(let target, let fragment):
                    result.checkedLinks += 1
                    if existing.contains(target) || folders.contains(target) {
                        if let f = fragment, !f.isEmpty, let a = anchors(of: target), !matches(f, a), !isLineAnchor(f) {
                            report(.missingAnchor)
                        }
                    } else if foldedFolders.contains(fold(target)) {
                        report(.caseMismatch)
                    } else {
                        report(.missingTarget)
                    }
                }
            }
        }
        result.diagnostics.sort { ($0.document, $0.line, $0.destination) < ($1.document, $1.line, $1.destination) }
        return result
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

    /// Case and accent folding that keeps Tamil letters apart (no normalisation of marks).
    static func fold(_ s: String) -> String { s.lowercased() }
}
