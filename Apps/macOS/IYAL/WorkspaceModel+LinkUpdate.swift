// LINKS-UI (UXC-FILEOPS-01 section 8, L01 to L18): the steps around a rename or move that can change links.
// prepare (off the main thread, with Cancel) -> sheet -> commit (documents and move as one step) -> one Undo.
// The words are in `LinkUpdateSheetContent`; the engine is `LinkUpdateSession` (Packages/DocumentEngine).
// The backup copies of changed documents live in application storage, never inside the workspace.
import AppKit
import Foundation
import MarkdownParser

/// Stops a running `prepare` (L03).
final class LinkCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
}

enum LinkPrepareOutcome: Sendable {
    case ready(LinkUpdateSession)
    case cancelled
    /// L13: too many documents, too much data, too many changes or moves.
    case tooMany
    /// E01.
    case unreadable
    /// The paths are not usable for a link update (E07): the plain rename or move decides what to say.
    case notPossible
}

/// What the link step decided for the caller.
enum LinkUpdateDecision: Sendable {
    /// Do the plain rename or move; no document is changed.
    case plain
    /// Documents and the move were done in one step.
    case committed(LinkRewriteReceipt)
    /// The person cancelled: nothing changed.
    case cancel
    case failed(FileOperationError)
    /// An error sheet was already shown (L18a to L18d); the caller only refreshes the sidebar.
    case reported
}

extension LinkUpdateInput {
    /// The one place where the engine's preview becomes the plain values of the sheet.
    init(preview: LinkUpdatePreview) {
        self.init(
            changes: preview.changes.map { Change(document: $0.document, line: $0.line, oldLink: $0.oldDestination, newLink: $0.newDestination) },
            unchanged: preview.notChanged.map {
                Unchanged(document: $0.document, line: $0.line, link: $0.destination,
                          reason: $0.reason == .indentedLine ? .indentedLine : .oddEscape)
            },
            unchangedCount: preview.notChangedCount,
            notChecked: preview.notChecked.map { item in
                let reason: NotCheckedReason
                switch item.reason {
                case .folderUnreadable: reason = .folderUnreadable
                case .folderTooDeep: reason = .folderTooDeep
                case .fileUnreadable: reason = .fileUnreadable
                case .fileTooBig: reason = .fileTooBig
                }
                return NotChecked(path: item.path, reason: reason)
            },
            notRead: preview.notRead,
            unseenLinkCount: preview.unseenLinkCount)
    }
}

extension WorkspaceModel {
    // MARK: Asking

    /// Waits for the person's answer to the "Update links?" sheet.
    func askLinkUpdate(_ content: LinkUpdateSheetContent, busyDocument: String? = nil) async -> LinkUpdateAnswer {
        await withCheckedContinuation { continuation in
            // A second question while one is still open: the older one is answered with Cancel, so its caller never hangs.
            linkUpdateContinuation?.resume(returning: .cancel)
            linkUpdateContinuation = continuation
            linkSheetCount += 1
            linkUpdateSheet = LinkUpdateSheetState(id: linkSheetCount, content: content, busyDocument: busyDocument)
        }
    }

    /// The window calls this with the button the person pressed (Esc and a closed sheet answer `.cancel`).
    func answerLinkUpdate(_ answer: LinkUpdateAnswer) {
        let continuation = linkUpdateContinuation
        linkUpdateContinuation = nil
        linkUpdateSheet = nil
        continuation?.resume(returning: answer)
    }

    /// A plain alert sheet, answered with the index of the button.
    func askFileSheet(title: String, text: String, buttons: [FileSheet.Button], cancelIndex: Int) async -> Int {
        await withCheckedContinuation { continuation in
            presentFileSheet(title: title, text: text, buttons: buttons, cancelIndex: cancelIndex) { continuation.resume(returning: $0) }
        }
    }

    /// Cancel on the "Checking links..." sheet: stops the check and does nothing else (L03).
    func cancelLinkCheck() { linkCancel?.cancel() }

    // MARK: Prepare, ask, commit

    /// The open document when it has unsaved edits: the one path the update must not write (L14).
    func editedRelativePath() -> String? { isEdited ? selection?.relativePath : nil }

