// R7-12 (FR-WS-002, AC-IO-001): numbers about one folder for a Get Info panel. Pure and read only; the caller lists the entries (with sizes,
// dates and word counts it chose to read) and nothing is written or followed here.
//
// Rules (checked by `FolderFactsTests`):
//   - Counts everything below the folder (its subfolders too), not the folder itself. `folder == ""` means the whole workspace.
//   - `markdownFiles`: files ending in .md, .markdown or .mdown (any case). `otherFiles`: every other file. `subfolders`: folders.
//   - A symbolic link is counted once, as `symlinks`. It adds no size and no words and is never followed, so a link to a folder outside
//     the workspace (or to a file that is listed anyway) is not counted twice.
//   - `totalBytes` is the sum of file sizes; `totalWords` is the sum of the words the caller gave (files without a count add nothing).
//   - `newestChange` is the latest modified date of any counted entry, or nil when no entry has a date.

import Foundation

public enum FolderFacts {
    public struct Entry: Sendable, Equatable {
        public enum Kind: Sendable, Equatable { case file, folder, symlink }
        public let path: String
        public let kind: Kind
        public let size: Int
        public let modified: Date?
        public let words: Int?
        public init(path: String, kind: Kind, size: Int = 0, modified: Date? = nil, words: Int? = nil) {
            self.path = path; self.kind = kind; self.size = size; self.modified = modified; self.words = words
        }
    }

    public struct Facts: Sendable, Equatable {
        public var markdownFiles = 0
        public var otherFiles = 0
        public var subfolders = 0
        public var symlinks = 0
        public var totalBytes = 0
        public var totalWords = 0
        public var newestChange: Date?
    }

    private static let markdown: Set<String> = ["md", "markdown", "mdown"]

    public static func facts(for folder: String, entries: [Entry]) -> Facts {
        let prefix = folder.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var facts = Facts()
        var seen = Set<String>()
        for entry in entries {
            let path = entry.path.precomposedStringWithCanonicalMapping
            if !prefix.isEmpty {
                let p = prefix.precomposedStringWithCanonicalMapping + "/"
                guard path.hasPrefix(p), path.count > p.count else { continue }
            }
            guard !path.isEmpty, seen.insert(path).inserted else { continue }  // one entry per path
            switch entry.kind {
            case .folder: facts.subfolders += 1
            case .symlink: facts.symlinks += 1
            case .file:
                if markdown.contains((entry.path as NSString).pathExtension.lowercased()) { facts.markdownFiles += 1 } else { facts.otherFiles += 1 }
                facts.totalBytes += max(0, entry.size)
                facts.totalWords += max(0, entry.words ?? 0)
            }
            if let date = entry.modified, facts.newestChange.map({ date > $0 }) ?? true { facts.newestChange = date }
        }
        return facts
    }
}
