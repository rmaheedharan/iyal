// Recently opened documents (QOPEN-2, AC-WORK-010): where the lists are kept. One file in the app's own storage
// (Application Support/<bundle id>/RecentFiles.json), never inside a workspace. A file that cannot be read is never
// written over.
import Foundation

@MainActor
final class RecentFilesStore {
    static let fileName = "RecentFiles.json"

    static let shared: RecentFilesStore? = {
        guard let dir = try? WorkspaceBookmarkStore.appStorageDirectory() else { return nil }
        return RecentFilesStore(directory: dir)
    }()

    let fileURL: URL
    private var library: RecentFilesLibrary
    private var writable: Bool

    init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: fileURL) {
            library = RecentFilesLibrary.decoded(from: data)
            writable = RecentFilesLibrary.isReadable(data)
        } else {
            library = RecentFilesLibrary()
            writable = !FileManager.default.fileExists(atPath: fileURL.path)
        }
    }

    static func key(for folder: URL) -> String { folder.resolvingSymlinksInPath().standardizedFileURL.path }

    func recent(for folder: URL) -> RecentFiles { library.list(for: Self.key(for: folder)) }

    /// A file of `folder` was opened. Returns the new list. A failed save is silent: the list is a convenience.
    @discardableResult
    func noteOpened(_ path: String, in folder: URL) -> RecentFiles {
        var list = recent(for: folder)
        list.opened(path)
        library.set(list, for: Self.key(for: folder))
        guard writable else { return list }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try library.encoded().write(to: fileURL, options: [.atomic])
        } catch {}
        return list
    }
}