    func prepareLinks(moves: [LinkMove], root: URL) async -> LinkPrepareOutcome {
        let flag = LinkCancelFlag()
        linkCancel = flag
        let progress = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)  // L03: only when it takes longer than half a second
            if !Task.isCancelled { self?.linkCheckShown = true }
        }
        let rootPath = root.path
        let outcome = await Task.detached(priority: .userInitiated) { () -> LinkPrepareOutcome in
            do {
                return .ready(try LinkUpdateSession.prepare(root: rootPath, moves: moves, isCancelled: { flag.isCancelled }))
            } catch let error as LinkUpdateError {
                switch error {
                case .workspaceUnreadable: return .unreadable
                case .tooManyDocuments: return .tooMany
                }
            } catch let error as LinkRewriteError {
                switch error {
                case .cancelled: return .cancelled
                case .tooMuchData, .tooManyEdits, .tooManyMoves: return .tooMany
                default: return .notPossible
                }
            } catch {
                return .notPossible
            }
        }.value
        progress.cancel()
        linkCheckShown = false
        linkCancel = nil
        return outcome
    }

    /// Steps 1 to 3 of section 8 for the moves of one rename or move. The caller does the rest of its own work.
    func linkUpdateStep(moves: [LinkMove], itemName: String, itemCount: Int, root: URL) async -> LinkUpdateDecision {
        switch await prepareLinks(moves: moves, root: root) {
        case .cancelled:
            return .cancel
        case .notPossible:
            return .plain
        case .unreadable:
            return .failed(.noPermission(item: root.lastPathComponent))  // E01
        case .tooMany:
            let answer = await askFileSheet(
                title: "IYAL can\u{2019}t update the links for this many items.",
                text: "Move or rename fewer items at a time. Or choose Don\u{2019}t Update to continue without changing links.",
                buttons: [.init(title: "Cancel"), .init(title: "Don\u{2019}t Update")], cancelIndex: 0)
            return answer == 1 ? .plain : .cancel
        case .ready(let session):
            let content = LinkUpdateSheetContent.make(LinkUpdateInput(preview: session.preview),
                                                      itemName: itemName, itemCount: itemCount)
            guard content.showsSheet else { return .plain }  // L02: nothing to update and nothing unchecked
            var busy: String?
            while true {
                switch await askLinkUpdate(content, busyDocument: busy) {
                case .cancel: return .cancel
                case .dontUpdate: return .plain
                case .update:
                    let result = await commitLinks(session, root: root)
                    switch result {
                    case .success(let receipt): return .committed(receipt)
                    case .failure(let error):
                        if case LinkRewriteWriteError.editInProgress(let path) = error {
                            // L14: save it first. Only Don't Update or OK are offered; OK ends the step.
                            busy = ((editedRelativePath() ?? path) as NSString).lastPathComponent  // the file, also for a folder move
                            if await askLinkUpdate(content, busyDocument: busy) == .dontUpdate { return .plain }
                            return .cancel
                        }
                        if await reportSpecialLinkError(error, root: root) { return .reported }
                        return .failed(Self.fileError(for: error, item: itemName))
                    }
                }
            }
        }
    }

    private func commitLinks(_ session: LinkUpdateSession, root: URL) async -> Result<LinkRewriteReceipt, Error> {
        guard let backup = Self.newLinkBackupDirectory(base: linkBackupBase) else {
            return .failure(FileOperationError.failed(item: root.lastPathComponent,
                                                      reason: "IYAL has no place to keep a backup of the documents."))
        }
        let edited = editedRelativePath()
        let progress = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { self?.linkWriteShown = true }
        }
        defer { progress.cancel(); linkWriteShown = false }
        return await Task.detached(priority: .userInitiated) { () -> Result<LinkRewriteReceipt, Error> in
            do {
                return .success(try session.commit(backupDirectory: backup, isBeingEdited: { Self.isBusy($0, edited: edited) }))
            } catch {
                return .failure(error)
            }
        }.value
    }

    /// The folder that holds one folder per link update: LinkBackups in application storage.
    nonisolated static func backupParent(_ override: URL?) -> URL? {
        if let override { return override.appendingPathComponent("LinkBackups", isDirectory: true) }
        return try? WorkspaceBookmarkStore.appStorageDirectory().appendingPathComponent("LinkBackups", isDirectory: true)
    }

    /// L14: a path is busy when it is the open document with unsaved edits, or a folder that holds it (a folder move
    /// counts the open file inside as busy, also a file the plan did not read; LINKS-UI-F2 does the same in the core).
    nonisolated static func isBusy(_ path: String, edited: String?) -> Bool {
        guard let edited else { return false }
        return path == edited || edited.hasPrefix(path + "/")
    }

    /// Application Support/<bundle id>/LinkBackups/<new folder>. Outside the workspace (the engine refuses a place
    /// inside it).
    nonisolated static func newLinkBackupDirectory(base override: URL?) -> String? {
        guard let parent = backupParent(override) else { return nil }
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        return parent.appendingPathComponent(UUID().uuidString, isDirectory: true).path
    }

    /// L18: the engine's errors in the words of the file operations.
    nonisolated static func fileError(for error: Error, item: String) -> FileOperationError {
        if let known = error as? FileOperationError { return known }
        func name(_ path: String) -> String { (path as NSString).lastPathComponent }
        guard let write = error as? LinkRewriteWriteError else {
            return .failed(item: item, reason: error.localizedDescription)
        }
        switch write {
        case .sourceMissing(let path): return .itemMissing(item: name(path))
        case .destinationExists(let path): return .nameTaken(name: name(path))
        case .destinationFolderMissing(let path): return .folderMissing(folder: name((path as NSString).deletingLastPathComponent))
        case .notAnOrdinaryFile(let path), .unsafeFolder(let path): return .linkOutsideWorkspace(item: name(path))
        case .hardLinked(let path):
            return .failed(item: name(path), reason: "It has more than one name on disk, so IYAL did not change it.")
        case .documentChanged(let path):
            return .failed(item: name(path), reason: "It was changed while IYAL was working. Nothing was changed. Try again.")
        case .editInProgress(let path):
            return .failed(item: name(path), reason: "It has unsaved changes. Save it first, then try again.")
        default:
            return .failed(item: item, reason: "Nothing was changed.")
        }
    }

    // MARK: Undo (L17)

    /// One Undo for the whole step: puts the documents and the name back.
    func performLinkUndo(_ entry: FileEntry) {
        guard let receipt = entry.receipt, let root else { return }
        commitPendingEdit?()
        isChangingFiles = true
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()
            let edited = self?.editedRelativePath()
            let failure: Error? = await Task.detached(priority: .userInitiated) { () -> Error? in
                do {
                    try LinkUpdateSession.undo(receipt, isBeingEdited: { Self.isBusy($0, edited: edited) })
                    return nil
                } catch {
                    return error
                }
            }.value
            self?.finishLinkUndo(entry, failure, root: root)
        }
    }

    private func finishLinkUndo(_ entry: FileEntry, _ failure: Error?, root: URL) {
        defer { changeEnded() }
        guard root == self.root else { return }
        refresh()
        guard let failure else {
            retarget(from: entry.after, to: entry.before)
            fileHistory.dropLastUndo()  // Redo is not offered for this step
            announceNow("Undid \(entry.actionName).")
            checkOpenDocument()  // L15: a clean open document is read again from disk
            return
        }
        let text = Self.undoRefusal(failure)
        if case LinkRewriteWriteError.editInProgress = failure {} else { fileHistory.undoBlocked = true }
        presentFileSheet(title: "Undo is not possible.", text: text, buttons: [.init(title: "OK")], cancelIndex: 0) { _ in }
    }

    nonisolated static func undoRefusal(_ error: Error) -> String {
        func name(_ path: String) -> String { "\u{201C}\((path as NSString).lastPathComponent)\u{201D}" }
        switch error as? LinkRewriteWriteError {
        case .editInProgress(let path)?: return "\(name(path)) has unsaved changes. Save it first."
        case .documentChanged(let path)?: return "\(name(path)) was changed after the links were updated."
        default: return "Something on disk has changed since the links were updated. Nothing was changed."
        }
    }
}

