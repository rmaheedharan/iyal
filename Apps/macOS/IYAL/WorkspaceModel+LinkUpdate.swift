// LINKS-UI (UXC-FILEOPS-01 section 8, L01 to L18): the steps around a rename or move that can change links.
// prepare (off the main thread, with Cancel) -> sheet -> commit (documents and move as one step) -> one Undo.
// The words are in `LinkUpdateSheetContent`; the engine is `LinkUpdateSession` (Packages/DocumentEngine).
// The backup copies of changed documents live in application storage, never inside the workspace.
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
                text: "You can still do it. The links will stay as they are.",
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
                            busy = (path as NSString).lastPathComponent
                            if await askLinkUpdate(content, busyDocument: busy) == .dontUpdate { return .plain }
                            return .cancel
                        }
                        return .failed(Self.fileError(for: error, item: itemName))
                    }
                }
            }
        }
    }

    private func commitLinks(_ session: LinkUpdateSession, root: URL) async -> Result<LinkRewriteReceipt, Error> {
        guard let backup = Self.newLinkBackupDirectory() else {
            return .failure(FileOperationError.failed(item: root.lastPathComponent,
                                                      reason: "IYAL has no place to keep a backup of the documents."))
        }
        let edited = editedRelativePath()
        return await Task.detached(priority: .userInitiated) { () -> Result<LinkRewriteReceipt, Error> in
            do {
                return .success(try session.commit(backupDirectory: backup, isBeingEdited: { $0 == edited }))
            } catch {
                return .failure(error)
            }
        }.value
    }

    /// Application Support/<bundle id>/LinkBackups/<new folder>. Outside the workspace (the engine refuses a place
    /// inside it).
    nonisolated static func newLinkBackupDirectory() -> String? {
        guard let base = try? WorkspaceBookmarkStore.appStorageDirectory() else { return nil }
        let parent = base.appendingPathComponent("LinkBackups", isDirectory: true)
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
                    try LinkUpdateSession.undo(receipt, isBeingEdited: { $0 == edited })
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
