// UI state for the workspace shell. Logic lives in WorkspaceFiles. AC-WORK-002, AC-DOC-006; AC-WORK-003/004 partial.
// Folder tree (SHIP-04): FR-WS-002; UXC-SHELL-01-S03..S05, S22, S25. Listing runs off the main thread.
// Unsaved edits (SHIP-05): FR-WS-005 (visible state, part), AC-DOC-006; UXC-EDIT-01 E01, E02, S01..S06, L01..L05, F01, F02.
// One model per window (PR #6 item 6). The window shows the sheet; this model decides what each answer does.
// Reopen last folder (SHIP-07): FR-WS-006 (FR-WS-006-AC-001), AC-WORK-010; UXC-SHELL-01-P06, P17..P19, R03.
// Live folder updates (SHIP-08): FR-WS-002, AC-WORK-006 (part); UXC-SHELL-01-S24. See WorkspaceWatcher.
import Foundation
import Observation

/// An action that would replace the editor text (UXC-EDIT-01 section 1, "losing action").
enum LosingAction: Equatable, Sendable {
    case selectFile(WorkspaceFile)
    case openFolder(URL)
    case closeWindow
}

/// The three answers of the Save / Don't Save / Cancel sheet (UXC-EDIT-01 section 3).
enum UnsavedChoice: Sendable {
    case save
    case dontSave
    case cancel
}

@MainActor
@Observable
final class WorkspaceModel {
    private(set) var root: URL?
    /// Sidebar tree of the open folder.
    private(set) var tree = WorkspaceTree(nodes: [], rootUnreadable: false)
    /// True while the folder is being listed in the background.
    private(set) var isLoading = false
    /// Row selected in the sidebar (a folder or a file), by `WorkspaceNode.id`.
    private(set) var sidebarSelection: String?
    /// File shown in the content area. Selecting a folder does not change it (UXC-SHELL-01-S22).
    private(set) var selection: WorkspaceFile?
    /// The task listing the folder; tests await it.
    private(set) var loadTask: Task<Void, Never>?
    private var loadGeneration = 0
    var text: String = ""
    private var savedText: String = ""
    var errorMessage: String?
    /// Title of the error alert; nil uses the app name.
    var errorTitle: String?
    /// The losing action waiting for an answer on the unsaved-changes sheet. Only one at a time (UXC-EDIT-01-S06).
    private(set) var pendingAction: LosingAction?
    /// Bumped when a sidebar pick is held or cancelled, so the sidebar redraws the edited file as selected (L01).
    private(set) var sidebarRevision = 0
    private var scopedRoot: URL?
    private var previousAccessGranted = false
    /// App-owned record of recent folders (SHIP-07). Nil means nothing is remembered (most unit tests).
    let recentStore: WorkspaceBookmarkStore?
    /// A remembered folder that could not be opened, shown instead of the workspace (P17..P19).
    private(set) var missingFolder: MissingFolder?
    /// The Open Recent check in progress; tests await it.
    private(set) var recentTask: Task<Void, Never>?
    /// Watches the open folder for changes made outside the app (SHIP-08). Nil when no folder is open.
    @ObservationIgnored
    private(set) var watcher: WorkspaceWatcher?
    /// Number of listings published after a change on disk; tests read it.
    private(set) var liveRefreshCount = 0
    /// The folder to add to Open Recent once its first listing succeeds (SHIP-07 follow-up: a folder that
    /// cannot be listed is not remembered).
    @ObservationIgnored
    private var folderToRemember: URL?
    /// Bumped by every Open Recent and every folder open; a recent-folder check that finishes later is dropped.
    @ObservationIgnored
    private var recentRequest = 0

    init(recentStore: WorkspaceBookmarkStore? = nil) {
        self.recentStore = recentStore
    }

    /// Markdown files in tree order.
    var files: [WorkspaceFile] { tree.allFiles.filter(\.isMarkdown).compactMap(\.file) }

    /// The selected file can be shown and edited as text.
    var selectionIsMarkdown: Bool {
        guard let selection else { return false }
        return WorkspaceFiles.markdownExtensions.contains(selection.url.pathExtension.lowercased())
    }

    var isEdited: Bool { selection != nil && text != savedText }

    /// The name the window title shows for the document (UXC-EDIT-01 section 1).
    var documentName: String { selection?.relativePath ?? root?.lastPathComponent ?? missingFolder?.name ?? "IYAL" }

    var windowTitle: String {
        isEdited ? "\(documentName) \u{2014} Edited" : documentName
    }

    /// Sheet text, UXC-EDIT-01 section 3.
    var unsavedSheetTitle: String {
        "Do you want to save the changes you made to \u{201C}\(documentName)\u{201D}?"
    }
    static let unsavedSheetMessage = "Your changes will be lost if you don\u{2019}t save them."

    // MARK: Losing actions (UXC-EDIT-01 section 4)

    /// Open Folder after the open panel returned a folder (L03). Asks first when the document is edited.
    func requestOpen(folder: URL) {
        if isEdited { ask(.openFolder(folder)) } else { open(folder: folder) }
    }

