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

    /// The hits of each file, in the order of the files, with the count (FINDWS-2: "notes.md, 4").
    var groups: [(file: WorkspaceFile, hits: [SearchHit])] {
        var order: [WorkspaceFile] = []
        var byFile: [WorkspaceFile: [SearchHit]] = [:]
        for hit in hits {
            if byFile[hit.file] == nil { order.append(hit.file) }
            byFile[hit.file, default: []].append(hit)
        }
        return order.map { ($0, byFile[$0] ?? []) }
    }
}

/// The two switches of Find in Workspace (FINDWS-2). Both are off by default. The search stays plain text, no pattern.
struct SearchOptions: Equatable, Sendable {
    /// Capital and small letters are different.
    var matchCase = false
    /// A match must not touch a letter, a digit, a combining sign or an underscore on either side.
    var wholeWord = false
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
                       options: SearchOptions = SearchOptions(),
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
            let found = hits(in: text, file: file, needle: needle, options: options, limit: min(maxHitsPerFile, room))
            out.hits += found.hits
            if found.more || out.hits.count >= maxHits { out.truncated = true }
            if out.hits.count >= maxHits { break }
        }
        return out
    }

    /// The files inside `folder` (a path relative to the workspace root, such as "Notes/Ideas"), for Find in Folder
    /// (FINDWS-3). A blank folder means the whole workspace. A path with `..` or `.` parts matches nothing. A file
    /// whose real place (after links) is outside the folder is left out, so a link cannot lead the search out of it.
    static func scoped(_ files: [WorkspaceFile], toFolder folder: String?) -> [WorkspaceFile] {
        guard let folder, !folder.isEmpty else { return files }
        let parts = folder.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !parts.isEmpty, !parts.contains(".."), !parts.contains(".") else { return [] }
        let prefix = parts.joined(separator: "/") + "/"
        var realFolder: String?
        return files.filter { file in
            guard file.relativePath.hasPrefix(prefix) else { return false }
            let folderURL = parts.reduce(file.root) { $0.appendingPathComponent($1, isDirectory: true) }
            if realFolder == nil { realFolder = folderURL.resolvingSymlinksInPath().path }
            guard let real = realFolder else { return false }
            return file.url.resolvingSymlinksInPath().path.hasPrefix(real + "/")
        }
    }

    /// The size of the file in bytes, as the file system reports it (the final target of a link), or nil when unknown.
    /// Only a cheap first check: the safe read still decides what may be opened.
    static func byteSize(_ file: WorkspaceFile) -> Int? {
        let target = file.url.resolvingSymlinksInPath()
        return (try? target.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    /// The matches of `needle` in one text. `more` is true when the limit stopped the scan.
    static func hits(in text: String, file: WorkspaceFile, needle: String, options: SearchOptions = SearchOptions(), limit: Int) -> (hits: [SearchHit], more: Bool) {
        let ns = text as NSString
        var compare: NSString.CompareOptions = [.diacriticInsensitive]
        if !options.matchCase { compare.insert(.caseInsensitive) }
        // TAMIL-FOLD-1: when the text or the query has a Tamil letter or an invisible joiner, both are folded first (the
        // joiners ZWJ/ZWNJ count as nothing, two spellings of a syllable are equal). Each hit is mapped back to the
        // original text, so the line, the location and the snippet are those of the text as typed.
        var folded: TextFold.Folded?
        var haystack = ns
        var needle = needle
        if TextFold.needsCareful(needle) || TextFold.needsCareful(text) {
            let f = TextFold.foldedWithMap(text, keepCase: options.matchCase)
            folded = f
            haystack = f.text as NSString
            needle = TextFold.fold(needle, keepCase: options.matchCase)
            compare = []
        }
        var hits: [SearchHit] = []
        var from = 0
        var line = 1
        var lineStart = 0   // UTF-16 offset where `line` begins
        var scanned = 0     // line breaks are counted up to here
        var lastEnd = 0     // end of the last hit in the original text
        while from < haystack.length {
            let found = haystack.range(of: needle, options: compare, range: NSRange(location: from, length: haystack.length - from))
            if found.location == NSNotFound || found.length == 0 { break }
            let r = folded?.originalRange(forFolded: found) ?? found
            if r.location < lastEnd { from = found.location + 1; continue }   // two folded matches inside one original character
            if options.wholeWord, !isWholeWord(ns, r) {
                from = found.location + 1   // look again just after the start: a whole word may overlap this one
                continue
            }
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
            lastEnd = r.location + r.length
            from = found.location + found.length
        }
        return (hits, false)
    }

    /// True when the characters just before and just after `r` are not part of a word.
    static func isWholeWord(_ ns: NSString, _ r: NSRange) -> Bool {
        if r.location > 0, isWordUnit(ns.character(at: r.location - 1)) { return false }
        let end = r.location + r.length
        if end < ns.length, isWordUnit(ns.character(at: end)) { return false }
        return true
    }

    /// Letters, digits, combining signs (Tamil vowel signs and the pulli are combining signs), underscore. A surrogate half counts as a word part.
    private static func isWordUnit(_ u: unichar) -> Bool {
        if u == 0x5F { return true }
        if (0xD800...0xDFFF).contains(u) { return true }
        guard let scalar = Unicode.Scalar(UInt32(u)) else { return false }
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark: return true
        default: return false
        }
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