// MARK: Special errors and recovery (L18a to L18d)

extension WorkspaceModel {
    /// Shows the exact sheets of L18a to L18d. Returns false for any other error (the caller maps it).
    func reportSpecialLinkError(_ error: Error, root: URL) async -> Bool {
        guard let write = error as? LinkRewriteWriteError else { return false }
        switch write {
        case .failedAndRolledBack(let step, let message):  // L18a
            _ = await askFileSheet(title: "The links could not be updated.",
                                   text: "Something went wrong, and IYAL put everything back. Nothing was changed.\n\nDetails: \(step): \(message)",
                                   buttons: [.init(title: "OK")], cancelIndex: 0)
            return true
        case .rollbackFailed(let step, let message, let backup):  // L18b: never says "nothing was changed"
            let text = "Some documents may have changed. IYAL kept a copy of the old documents. Do not edit these documents yet. "
                + "Quit and open IYAL again, and IYAL will try to put them back. If that does not work, the old copies are in this folder:\n\n"
                + "\(backup)\n\nDetails: \(step): \(message)"
            let answer = await askFileSheet(title: "The links could not be updated, and IYAL could not put everything back.",
                                            text: text, buttons: [.init(title: "OK"), .init(title: "Show in Finder")], cancelIndex: 0)
            if answer == 1 { Self.showInFinder(backup) }
            return true
        case .recoverFirst(let backup):  // L18c
            _ = await askFileSheet(title: "IYAL must finish an earlier update first.",
                                   text: "An earlier link update did not finish. IYAL will finish it now. Then try again.",
                                   buttons: [.init(title: "OK")], cancelIndex: 0)
            await recoverBackupFolder(backup, root: root)
            return true
        case .manifestInvalid(let backup):  // L18d
            await offerDiscard(backup)
            return true
        default:
            return false
        }
    }

