// Find in Workspace (P1: search document text; AC-IO-001). Pure search over files; read only.
// It never writes, never creates an index file and never touches the workspace (AC-IO-001: indexing does not modify
// source files). Files are read one at a time, through the same safe read as opening a file.
import Foundation

/// One place where the query was found.
struct SearchHit: Equatable, Identifiable, Sendable {
    let file: WorkspaceFile
    /// Line number, counting from 1.
    let line: Int
    /// UTF-16 offset of the match in the whole file text (what `NSRange` uses). Open the file, then move the caret here.
    let location: Int
    /// The line, trimmed and cut around the match, for display.
    let snippet: String
    /// Where the match is inside `snippet`, in UTF-16 units.
    let snippetMatch: NSRange

    var id: String { "\(file.relativePath):\(location)" }
}

/// The result of one search.
struct SearchOutcome: Equatable, Sendable {
    var hits: [SearchHit] = []
    /// More matches exist than are listed (the total or per-file limit was reached).
    var truncated = false
    /// Files that could not be read or were too big, and so were not searched.
    var skippedFiles = 0
    /// The search was cancelled before it looked at every file.
    var cancelled = false

    var fileCount: Int { Set(hits.map(\.file)).count }
}

enum WorkspaceSearch {
    /// A file larger than this many bytes, one that is not valid UTF-8 (the safe read refuses it) or one with NUL bytes (binary) is skipped and counted in `skippedFiles`.
    static let maxFileBytes = 2_000_000
    static let maxHitsPerFile = 50
    static let maxHits = 500
    /// A snippet shows at most this many characters before and after the match.
    static let context = 60

    /// Searches `files` for `query` (a plain string, not a pattern). Case and accents are ignored. A blank query finds
    /// nothing. `live` gives the text the window holds for the open file. Order: the order of `files`, then position in the file. Stops early when the task is cancelled.
    static func search(_ files: [WorkspaceFile], query: String,
                       live: (WorkspaceFile) -> String? = { _ in nil },
                       size: (WorkspaceFile) -> Int? = { WorkspaceSearch.byteSize($0) },
                       read: (WorkspaceFile) throws -> String = { try WorkspaceFiles.read($0) }) -> SearchOutcome {
        var out = SearchOutcome()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return out }
        for file in files {
            if Task.isCancelled { out.cancelled = true; break }
            let text: String
            let typed = live(file)
            // A file that is too big is skipped before it is read (FINDWS-F2), not after the whole file is in memory.
            if typed == nil, let bytes = size(file), bytes > maxFileBytes { out.skippedFiles += 1; continue }
            do {
                // The open file is searched as typed (unsaved text), not as the bytes on disk.
                text = try typed ?? read(file)
            } catch {
                out.skippedFiles += 1
                continue
            }
            if text.utf8.count > maxFileBytes || text.utf8.contains(0) { out.skippedFiles += 1; continue }
            let room = maxHits - out.hits.count
            let found = hits(in: text, file: file, needle: needle, limit: min(maxHitsPerFile, room))
            out.hits += found.hits
            if found.more || out.hits.count >= maxHits { out.truncated = true }
            if out.hits.count >= maxHits { break }
        }
        return out
    }

    /// The size of the file in bytes, as the file system reports it (the final target of a link), or nil when unknown.
    /// Only a cheap first check: the safe read still decides what may be opened.
    static func byteSize(_ file: WorkspaceFile) -> Int? {
        let target = file.url.resolvingSymlinksInPath()
        return (try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    /// The matches of `needle` in one text. `more` is true when the limit stopped the scan.
    static func hits(in text: String, file: WorkspaceFile, needle: String, limit: Int) -> (hits: [SearchHit], more: Bool) {
        let ns = text as NSString
        let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var hits: [SearchHit] = []
        var from = 0
        var line = 1
        var lineStart = 0   // UTF-16 offset where `line` begins
        var scanned = 0     // line breaks are counted up to here
        while from < ns.length {
            let r = ns.range(of: needle, options: options, range: NSRange(location: from, length: ns.length - from))
            if r.location == NSNotFound || r.length == 0 { break }
            if hits.count >= limit { return (hits, true) }
            // Count the line breaks between the last position and this match (CRLF, LF and CR each end one line).
            var i = scanned
            while i < r.location {
                let c = ns.character(at: i)
                if c == 10 { line += 1; lineStart = i + 1 }
                else if c == 13 {
                    if i + 1 < ns.length, ns.character(at: i + 1) == 10 { i += 1 }
                    line += 1; lineStart = i + 1
                }
                i += 1
            }
            scanned = i
            var lineEnd = r.location
            while lineEnd < ns.length, ns.character(at: lineEnd) != 10, ns.character(at: lineEnd) != 13 { lineEnd += 1 }
            let (snippet, match) = snippet(ns, lineStart: lineStart, lineEnd: lineEnd, match: r)
            hits.append(SearchHit(file: file, line: line, location: r.location, snippet: snippet, snippetMatch: match))
            from = r.location + r.length
        }
        return (hits, false)
    }

    private static func snippet(_ ns: NSString, lineStart: Int, lineEnd: Int, match: NSRange) -> (String, NSRange) {
        var start = max(lineStart, match.location - context)
        var end = min(lineEnd, match.location + match.length + context)
        // Do not cut a surrogate pair or a combining sequence in half.
        start = ns.rangeOfComposedCharacterSequence(at: start).location
        if end < ns.length, end > start { let r = ns.rangeOfComposedCharacterSequence(at: end - 1); end = r.location + r.length }
        end = min(max(end, match.location + match.length), lineEnd)
        var body = ns.substring(with: NSRange(location: start, length: end - start))
        var offset = match.location - start
        // Leading white space is dropped so the line reads from its first word.
        let lead = body.prefix { $0 == " " || $0 == "\t" }.utf16.count
        if lead > 0, lead <= offset { body = String(body.dropFirst(body.prefix { $0 == " " || $0 == "\t" }.count)); offset -= lead }
        let prefix = start > lineStart ? "\u{2026}" : ""
        let suffix = end < lineEnd ? "\u{2026}" : ""
        return (prefix + body + suffix, NSRange(location: offset + prefix.utf16.count, length: match.length))
    }
}
