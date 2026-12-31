// FR-WS-006, AC-WORK-010, AC-WORK-006 (DOC-STATE-1): a file opens where the user left it. The place (caret and scroll)
// is kept in the app's own storage, never in the workspace. It is only a hint: a file whose size or date changed
// since is opened as it was before (no place), and the caret is clamped to the text.
import Foundation
import MarkdownParser

extension WorkspaceModel {
    /// One store for every window. Nil if the app's storage folder cannot be found (then nothing is kept).
    static let sharedViewStateStore: DocumentViewStateStore? = {
        guard let dir = try? WorkspaceBookmarkStore.appStorageDirectory() else { return nil }
        return DocumentViewStateStore(directory: dir)
    }()

    /// The size and the date the file has on disk now, or nil when it cannot be read.
    private static func diskIdentity(of url: URL) -> (size: Int64, modified: Date)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (a[.size] as? NSNumber)?.int64Value, let modified = a[.modificationDate] as? Date else { return nil }
        return (size, modified)
    }

    /// Keeps the place of the open file. Called before the window shows another file, closes it, or the app quits.
    func rememberViewPlace() {
        guard let file = selection, let store = viewStateStore, let place = readViewPlace?(),
              let identity = Self.diskIdentity(of: file.url) else { return }
        store.remember(place, forPath: file.url.path, size: identity.size, modified: identity.modified)
    }

    /// Looks up the place of the file that is about to open; the editor takes it once it has the text.
    func prepareViewPlace(for file: WorkspaceFile) {
        pendingViewPlace = nil
        guard let store = viewStateStore, let identity = Self.diskIdentity(of: file.url) else { return }
        pendingViewPlace = store.state(forPath: file.url.path, size: identity.size, modified: identity.modified)
    }

    /// The place to show now. Asked by the editor; it is given once.
    func takeViewPlace() -> DocumentViewState? {
        defer { pendingViewPlace = nil }
        return pendingViewPlace
    }
}
