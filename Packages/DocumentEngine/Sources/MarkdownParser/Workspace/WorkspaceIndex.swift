// AC-WORK-010, AC-WORK-011, AC-NFR-002 (WSINDEX-1): a per-file cache of what Check Links, Linked From and Find in
// Workspace need from a Markdown file (its links and its heading anchors), so a big folder is not read and scanned again
// at every run. The cache is only an accelerator: with the cache deleted, damaged or out of date, the result is exactly the
// same, only slower. It lives in the application's own storage, never in the workspace (AC-WORK-006), and holds no document
// text, only the links (destination text, place) and heading anchors.
//
// A record is used only when the file is the same file (device and inode), has the same size and modified time, and was
// already older than two seconds when it was read (a file edited again in the same second with the same size cannot
// be told apart by its date, so a fresh file is read again; the same idea as git's "racy" check).

import Foundation

public struct FileStamp: Codable, Sendable, Equatable {
    public var size: Int64
    /// Seconds since 1970, with the fraction the disk gives.
    public var modified: Double
    public var device: UInt64
    public var inode: UInt64
    public init(size: Int64, modified: Double, device: UInt64, inode: UInt64) {
        self.size = size; self.modified = modified; self.device = device; self.inode = inode
    }
}

public struct IndexedReference: Codable, Sendable, Equatable {
    public var kind: String
    public var destination: String
    public var lower: Int
    public var upper: Int
    public var line: Int
    public var angleBrackets: Bool
}

public struct IndexedDocument: Codable, Sendable, Equatable {
    public var path: String
    public var stamp: FileStamp
    /// When the file was read (seconds since 1970).
    public var indexedAt: Double
    public var skipped: Bool
    public var references: [IndexedReference]
    public var anchors: [String]

    /// What the checker works with.
    public var links: DocumentLinks? {
        var refs: [LinkReference] = []
        refs.reserveCapacity(references.count)
        for r in references {
            guard let kind = LinkReference.Kind(rawValue: r.kind), r.lower >= 0, r.upper >= r.lower, Int64(r.upper) <= stamp.size else { return nil }
            refs.append(LinkReference(kind: kind, destination: r.destination, range: r.lower..<r.upper, line: r.line, angleBrackets: r.angleBrackets))
        }
        return DocumentLinks(path: path, references: refs, anchors: Set(anchors), skipped: skipped)
    }

    public init(path: String, stamp: FileStamp, indexedAt: Double, links: DocumentLinks) {
        self.path = path; self.stamp = stamp; self.indexedAt = indexedAt; skipped = links.skipped
        references = links.references.map {
            IndexedReference(kind: $0.kind.rawValue, destination: $0.destination, lower: $0.range.lowerBound, upper: $0.range.upperBound,
                             line: $0.line, angleBrackets: $0.angleBrackets)
        }
        anchors = links.anchors.sorted()
    }
}

public enum WorkspaceIndex {
    /// A file younger than this when it was read is read again next time.
    public static let settleSeconds: Double = 2

    /// The links of one file: from the record when it is still good, else by reading the file. `read` is only called
    /// when the record cannot be used. Returns the links and the record to keep (nil when nothing can be kept: the file
    /// could not be read).
    public static func links(path: String, stamp: FileStamp, cached: IndexedDocument?, now: Double,
                             read: () -> [UInt8]?) -> (links: DocumentLinks, record: IndexedDocument)? {
        if let cached, cached.path == path, cached.stamp == stamp, stamp.modified <= cached.indexedAt - settleSeconds,
           let links = cached.links {
            return (links, cached)
        }
        guard let bytes = read() else { return nil }
        let links = DocumentLinks(path: path, bytes: bytes)
        return (links, IndexedDocument(path: path, stamp: stamp, indexedAt: now, links: links))
    }
}

/// The cache file of one workspace, in the application's storage folder. Damaged, too big, from a newer version or from
/// another workspace: ignored, and rebuilt by the next run.
public final class WorkspaceIndexStore: @unchecked Sendable {
    public static let maxFileBytes = 64 * 1024 * 1024
    public static let maxDocuments = 20_000
    static let version = 1
    /// Must go up whenever `LinkScanner` or `HeadingAnchors` change what they find in a document (a rule, a limit, a new
    /// kind of link). A cache made by an older scanner is ignored, so an old answer is never mixed with new rules.
    public static let scannerVersion = 1

    struct Record: Codable { var version: Int; var scanner: Int; var root: String; var documents: [IndexedDocument] }

    private let directory: URL
    private let lock = NSLock()

    public init(directory: URL) { self.directory = directory }

    /// A stable file name for a workspace folder (FNV-1a of its path; the path itself is also stored and checked).
    static func fileName(forRoot root: String) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for b in root.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return "workspace-index-" + String(h, radix: 16) + ".json"
    }

    func url(forRoot root: String) -> URL { directory.appendingPathComponent(Self.fileName(forRoot: root)) }

    public func load(root: String) -> [String: IndexedDocument] {
        lock.lock(); defer { lock.unlock() }
        removeOldTemporaryFiles()
        guard let handle = try? FileHandle(forReadingFrom: url(forRoot: root)) else { return [:] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maxFileBytes + 1), data.count <= Self.maxFileBytes,
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.version == Self.version, record.scanner == Self.scannerVersion, record.root == root else { return [:] }
        var out: [String: IndexedDocument] = [:]
        for d in record.documents.prefix(Self.maxDocuments) where !d.path.isEmpty { out[d.path] = d }
        return out
    }

    /// Replaces the cache of this workspace with `documents` (the files seen in this run, so files that are gone drop out).
    /// Through a temporary file and a rename, so a crash leaves the old file or the new one. A failure is ignored: the
    /// cache is only a help.
    public func save(root: String, documents: [IndexedDocument]) {
        lock.lock(); defer { lock.unlock() }
        let record = Record(version: Self.version, scanner: Self.scannerVersion, root: root, documents: Array(documents.prefix(Self.maxDocuments)))
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(record)
            guard data.count <= Self.maxFileBytes else { return }
            let temp = directory.appendingPathComponent(".\(Self.fileName(forRoot: root)).\(UUID().uuidString).tmp")
            try data.write(to: temp)
            if rename(temp.path, url(forRoot: root).path) != 0 { try? FileManager.default.removeItem(at: temp) }
        } catch {
            // Nothing to tell the person.
        }
    }

    /// A crash between the write and the rename leaves a `.tmp` file; the ones older than a day are removed.
    private func removeOldTemporaryFiles() {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where name.hasPrefix(".workspace-index-") && name.hasSuffix(".tmp") {
            let url = directory.appendingPathComponent(name)
            if let date = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date, date.timeIntervalSinceNow < -86_400 {
                try? fm.removeItem(at: url)
            }
        }
    }

    /// Removes the cache of one workspace (the result of the next run is the same, only slower).
    public func delete(root: String) {
        lock.lock(); defer { lock.unlock() }
        try? FileManager.default.removeItem(at: url(forRoot: root))
    }
}
