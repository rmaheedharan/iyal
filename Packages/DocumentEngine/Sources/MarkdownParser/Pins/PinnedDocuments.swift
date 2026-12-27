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
    /// Returns true when something changed. A new name that is not valid, or a clash with another pin, drops the pin
    /// that moved (the other pin stays as it is).
    @discardableResult
    public mutating func renamed(from old: String, to new: String) -> Bool {
        let o = Self.key(old)
        var changed = false
        var result: [String] = []
        for p in paths {
            let k = Self.key(p)
            var moved: String?
            if k == o { moved = new } else if k.hasPrefix(o + "/") { moved = new + String(p.dropFirst(old.count)) }
            guard let target = moved else { result.append(p); continue }
            changed = true
            if Self.isValid(target), !result.contains(where: { Self.key($0) == Self.key(target) }) { result.append(target) }
        }
        // A pin that already stood at the new name keeps its first place.
        var seen = Set<String>()
        paths = result.filter { seen.insert(Self.key($0)).inserted }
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
