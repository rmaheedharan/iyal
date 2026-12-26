// Recent folders and the access to them, kept only in app-owned storage (SHIP-07).
// FR-WS-006 (FR-WS-006-AC-001), AC-WORK-010 (app state outside the workspace), AC-WORK-015;
// UXC-SHELL-01-P06 (Open Recent), P17..P19 (folder not found), R03 (revalidate on restore); PR #6 item 4.
// The record lives in Application Support/<bundle id>/RecentFolders.json. Nothing is ever written inside a folder.
import Foundation
import Observation
import os

/// Log for the recents record. Paths are private: they show only in a debug log on this Mac.
let recentsLog = Logger(subsystem: "io.github.rmaheedharan.iyal", category: "recents")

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
    /// The URL and whether the system marked the bookmark stale (then it must be made again; see `locate`).
    var resolve: @Sendable (Data) throws -> (url: URL, isStale: Bool)

    static let securityScoped = BookmarkCoder(
        make: { try $0.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) },
        resolve: { data in
            var stale = false
            // No UI and no mounting at launch: a missing disk is reported (P18), never mounted silently.
            let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            return (url, stale)
        })

    static let plain = BookmarkCoder(
        make: { try $0.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) },
        resolve: { data in
            var stale = false
            let url = try URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            return (url, stale)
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

    /// Application Support/<bundle id>. The app is not sandboxed (SBX-OFF-001), so this is in the user's Library;
    /// a sandboxed build would put it inside the app's own container.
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
        return defaults.object(forKey: Self.restoreDefaultsKey) == nil ? true : defaults.bool(forKey: Self.restoreDefaultsKey)
    }

    /// Puts the folder first, keeps at most `limit`, and saves. The caller must already have access to the folder.
    func remember(_ folder: URL) throws {
        let path = folder.resolvingSymlinksInPath().standardizedFileURL.path
        let entry = RecentFolder(path: path, bookmark: try coder.make(folder))
        recents.removeAll { $0.path == path || Self.sameFolder($0.path, path) }
        recents.insert(entry, at: 0)
        if recents.count > Self.limit { recents.removeLast(recents.count - Self.limit) }
        try persist()
    }

    /// Clear Menu (UXC-SHELL-01-P06).
    func clear() throws {
        recents = []
        try persist()
    }

    /// Checks a remembered folder before it is shown (R03). A folder found only at another path counts as
    /// moved (P17), so the user confirms it with Locate Folder (FR-WS-006-AC-001).
    /// A stale bookmark still gives access this time. The caller opens the folder and then calls `remember`,
    /// which makes a new bookmark while access is held (`WorkspaceModel.open`), so stale data is replaced.
    func locate(_ entry: RecentFolder) -> FolderLocation {
        Self.locate(entry, coder: coder)
    }

    /// The bookmark coder, for `locate` off the main thread.
    var bookmarkCoder: BookmarkCoder { coder }

    /// Can block on a slow or dead network disk, so the model calls it off the main thread (Vignesh N1).
    nonisolated static func locate(_ entry: RecentFolder, coder: BookmarkCoder) -> FolderLocation {
        let fm = FileManager.default
        if let volume = Self.volumeName(of: entry.path),
           !fm.fileExists(atPath: "/Volumes/\(volume)") {
            return .unavailable(volume: volume)
        }
        let resolved: (url: URL, isStale: Bool)?
        do {
            resolved = try coder.resolve(entry.bookmark)
            if resolved?.isStale == true {
                recentsLog.info("bookmark is stale; it is made again on open: \(entry.path, privacy: .private)")
            }
        } catch {
            resolved = nil
            recentsLog.error("bookmark could not be resolved: \(error.localizedDescription, privacy: .public)")
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: entry.path, isDirectory: &isDirectory) else { return .missing }
        guard isDirectory.boolValue else { return .notAFolder }
        if let resolved {
            // The bookmark followed the folder to another place: another folder now sits at the old path.
            // Treat it as moved (P17); the user picks with Locate Folder (Vignesh N4).
            let at = resolved.url.resolvingSymlinksInPath().standardizedFileURL.path
            return at == entry.path || sameFolder(at, entry.path) ? .found(resolved.url) : .missing
        }
        // The bookmark cannot be read (logged above) but the folder is at its path: open the path. In the sandbox
        // without access this shows P15 (Choose Folder Again), never a silent failure.
        return .found(URL(fileURLWithPath: entry.path, isDirectory: true))
    }

    /// Two paths that differ only in letter case and name the same folder on disk (case-insensitive APFS, N5).
    nonisolated static func sameFolder(_ a: String, _ b: String) -> Bool {
        guard a.caseInsensitiveCompare(b) == .orderedSame else { return false }
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let ia = try? URL(fileURLWithPath: a).resourceValues(forKeys: key).fileResourceIdentifier,
              let ib = try? URL(fileURLWithPath: b).resourceValues(forKeys: key).fileResourceIdentifier else { return false }
        return ia.isEqual(ib)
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
