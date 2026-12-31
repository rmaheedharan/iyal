// FR-WS-006, AC-WORK-010, AC-WORK-006 (DOC-STATE-1): remembers where the user was in each file (caret and scroll place),
// so a file opens where it was left. The record lives in the application's own storage folder, never in the workspace
// (AC-WORK-006), and is only a hint: a file whose size or date changed since is opened at the top, and a caret that is
// past the end is clamped by the caller. The store is bounded (at most `maxEntries` files, the least recently used go
// first) and a damaged or too large record is ignored, never trusted.

import Foundation

public struct DocumentViewState: Sendable, Equatable, Codable {
    /// The caret place, in UTF-16 units of the text (what the editor uses).
    public var caret: Int
    /// How far the text is scrolled, in points from the top.
    public var scrollY: Double
    public init(caret: Int, scrollY: Double) { self.caret = caret; self.scrollY = scrollY }

    /// The place to use for a text of `length` UTF-16 units: a caret past the end is put at the end, and a scroll place
    /// that is not a finite, non-negative number is the top. The hint is never trusted as it was read.
    public func clamped(toLength length: Int) -> DocumentViewState {
        DocumentViewState(caret: min(max(0, caret), max(0, length)), scrollY: scrollY.isFinite ? max(0, scrollY) : 0)
    }
}

extension DocumentViewState {
    /// Like `clamped(toLength:)`, and a caret that falls between the two halves of a surrogate pair (one character
    /// such as an emoji) moves to the start of that character (DOC-STATE-1-F3).
    public func clamped(to text: NSString) -> DocumentViewState {
        var place = clamped(toLength: text.length)
        let c = place.caret
        if c > 0, c < text.length, UTF16.isTrailSurrogate(text.character(at: c)), UTF16.isLeadSurrogate(text.character(at: c - 1)) {
            place.caret = c - 1
        }
        return place
    }
}

public final class DocumentViewStateStore: @unchecked Sendable {
    public static let maxEntries = 500
    public static let maxFileBytes = 1_000_000
    static let fileName = "document-view-state.json"

    struct Entry: Codable, Equatable {
        var path: String
        var size: Int64
        var modified: Double
        var state: DocumentViewState
        var used: Double
    }
    struct Record: Codable { var version = 1; var entries: [Entry] }

    private let directory: URL
    private let maxEntries: Int
    private let lock = NSLock()
    private var entries: [Entry]
    private let clock: @Sendable () -> Date

    /// `directory` is the application's storage folder (created when needed). Nothing is written anywhere else.
    public init(directory: URL, maxEntries: Int = DocumentViewStateStore.maxEntries, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.maxEntries = max(1, maxEntries)
        self.clock = clock
        self.entries = DocumentViewStateStore.load(directory.appendingPathComponent(DocumentViewStateStore.fileName))
    }

    /// The place to restore for this file, or nil when there is none or the file changed (other size or date).
    public func state(forPath path: String, size: Int64, modified: Date) -> DocumentViewState? {
        lock.lock(); defer { lock.unlock() }
        guard let e = entries.first(where: { $0.path == path }) else { return nil }
        guard e.size == size, abs(e.modified - modified.timeIntervalSince1970) < 0.001 else { return nil }
        return e.state
    }

    /// Remembers the place of a file as it is now (`size` and `modified` are the file's size and date on disk).
    public func remember(_ state: DocumentViewState, forPath path: String, size: Int64, modified: Date) {
        guard state.caret >= 0, state.scrollY.isFinite else { return }
        lock.lock(); defer { lock.unlock() }
        entries.removeAll { $0.path == path }
        entries.append(Entry(path: path, size: size, modified: modified.timeIntervalSince1970, state: state, used: clock().timeIntervalSince1970))
        if entries.count > maxEntries { entries.removeFirst(entries.count - maxEntries) }
        write()
    }

    public func forget(path: String) {
        lock.lock(); defer { lock.unlock() }
        let before = entries.count
        entries.removeAll { $0.path == path }
        if entries.count != before { write() }
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return entries.count }

    // MARK: disk

    private static func load(_ url: URL) -> [Entry] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxFileBytes + 1), data.count <= maxFileBytes,
              let record = try? JSONDecoder().decode(Record.self, from: data), record.version == 1 else { return [] }
        return Array(record.entries.filter { $0.state.caret >= 0 && $0.state.scrollY.isFinite && !$0.path.isEmpty }.suffix(maxEntries))
    }

    /// Writes through a temporary file in the same folder and renames it, so a crash leaves the old file or the new one.
    private func write() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Record(entries: entries))
            let temp = directory.appendingPathComponent(".\(DocumentViewStateStore.fileName).\(UUID().uuidString).tmp")
            try data.write(to: temp)
            if rename(temp.path, directory.appendingPathComponent(DocumentViewStateStore.fileName).path) != 0 {
                try? FileManager.default.removeItem(at: temp)
            }
        } catch {
            // A hint that cannot be kept is not worth a message.
        }
    }
}