    /// Window close (L02). Returns true when the window may close now; otherwise the sheet is (or already was) asked.
    func requestClose() -> Bool {
        if pendingAction != nil { return false }
        guard isEdited else { return true }
        ask(.closeWindow)
        return false
    }

    /// Holds the action until the user answers. A second losing action while one waits is ignored (S06).
    private func ask(_ action: LosingAction) {
        guard pendingAction == nil else { return }
        pendingAction = action
        sidebarRevision += 1
    }

    /// Applies the user's answer to the waiting action. Returns `.closeWindow` when the window should now close;
    /// every other action is done here. Save that fails keeps the edits and cancels the action (S02, F02).
    @discardableResult
    func resolvePending(_ choice: UnsavedChoice) -> LosingAction? {
        guard let action = pendingAction else { return nil }
        pendingAction = nil
        switch choice {
        case .cancel:
            sidebarRevision += 1
            return nil
        case .save:
            save()
            if isEdited { sidebarRevision += 1; return nil }
        case .dontSave:
            // Nothing is written; the file on disk is untouched (S03).
            text = savedText
        }
        switch action {
        case .selectFile(let file):
            select(file)
            return nil
        case .openFolder(let folder):
            open(folder: folder)
            return nil
        case .closeWindow:
            return .closeWindow
        }
    }

    /// Quit answer for this window (L04). Returns true when quitting may go on.
    func quitDecision(_ choice: UnsavedChoice) -> Bool {
        switch choice {
        case .save: return saveForQuit()
        case .dontSave: return true
        case .cancel: return false
        }
    }

    func open(folder: URL) {
        if isEdited {
            ask(.openFolder(folder))
            return
        }
        recentRequest += 1
        // Stop watching the old folder before its access ends, so the old stream never runs without access
        // (Yazhini 4).
        watcher = nil
        if let previous = scopedRoot, previousAccessGranted { previous.stopAccessingSecurityScopedResource() }
        previousAccessGranted = folder.startAccessingSecurityScopedResource()
        scopedRoot = folder
        root = folder
        missingFolder = nil
        folderToRemember = folder
        selection = nil
        sidebarSelection = nil
        text = ""
        savedText = ""
        // Watch first, then list: a change made while the first listing runs is not missed.
        watcher = WorkspaceWatcher(root: folder) { [weak self] in
            Task { @MainActor in self?.folderChangedOnDisk(folder) }
        }
        reload()
    }

    /// The watcher saw a change below `folder` (SHIP-08). Ignored if another folder was opened since.
    private func folderChangedOnDisk(_ folder: URL) {
        guard folder == root else { return }
        refresh()
    }

    /// Lists the open folder again without clearing the sidebar, so the rows, the selection and the scroll
    /// position stay while the new listing is made (UXC-SHELL-01-S24). The selection is kept by path.
    func refresh() {
        list(clearing: false)
    }

    /// Lists the open folder on a background thread and publishes the result on the main actor.
    /// A newer request wins: results of an older one are dropped.
    func reload() {
        list(clearing: true)
    }

    private func list(clearing: Bool) {
        guard let folder = root else { return }
        loadGeneration += 1
        let generation = loadGeneration
        if clearing {
            isLoading = true
            tree = WorkspaceTree(nodes: [], rootUnreadable: false)
        }
        loadTask = Task { [weak self] in
            let listed = await Task.detached(priority: .userInitiated) {
                WorkspaceFiles.listTree(in: folder)
            }.value
            guard let self else { return }
            guard generation == self.loadGeneration else {
                // SHIP-07-F: a newer listing replaced this one (for example the watcher saw a change while this
                // one ran). Its result is dropped, but this task ends only when the newest listing has ended, so
                // whoever awaits any listing sees the folder listed and remembered, never a half-done state.
                // Each newer task has a higher generation, so this chain always ends.
                await self.loadTask?.value
                return
            }
            // Same rows: no redraw (a Git command touching only .git, a save of the open file).
            if listed != self.tree { self.tree = listed }
            if !clearing { self.liveRefreshCount += 1 }
            self.isLoading = false
            self.rememberAfterListing(folder, listed)
        }
    }

