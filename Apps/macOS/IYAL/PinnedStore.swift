// Pinned documents (FR-WS-006, AC-WORK-017): where the lists are kept. One file in the app's own storage
// (Application Support/<bundle id>/PinnedDocuments.json), never inside a workspace. A file that cannot be read is
// never written over (the user's pins are not lost by a damaged or newer file).
import Foundation
import MarkdownParser

@MainActor
final class PinnedStore {
    static let fileName = "PinnedDocuments.json"

    static let shared: PinnedStore? = {
        guard let dir = try? WorkspaceBookmarkStore.appStorageDirectory() else { return nil }
        return PinnedStore(directory: dir)
    }()

    let fileURL: URL
    private var library: PinnedLibrary
    private var writable: Bool

    init(directory: URL) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: fileURL) {
            library = PinnedLibrary.decoded(from: data)
            writable = PinnedLibrary.isReadable(data)
        } else {
            library = PinnedLibrary()
            writable = !FileManager.default.fileExists(atPath: fileURL.path)   // present but unreadable: leave it alone
        }
    }

    static func key(for folder: URL) -> String { folder.resolvingSymlinksInPath().standardizedFileURL.path }

    func pins(for folder: URL) -> PinnedDocuments { library.list(for: Self.key(for: folder)) }

    /// Remembers the list. Returns false when it could not be saved (the list still works until the window closes).
    @discardableResult
    func save(_ list: PinnedDocuments, for folder: URL) -> Bool {
        library.set(list, for: Self.key(for: folder))
        guard writable else { return false }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try library.encoded().write(to: fileURL, options: [.atomic])
            return true
        } catch { return false }
    }
}
