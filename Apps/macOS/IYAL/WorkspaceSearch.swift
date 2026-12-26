// FR-WS-007 / AC-IO-001: search the text of the Markdown files in the open folder. The search only reads: it writes no
// file, no index and no cache. Files are read with the same path rule as opening (`WorkspacePath`): a link that points
// outside the folder is not read. Files that are not UTF-8 text, or are very large, are skipped and counted.
import Foundation

/// One matching line.
struct SearchHit: Identifiable, Hashable, Sendable {
    let file: WorkspaceFile
    /// 1-based line number.
    let line: Int
    /// UTF-16 offset of the match in the whole file (what the editor's caret uses).
    let location: Int
    /// The line, trimmed and shortened around the match.
    let snippet: String
    var id: String { "\(file.relativePath):\(location)" }
}

/// A matching line inside one text, before the file is known.
struct LineMatch: Equatable, Sendable {
    let line: Int
    let location: Int
    let snippet: String
}

struct WorkspaceSearchResult: Sendable {
    var hits: [SearchHit] = []
    /// More matches exist than `WorkspaceSearch.maxHits`.
    var truncated = false
    /// Files left out: not readable, not UTF-8, binary or larger than `maxFileBytes`.
    var skippedFiles = 0
    var filesWithHits: Int { Set(hits.map(\.file)).count }
}

enum WorkspaceSearch {
    static let maxHits = 500
    static let maxFileBytes = 2_000_000
    /// How much of a long line is kept before and after the match.
    static let snippetBefore = 60
    static let snippetAfter = 120

    /// The lines of `text` that contain `query`, ignoring case; one hit per line, at the first match in it.
    /// An empty query finds nothing. Stops after `limit` hits.
    static func matches(in text: String, query: String, limit: Int) -> [LineMatch] {
        guard !query.isEmpty, limit > 0 else { return [] }
        let ns = text as NSString
        let end = ns.length
        var found: [LineMatch] = []
        var searchFrom = 0
        var cursor = 0   // start of the line counted so far
        var line = 1
        while searchFrom < end, found.count < limit {
            let hit = ns.range(of: query, options: [.caseInsensitive], range: NSRange(location: searchFrom, length: end - searchFrom))
            if hit.location == NSNotFound { break }
            let lineRange = ns.lineRange(for: NSRange(location: hit.location, length: 0))
            while cursor < lineRange.location {
                cursor = NSMaxRange(ns.lineRange(for: NSRange(location: cursor, length: 0)))
                line += 1
            }
            found.append(LineMatch(line: line, location: hit.location, snippet: snippet(ns, lineRange: lineRange, match: hit)))
            searchFrom = NSMaxRange(lineRange)
        }
        return found
    }

    /// The line without its break and surrounding blanks, cut to a window around the match with "…" where cut.
    private static func snippet(_ ns: NSString, lineRange: NSRange, match: NSRange) -> String {
        var contentsEnd = 0
        var lineEnd = 0
        ns.getLineStart(nil, end: &lineEnd, contentsEnd: &contentsEnd, for: lineRange)
        let lineStart = lineRange.location
        var from = max(lineStart, match.location - snippetBefore)
        var to = min(contentsEnd, NSMaxRange(match) + snippetAfter)
        // Do not cut a character in two (emoji, Tamil letter with its signs).
        let whole = NSRange(location: from, length: max(to - from, 0))
        let safe = ns.rangeOfComposedCharacterSequences(for: whole)
        from = max(lineStart, safe.location)
        to = min(contentsEnd, NSMaxRange(safe))
        guard to > from else { return "" }
        var text = ns.substring(with: NSRange(location: from, length: to - from))
        text = text.trimmingCharacters(in: .whitespaces)
        return (from > lineStart ? "\u{2026}" : "") + text + (to < contentsEnd ? "\u{2026}" : "")
    }

    /// Searches `files`. Blocking file reads: call it off the main thread. `liveText` gives the window's text for the
    /// file that is open, so unsaved typing is searched, not the older bytes on disk. Checks for cancellation between
    /// files and returns what it has.
    static func search(files: [WorkspaceFile], query: String, liveText: (file: WorkspaceFile, text: String)? = nil,
                       maxHits: Int = WorkspaceSearch.maxHits) -> WorkspaceSearchResult {
        var result = WorkspaceSearchResult()
        guard !query.isEmpty else { return result }
        for file in files {
            if Task.isCancelled { break }
            let text: String
            if let live = liveText, live.file == file {
                text = live.text
            } else if let read = readText(file) {
                text = read
            } else {
                result.skippedFiles += 1
                continue
            }
            let room = maxHits - result.hits.count
            let found = matches(in: text, query: query, limit: room + 1)
            for m in found.prefix(room) {
                result.hits.append(SearchHit(file: file, line: m.line, location: m.location, snippet: m.snippet))
            }
            if found.count > room { result.truncated = true; break }
        }
        return result
    }

    /// Text of a file, or nil when it is not safe or sensible to search it.
    static func readText(_ file: WorkspaceFile) -> String? {
        guard let target = try? WorkspacePath.resolve(file.url, inside: file.root),
              let size = (try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= maxFileBytes,
              let data = try? Data(contentsOf: target, options: .mappedIfSafe),
              !data.contains(0)
        else { return nil }
        return String(validating: data, as: UTF8.self)
    }
}
