// Tabs that were open (TABS-1, R01): where the lists are kept. One file in the app's own storage
// (Application Support/<bundle id>/OpenTabs.json), never inside a workspace. A file that cannot be read is never
// written over.
import Foundation

@MainActor
final class OpenTabsStore {
    static let fileName = "OpenTabs.json"

    static let shared: OpenTabsStore? = {
        guard let dir = try? WorkspaceBookmarkStore.appStorageDirectory() else { return nil }
        return OpenTabsStore(directory: dir)
    }()

    let fileURL: URL
    private var library: OpenTabsLibrary
    private var writable: Bool

    init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: fileURL) {
            library = OpenTabsLibrary.decoded(from: data)
            writable = OpenTabsLibrary.isReadable(data)
        } else {
            library = OpenTabsLibrary()
            writable = !FileManager.default.fileExists(atPath: fileURL.path)
        }
    }

    static func key(for folder: URL) -> String { folder.resolvingSymlinksInPath().standardizedFileURL.path }

    func record(for folder: URL) -> OpenTabsRecord? { library.record(for: Self.key(for: folder)) }

    /// Keeps the tabs of `folder`. Writes only when something changed. A failed save is silent: it is a convenience.
    func save(_ record: OpenTabsRecord?, for folder: URL) {
        let key = Self.key(for: folder)
        guard library.record(for: key) != record else { return }
        library.set(record, for: key)
        guard writable else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try library.encoded().write(to: fileURL, options: [.atomic])
        } catch {}
    }
}