    static func showInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// Runs `recover` on one backup folder. A damaged record goes to L18d.
    private func recoverBackupFolder(_ backup: String, root: URL) async {
        let rootPath = root.path
        let outcome = await Task.detached(priority: .userInitiated) { () -> Result<LinkRewriteWriter.RecoveryReport?, Error> in
            do { return .success(try LinkRewriteWriter.recover(backupDirectory: backup, root: rootPath)) } catch { return .failure(error) }
        }.value
        refresh()
        if case .failure = outcome { await offerDiscard(backup) }
    }

    /// L18d: the old copies stay until the person discards them; Discard Old Copies asks once more.
    private func offerDiscard(_ backup: String) async {
        let text = "The record of the earlier update is damaged. IYAL did not change any document now. The old copies are in this folder:\n\n\(backup)"
        let answer = await askFileSheet(title: "IYAL can\u{2019}t finish the earlier update.", text: text,
                                        buttons: [.init(title: "OK"), .init(title: "Show in Finder"),
                                                  .init(title: "Discard Old Copies", isDestructive: true)], cancelIndex: 0)
        switch answer {
        case 1: Self.showInFinder(backup)
        case 2:
            let sure = await askFileSheet(
                title: "Discard the old copies?",
                text: "IYAL will delete the old copies of the documents in this folder. You will not be able to put the earlier update back.",
                buttons: [.init(title: "Cancel"), .init(title: "Discard Old Copies", isDestructive: true)], cancelIndex: 0)
            if sure == 1 { Self.discardBackupFolder(backup) }
        default: break
        }
    }

    /// Only a folder inside our own LinkBackups folder is ever removed.
    nonisolated static func discardBackupFolder(_ path: String, base override: URL? = nil) {
        guard let base = backupParent(override) else { return }
        let target = URL(fileURLWithPath: path).standardizedFileURL
        guard target.deletingLastPathComponent().path == base.standardizedFileURL.path else { return }
        try? FileManager.default.removeItem(at: target)
    }

    /// L18c: when a folder is opened, earlier link updates that did not finish are finished (or put back) first.
    func recoverEarlierLinkUpdates(root: URL) async {
        let rootPath = root.path
        let override = linkBackupBase
        let results = await Task.detached(priority: .utility) { () -> [(String, Result<LinkRewriteWriter.RecoveryReport?, Error>)] in
            guard let base = WorkspaceModel.backupParent(override),
                  let names = try? FileManager.default.contentsOfDirectory(atPath: base.path) else { return [] }
            return names.sorted().map { name in
                let folder = base.appendingPathComponent(name, isDirectory: true).path
                do { return (folder, .success(try LinkRewriteWriter.recover(backupDirectory: folder, root: rootPath))) } catch { return (folder, .failure(error)) }
            }
        }.value
        guard root == self.root else { return }
        var putBack = 0
        var damaged: String?
        for (folder, result) in results {
            switch result {
            case .success(let report?): putBack += report.movedBack.count + report.restoredDocuments.count
            case .success(nil): break
            case .failure(let error):
                // A record of another workspace is not ours to touch.
                if case LinkRewriteWriteError.manifestInvalid(let why) = error, why != "another workspace", damaged == nil { damaged = folder }
            }
        }
        if putBack > 0 {
            refresh()
            _ = await askFileSheet(title: "IYAL finished an earlier link update.",
                                   text: "IYAL finished an earlier link update and put back \(putBack) documents.",
                                   buttons: [.init(title: "OK")], cancelIndex: 0)
        }
        if let damaged { await offerDiscard(damaged) }
    }
}