    /// Adds the folder to Open Recent after its first listing succeeds. The folder opens even if it cannot be
    /// remembered; the failure is logged, never hidden (Yazhini R1). This also makes a fresh bookmark each time,
    /// which replaces a stale one. Security-scoped access is still held here, because `open` started it.
    private func rememberAfterListing(_ folder: URL, _ listed: WorkspaceTree) {
        guard folderToRemember == folder, !listed.rootUnreadable else { return }
        folderToRemember = nil
        do {
            try recentStore?.remember(folder)
        } catch {
            recentsLog.error("could not remember the folder: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Sidebar row selection. Folders only select (S22); files open in the content area.
    func selectRow(_ id: String?) {
        guard let id else { return }
        guard let node = findNode(id, in: tree.nodes) else { return }
        switch node.kind {
        case .accessNeeded:
            return
        case .folder:
            sidebarSelection = id
        case .file:
            select(node.file)
            if selection == node.file && pendingAction == nil { sidebarSelection = id }
        }
    }

    private func findNode(_ id: String, in list: [WorkspaceNode]) -> WorkspaceNode? {
        for n in list {
            if n.id == id { return n }
            if let c = n.children, let hit = findNode(id, in: c) { return hit }
        }
        return nil
    }

    func select(_ file: WorkspaceFile?) {
        guard file != selection else { return }
        if isEdited {
            // L01: ask; the sidebar keeps the edited file selected until the user answers.
            if let file { ask(.selectFile(file)) }
            return
        }
        guard let file else { selection = nil; text = ""; savedText = ""; return }
        guard WorkspaceFiles.markdownExtensions.contains(file.url.pathExtension.lowercased()) else {
            // Shown normally, opens to a placeholder (UXC-SHELL-01-S06); never read or written.
            selection = file
            sidebarSelection = file.relativePath
            text = ""
            savedText = ""
            return
        }
        do {
            let loaded = try WorkspaceFiles.read(file)
            selection = file
            sidebarSelection = file.relativePath
            text = loaded
            savedText = loaded
        } catch {
            errorTitle = nil
            errorMessage = "Could not open \(file.relativePath): \(error.localizedDescription)"
        }
    }

    func save() {
        guard let file = selection, selectionIsMarkdown, isEdited else { return }
        do {
            try WorkspaceFiles.save(text, to: file)
            savedText = text
        } catch {
            // UXC-EDIT-01-F01: the edits and the Edited mark stay.
            errorTitle = "The document \u{201C}\(documentName)\u{201D} could not be saved."
            errorMessage = "\(error.localizedDescription) Your changes are still in the window."
        }
    }

    /// Result used by the quit guard. Returns true when it is safe to proceed (saved or nothing to save).
    func saveForQuit() -> Bool {
        save()
        return !isEdited
    }
}

/// A remembered folder that is not where it was (UXC-SHELL-01-P17..P19).
struct MissingFolder: Equatable, Sendable {
    let entry: RecentFolder
    let location: FolderLocation

    var name: String { entry.name }

    var title: String {
        if case .unavailable(let volume) = location { return "\u{201C}\(volume)\u{201D} Is Not Available" }
        return "Can\u{2019}t Find \u{201C}\(name)\u{201D}"
    }

    var message: String {
        switch location {
        case .unavailable(let volume):
            return "\u{201C}\(volume)\u{201D} is not available. Reconnect it, then choose Retry."
        case .notAFolder:
            return "This location is no longer a folder. Last known location: \(entry.path)."
        case .missing, .found:
            return "The folder was moved, renamed or deleted. Last known location: \(entry.path)."
        }
    }

    var offersRetry: Bool {
        if case .unavailable = location { return true }
        return false
    }
}

// MARK: Recent folders (SHIP-07)

extension WorkspaceModel {
    var recentFolders: [RecentFolder] { recentStore?.recents ?? [] }

    /// First window at launch: reopen the last folder without asking (FR-WS-006-AC-001, R03).
    func restoreAtLaunch() {
        guard root == nil, missingFolder == nil, let store = recentStore,
              store.claimLaunchRestore(), let last = store.last else { return }
        openRecent(last)
    }

    /// File > Open Recent, launch restore and Retry. The folder is checked first; a missing one is never
    /// dropped from the list silently (P06). With a folder already open, the problem is an alert, so the open
    /// workspace and its edits stay as they are.
    /// The folder check runs off the main thread, so a dead network disk cannot freeze launch (Vignesh N1).
    func openRecent(_ entry: RecentFolder) {
        guard let store = recentStore else { return }
        let coder = store.bookmarkCoder
        recentRequest += 1
        let request = recentRequest
        recentTask = Task { [weak self] in
            let location = await Task.detached(priority: .userInitiated) {
                WorkspaceBookmarkStore.locate(entry, coder: coder)
            }.value
            // SHIP-07 review follow-up 1 (Vignesh): the user opened another folder (or chose another recent one)
            // while the check ran, so a late answer, such as a slow launch restore, must not replace it.
            guard let self, request == self.recentRequest else { return }
            self.applyRecent(entry, at: location)
        }
    }

    private func applyRecent(_ entry: RecentFolder, at location: FolderLocation) {
        if case .found(let url) = location {
            requestOpen(folder: url)
        } else if root == nil {
            missingFolder = MissingFolder(entry: entry, location: location)
        } else {
            let problem = MissingFolder(entry: entry, location: location)
            errorTitle = problem.title
            errorMessage = problem.message
        }
    }

    /// Retry (P18).
    func retryMissingFolder() {
        guard let missing = missingFolder else { return }
        openRecent(missing.entry)
    }

    /// Clear Menu (P06).
    func clearRecentFolders() {
        do {
            try recentStore?.clear()
        } catch {
            recentsLog.error("could not clear recent folders: \(error.localizedDescription, privacy: .public)")
        }
    }
}
