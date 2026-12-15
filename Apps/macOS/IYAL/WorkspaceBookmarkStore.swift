// Recent folders and the access to them, kept only in app-owned storage (SHIP-07).
// FR-WS-006 (FR-WS-006-AC-001), AC-WORK-010 (app state outside the workspace), AC-WORK-015;
// UXC-SHELL-01-P06 (Open Recent), P17..P19 (folder not found), R03 (revalidate on restore); PR #6 item 4.
// The record lives in Application Support/<bundle id>/RecentFolders.json. Nothing is ever written inside a folder.
import Foundation
import Observation

/// One remembered folder: its last known path and a bookmark that gives access again after relaunch.
struct RecentFolder: Codable, Equatable, Sendable, Identifiable {
    var path: String
    var bookmark: Data

    var id: String { path }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}

/// Where a remembered folder is now (UXC-SHELL-01-R03).
enum FolderLocation: Equatable, Sendable {
    /// Still at its last known path. The URL comes from the bookmark, so it carries the access scope.
    case found(URL)
    /// P17: moved, renamed or deleted.
    case missing
    /// P18: the disk it was on is not connected.
    case unavailable(volume: String)
    /// P19: the path is now a file.
    case notAFolder
}

/// Makes and reads bookmarks. Production uses security-scoped bookmarks; tests use plain ones.
struct BookmarkCoder: Sendable {
    var make: @Sendable (URL) throws -> Data
    var resolve: @Sendable (Data) throws -> URL

    static let securityScoped = BookmarkCoder(
        make: { try $0.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) },
        resolve: { data in
            var stale = false
            // No UI and no mounting at launch: a missing disk is reported (P18), never mounted silently.
            return try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                           relativeTo: nil, bookmarkDataIsStale: &stale)
        })

    static let plain = BookmarkCoder(
        make: { try $0.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) },
        resolve: { data in
            var stale = false
            return try URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                           relativeTo: nil, bookmarkDataIsStale: &stale)
        })
}

@MainActor
@Observable
final class WorkspaceBookmarkStore {
    /// FR-WS-006-AC-001: Open Recent lists up to 10 folders.
    static let limit = 10
    static let fileName = "RecentFolders.json"
    /// User default that turns off reopening at launch (UI tests pass `-IYALRestoreLastFolder NO`).
    static let restoreDefaultsKey = "IYALRestoreLastFolder"

    /// The app's own store, or nil if Application Support cannot be found (then nothing is remembered).
    static let shared: WorkspaceBookmarkStore? = {
        guard let dir = try? appStorageDirectory() else { return nil }
        return WorkspaceBookmarkStore(directory: dir)
    }()

    /// Application Support/<bundle id>. In the sandbox this is inside the app's own container.
    nonisolated static func appStorageDirectory(fileManager: FileManager = .default) throws -> URL {
        let base = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                       appropriateFor: nil, create: false)
        let id = Bundle.main.bundleIdentifier ?? "io.github.rmaheedharan.iyal"
        return base.appendingPathComponent(id, isDirectory: true)
    }

    let fileURL: URL
    /// Most recent first.
    private(set) var recents: [RecentFolder]
    private let coder: BookmarkCoder
    @ObservationIgnored private var launchRestoreClaimed = false

    init(directory: URL, coder: BookmarkCoder = .securityScoped) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        self.coder = coder
        recents = Self.load(from: fileURL)
    }

    var last: RecentFolder? { recents.first }

    /// True once per app run, for the first window only, unless turned off by the user default.
    func claimLaunchRestore(defaults: UserDefaults = .standard) -> Bool {
        guard !launchRestoreClaimed else { return false }
        launchRestoreClaimed = true
        return defaults.object(forKey: Self.restoreDefaultsKey) as? Bool ?? true
    }

    /// Puts the folder first, keeps at most `limit`, and saves. The caller must already have access to the folder.
    func remember(_ folder: URL) throws {
        let entry = RecentFolder(path: folder.standardizedFileURL.path, bookmark: try coder.make(folder))
        recents.removeAll { $0.path == entry.path }
        recents.insert(entry, at: 0)
        if recents.count > Self.limit { recents.removeLast(recents.count - Self.limit) }
        try persist()
    }

    func remove(_ entry: RecentFolder) throws {
        recents.removeAll { $0.path == entry.path }
        try persist()
    }

    /// Clear Menu (UXC-SHELL-01-P06).
    func clear() throws {
        recents = []
        try persist()
    }

    /// Checks a remembered folder before it is shown (R03). A folder found only at another path counts as
    /// moved (P17), so the user confirms it with Locate Folder (FR-WS-006-AC-001).
    func locate(_ entry: RecentFolder) -> FolderLocation {
        let fm = FileManager.default
        if let volume = Self.volumeName(of: entry.path),
           !fm.fileExists(atPath: "/Volumes/\(volume)") {
            return .unavailable(volume: volume)
        }
        let resolved = try? coder.resolve(entry.bookmark)
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDirectory) else { return .missing }
        guard isDirectory.boolValue else { return .notAFolder }
        if let resolved, resolved.standardizedFileURL.path == entry.path { return .found(resolved) }
        // The path exists but the bookmark points elsewhere or cannot be read: use the path. If the sandbox
        // denies access, the folder shows P15 (Choose Folder Again).
        return .found(URL(fileURLWithPath: entry.path, isDirectory: true))
    }

    /// "Disk" for /Volumes/Disk/..., else nil.
    nonisolated static func volumeName(of path: String) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0] == "Volumes" else { return nil }
        return String(parts[1])
    }

    private func persist() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(recents)
        try data.write(to: fileURL, options: [.atomic])
    }

    /// A missing or unreadable record means no recents; it never stops the app from launching.
    private static func load(from url: URL) -> [RecentFolder] {
        guard let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([RecentFolder].self, from: data) else { return [] }
        return Array(list.prefix(limit))
    }
}
