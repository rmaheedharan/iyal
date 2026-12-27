// Check Links (FR-DOC-008): lists the links of the workspace's Markdown files that point nowhere. Read only: it
// lists names, reads documents one at a time (only each document's links and heading anchors are kept, not its text)
// and never writes or keeps an index. The checking itself is the pure
// `LinkChecker` of the DocumentEngine package; this file only gathers the paths and the text.
import Foundation
import MarkdownParser

/// What one run found, with a note when it could not look at everything.
struct LinkCheckOutcome: Equatable, Sendable {
    var result = LinkCheckResult()
    /// Documents that could not be read.
    var unreadable = 0
    /// The time limit or a cancel stopped the run before every document was read.
    var complete = true
}

/// The result of a "Linked From" run.
struct BacklinkOutcome: Equatable, Sendable {
    var links: [Backlink] = []
    var unreadable = 0
    var complete = true

    var documentCount: Int { Set(links.map(\.document)).count }
    var status: String {
        var s = links.isEmpty ? "No document links to this file."
                              : "\(links.count) link\(links.count == 1 ? "" : "s") from \(documentCount) document\(documentCount == 1 ? "" : "s")."
        if !complete { s += " IYAL could not check every document." }
        if unreadable > 0 { s += " \(unreadable) could not be read." }
        return s
    }
}

enum WorkspaceLinkCheck {
    static let maxDocuments = 5_000
    static let timeLimit: TimeInterval = 10

    /// What a walk over the workspace collected.
    struct Gathered {
        var summaries: [DocumentLinks] = []
        var existing = Set<String>()
        var opaque = Set<String>()
        var skipped: [String] = []
        var unreadable = 0
        var complete = true
    }

    /// Walks `root`, listing every path and reading each Markdown file one at a time. `live` gives the text the window
    /// holds for the open file (unsaved typing counts). A link to a folder is not followed (SYMLINK-001).
    static func gather(root: URL, live: (String) -> String?, timeLimit: TimeInterval) -> Gathered {
        var g = Gathered()
        let deadline = Date().addingTimeInterval(timeLimit)
        let rootPath = PathKey.of(root)
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { g.complete = false; return g }
        for case let url as URL in walker {
            if Task.isCancelled || Date() > deadline { g.complete = false; break }
            let path = PathKey.of(url)
            guard path.hasPrefix(rootPath + "/") else { continue }
            let relative = String(path.dropFirst(rootPath.count + 1))
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            // What lies below a link to a folder is unknown, not missing.
            if values?.isSymbolicLink == true { g.existing.insert(relative); g.opaque.insert(relative); walker.skipDescendants(); continue }
            g.existing.insert(relative)
            guard values?.isRegularFile == true,
                  WorkspaceFiles.markdownExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if g.summaries.count >= maxDocuments || (values?.fileSize ?? 0) > LinkScanner.maxBytes {
                g.skipped.append(relative)
                g.complete = false
                continue
            }
            if let text = live(relative) { g.summaries.append(DocumentLinks(path: relative, bytes: Array(text.utf8))); continue }
            if let data = try? Data(contentsOf: url) { g.summaries.append(DocumentLinks(path: relative, bytes: [UInt8](data))) } else { g.unreadable += 1 }
        }
        return g
    }

    /// Checks every Markdown file under `root`.
    static func run(root: URL, live: (String) -> String? = { _ in nil }, timeLimit: TimeInterval = timeLimit) -> LinkCheckOutcome {
        let g = gather(root: root, live: live, timeLimit: timeLimit)
        var out = LinkCheckOutcome()
        let checked = LinkChecker.check(summaries: g.summaries, existing: g.existing, opaque: g.opaque)
        out.result.diagnostics = checked.diagnostics
        out.result.checkedLinks = checked.checkedLinks
        out.result.skippedDocuments = g.skipped
        out.unreadable = g.unreadable
        out.complete = g.complete
        return out
    }

    /// The links that point at `target` (a workspace path of a file or folder): "Linked From".
    static func backlinks(root: URL, to target: String, live: (String) -> String? = { _ in nil },
                          timeLimit: TimeInterval = timeLimit) -> BacklinkOutcome {
        let g = gather(root: root, live: live, timeLimit: timeLimit)
        return BacklinkOutcome(links: LinkChecker.backlinks(to: target, in: g.summaries), unreadable: g.unreadable, complete: g.complete)
    }

    /// Short text for a problem, for the list and for VoiceOver.
    static func message(_ problem: LinkDiagnostic.Problem) -> String {
        switch problem {
        case .missingTarget: return "File not found"
        case .missingAnchor: return "Heading not found"
        case .caseMismatch: return "Capital letters differ from the file name"
        case .outsideWorkspace: return "Points outside the workspace"
        }
    }

    /// UTF-16 offset where line `line` (from 1) starts, to put the caret there. Past the end gives the end.
    static func offset(ofLine line: Int, in text: String) -> Int {
        guard line > 1 else { return 0 }
        var seen = 1
        var offset = 0
        for unit in text.utf16 {
            offset += 1
            if unit == 0x0A { seen += 1; if seen == line { return offset } }
        }
        return offset
    }

    /// The status line under the list.
    static func status(_ o: LinkCheckOutcome) -> String {
        let n = o.result.diagnostics.count
        var s = n == 0 ? "No broken links found in \(o.result.checkedLinks) link\(o.result.checkedLinks == 1 ? "" : "s")."
                       : "\(n) broken link\(n == 1 ? "" : "s") of \(o.result.checkedLinks)."
        if !o.complete { s += " IYAL could not check every document." }
        if o.unreadable > 0 { s += " \(o.unreadable) could not be read." }
        return s
    }
}
