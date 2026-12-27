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

enum WorkspaceLinkCheck {
    static let maxDocuments = 5_000
    static let timeLimit: TimeInterval = 10

    /// Checks every Markdown file under `root`. `live` gives the text the window holds for the open file (unsaved
    /// typing counts). Links that leave the workspace through a symbolic link are not followed (SYMLINK-001).
    static func run(root: URL, live: (String) -> String? = { _ in nil }, timeLimit: TimeInterval = timeLimit) -> LinkCheckOutcome {
        var out = LinkCheckOutcome()
        let deadline = Date().addingTimeInterval(timeLimit)
        let rootPath = PathKey.of(root)
        var existing = Set<String>()
        var summaries: [DocumentLinks] = []
        var opaque = Set<String>()
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { out.complete = false; return out }
        for case let url as URL in walker {
            if Task.isCancelled || Date() > deadline { out.complete = false; break }
            let path = PathKey.of(url)
            guard path.hasPrefix(rootPath + "/") else { continue }
            let relative = String(path.dropFirst(rootPath.count + 1))
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            // A link to a folder is not followed (SYMLINK-001), so what lies below it is unknown, not missing.
            if values?.isSymbolicLink == true { existing.insert(relative); opaque.insert(relative); walker.skipDescendants(); continue }
            existing.insert(relative)
            guard values?.isRegularFile == true,
                  WorkspaceFiles.markdownExtensions.contains(url.pathExtension.lowercased()) else { continue }
            if summaries.count >= maxDocuments || (values?.fileSize ?? 0) > LinkScanner.maxBytes {
                out.result.skippedDocuments.append(relative)
                out.complete = false
                continue
            }
            if let text = live(relative) { summaries.append(DocumentLinks(path: relative, bytes: Array(text.utf8))); continue }
            if let data = try? Data(contentsOf: url) { summaries.append(DocumentLinks(path: relative, bytes: [UInt8](data))) } else { out.unreadable += 1 }
        }
        let checked = LinkChecker.check(summaries: summaries, existing: existing, opaque: opaque)
        out.result.diagnostics = checked.diagnostics
        out.result.checkedLinks = checked.checkedLinks
        return out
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
