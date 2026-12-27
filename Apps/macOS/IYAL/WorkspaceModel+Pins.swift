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
        keepPins(list, for: root)
    }

    /// A pin whose file is gone: the user removes it from the Quick Open list.
    func removePin(_ path: String) {
        guard let root else { return }
        var list = pinned
        list.unpin(path)
        keepPins(list, for: root)
    }

    /// The app renamed or moved a file or folder: its pins follow (`retarget` calls this).
    /// Acts only when both places are inside the open folder (a move out of it is not a rename of a pin).
    func followPins(from old: URL, to new: URL) {
        guard let root else { return }
        let base = PathKey.of(root)
        func inside(_ u: URL) -> Bool { PathKey.of(u).hasPrefix(base + "/") }
        guard inside(old), inside(new) else { return }
        let oldPath = relativePath(of: old), newPath = relativePath(of: new)
        var list = pinned
        guard list.renamed(from: oldPath, to: newPath) else { return }
        keepPins(list, for: root)
    }

    /// Takes the new list and saves it. When the app cannot save it (a damaged or newer file, a full disk), the user is
    /// told once in this window; the list still works until the window closes.
    private func keepPins(_ list: PinnedDocuments, for root: URL) {
        pinned = list
        guard PinnedStore.shared?.save(list, for: root) == false, !pinsSaveWarned, errorMessage == nil else { return }
        pinsSaveWarned = true
        errorTitle = "Pinned documents could not be saved"
        errorMessage = "IYAL could not save your pinned documents. They keep working until you close this window."
    }

    /// Pins whose file is not in the listing. Empty while the folder is still being listed.
    var missingPins: [String] {
        guard !isLoading, root != nil else { return [] }
        return pinned.missing(existing: Set(files.map(\.relativePath)))
    }
}
