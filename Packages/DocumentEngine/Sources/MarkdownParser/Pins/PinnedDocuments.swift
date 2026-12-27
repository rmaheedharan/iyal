import Foundation

/// The list of pinned documents of one workspace (FR-WS-006, AC-WORK-017). Pure logic: it never touches a file.
/// Paths are workspace-relative with "/" as the separator. The app keeps the list in its own storage
/// (never in the workspace) and checks the files on disk; this type keeps the order, the limit and the renames.
public struct PinnedDocuments: Equatable, Sendable {
    public static let maxPins = 50
    public static let formatVersion = 1
    public static let maxFileBytes = 256 * 1024

    public enum PinError: Error, Equatable, Sendable {
        case invalidPath
        case limitReached
    }

    public private(set) var paths: [String]

    public init() { paths = [] }

    /// A workspace path that can be pinned: not empty, relative, no "..", "." or empty part, no control characters,
    /// no backslash. (A symlink that leaves the workspace is refused by the app, which can look at the disk.)
    public static func isValid(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf8.count <= 4096, !path.hasPrefix("/"), !path.hasSuffix("/") else { return false }
        for scalar in path.unicodeScalars where scalar.value < 0x20 || scalar.value == 0x7F || scalar == "\\" { return false }
        return !path.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    /// Same name on APFS: canonically equal spellings are one file, so one pin.
    private static func key(_ p: String) -> String { p.precomposedStringWithCanonicalMapping }

    public func contains(_ path: String) -> Bool {
        let k = Self.key(path)
        return paths.contains { Self.key($0) == k }
    }

    /// Pins at the end. Pinning a document that is already pinned changes nothing.
    public mutating func pin(_ path: String) throws {
        guard Self.isValid(path) else { throw PinError.invalidPath }
        if contains(path) { return }
        guard paths.count < Self.maxPins else { throw PinError.limitReached }
        paths.append(path)
    }

    public mutating func unpin(_ path: String) {
        let k = Self.key(path)
        paths.removeAll { Self.key($0) == k }
    }

    /// Moves one pin to a new place in the list (an index of the list before the move; the result is clamped).
    public mutating func move(from: Int, to: Int) {
        guard paths.indices.contains(from) else { return }
        let item = paths.remove(at: from)
        paths.insert(item, at: min(max(to, 0), paths.count))
    }

    /// The app renamed or moved `old` to `new`: a pin of that file, or of a file inside that folder, follows it.
    /// Returns true when something changed. A new name that is not valid, or a clash with a pin that stays where it is,
    /// drops the pin that moved (the pin that was already there keeps its place).
    @discardableResult
    public mutating func renamed(from old: String, to new: String) -> Bool {
        let o = Self.key(old)
        func target(_ p: String) -> String? {
            let k = Self.key(p)
            if k == o { return new }
            if k.hasPrefix(o + "/") { return new + String(p.dropFirst(old.count)) }
            return nil
        }
        // Pins that do not move keep their place; a moved pin that lands on one of them is dropped.
        let staying = Set(paths.filter { target($0) == nil }.map(Self.key))
        var changed = false
        var result: [String] = []
        var seen = Set<String>()
        for p in paths {
            var name = p
            if let t = target(p) {
                changed = true
                guard Self.isValid(t), !staying.contains(Self.key(t)) else { continue }
                name = t
            }
            if seen.insert(Self.key(name)).inserted { result.append(name) }
        }
        paths = result
        return changed
    }

    /// The pins whose file is not in `existing` (workspace paths of the files that are there). They stay in the list,
    /// shown as missing, until the user removes them; a missing file never changes or blocks anything.
    public func missing(existing: Set<String>) -> [String] {
        let have = Set(existing.map(Self.key))
        return paths.filter { !have.contains(Self.key($0)) }
    }

    // MARK: stored form

    private struct Stored: Codable { var version: Int; var pins: [String] }

    /// The stored form: JSON with a version, the same bytes for the same list.
    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(Stored(version: Self.formatVersion, pins: paths))) ?? Data()
    }

    /// Reads a stored list. A file that is too big, not JSON or from a newer version gives an empty list (the app
    /// keeps the file as it is and does not write over it; see `isReadable`). Bad or repeated entries are dropped and
    /// the list is cut at the limit.
    public static func decoded(from data: Data) -> PinnedDocuments {
        var list = PinnedDocuments()
        guard isReadable(data), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return list }
        for p in stored.pins { try? list.pin(p) }
        return list
    }

    /// False for a stored form that this version must not rewrite: too big, damaged, or of another version.
    public static func isReadable(_ data: Data) -> Bool {
        guard data.count <= maxFileBytes, let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return false }
        return stored.version == formatVersion
    }
}

/// The pinned lists of all workspaces, as one stored file in the application's own storage (AC-WORK-017: nothing
/// is ever written in a workspace). Keyed by the folder path the app opened. Pure logic: the app reads and writes
/// the bytes.
public struct PinnedLibrary: Equatable, Sendable {
    public static let maxWorkspaces = 200
    public static let maxFileBytes = 2 * 1024 * 1024
    public static let formatVersion = 1

    public private(set) var lists: [String: PinnedDocuments] = [:]
    /// Folders in the order they were last changed, newest last (the oldest are dropped past the limit).
    private var order: [String] = []

    public init() {}

    public func list(for folder: String) -> PinnedDocuments { lists[folder] ?? PinnedDocuments() }

    /// Stores the list of one folder. An empty list removes the folder's entry.
    public mutating func set(_ list: PinnedDocuments, for folder: String) {
        order.removeAll { $0 == folder }
        if list.paths.isEmpty { lists[folder] = nil; return }
        lists[folder] = list
        order.append(folder)
        while order.count > Self.maxWorkspaces { lists[order.removeFirst()] = nil }
    }

    private struct Stored: Codable { var version: Int; var workspaces: [Entry] }
    private struct Entry: Codable { var folder: String; var pins: [String] }

    public func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let entries = order.compactMap { f in lists[f].map { Entry(folder: f, pins: $0.paths) } }
        return (try? encoder.encode(Stored(version: Self.formatVersion, workspaces: entries))) ?? Data()
    }

    /// A file that is too big, damaged or of another version gives an empty library and `isReadable` is false:
    /// the app then keeps the file as it is and does not write over it.
    public static func decoded(from data: Data) -> PinnedLibrary {
        var lib = PinnedLibrary()
        guard isReadable(data), let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return lib }
        for e in stored.workspaces.prefix(maxWorkspaces) where !e.folder.isEmpty && e.folder.utf8.count <= 4096 {
            var list = PinnedDocuments()
            for p in e.pins { try? list.pin(p) }
            lib.set(list, for: e.folder)
        }
        return lib
    }

    public static func isReadable(_ data: Data) -> Bool {
        guard data.count <= maxFileBytes, let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return false }
        return stored.version == formatVersion
    }
}
