// Pinned documents (FR-WS-006, AC-WORK-017). The list lives in the app's own storage (`PinnedStore`), never in the
// workspace. The first screen for it is Quick Open: pinned documents come first. Pure rules are in `PinnedDocuments`.
import Foundation
import MarkdownParser

extension WorkspaceModel {
    /// Reads the list of the folder that was just opened.
    func loadPins() {
        pinned = root.flatMap { PinnedStore.shared?.pins(for: $0) } ?? PinnedDocuments()
    }

    var canTogglePin: Bool { root != nil && selection != nil }

    var selectionIsPinned: Bool { selection.map { pinned.contains($0.relativePath) } ?? false }

    /// File > Pin Document / Unpin Document.
    func togglePin() {
        guard let file = selection, let root else { return }
        var list = pinned
        if list.contains(file.relativePath) {
            list.unpin(file.relativePath)
            announceNow("Unpinned \(file.url.lastPathComponent).")
        } else {
            do {
                try list.pin(file.relativePath)
                announceNow("Pinned \(file.url.lastPathComponent).")
            } catch {
                announceNow("You can pin up to \(PinnedDocuments.maxPins) documents. Unpin one first.")
                return
            }
        }
        pinned = list
        PinnedStore.shared?.save(list, for: root)
    }

    /// A pin whose file is gone: the user removes it from the Quick Open list.
    func removePin(_ path: String) {
        guard let root else { return }
        var list = pinned
        list.unpin(path)
        pinned = list
        PinnedStore.shared?.save(list, for: root)
    }

    /// The app renamed or moved a file or folder: its pins follow (`retarget` calls this).
    func followPins(from oldPath: String, to newPath: String) {
        guard let root, !oldPath.isEmpty else { return }
        var list = pinned
        guard list.renamed(from: oldPath, to: newPath) else { return }
        pinned = list
        PinnedStore.shared?.save(list, for: root)
    }

    /// Pins whose file is not in the listing. Empty while the folder is still being listed.
    var missingPins: [String] {
        guard !isLoading, root != nil else { return [] }
        return pinned.missing(existing: Set(files.map(\.relativePath)))
    }
}
