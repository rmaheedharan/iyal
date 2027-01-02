// UI state for the workspace shell. Logic lives in WorkspaceFiles. AC-WORK-002, AC-DOC-006; AC-WORK-003/004 partial.
// Folder tree (SHIP-04): FR-WS-002; UXC-SHELL-01-S03..S05, S22, S25. Listing runs off the main thread.
// Unsaved edits (SHIP-05): FR-WS-005 (visible state, part), AC-DOC-006; UXC-EDIT-01 E01, E02, S01..S06, L01..L05, F01, F02.
// One model per window (PR #6 item 6). The window shows the sheet; this model decides what each answer does.
// Reopen last folder (SHIP-07): FR-WS-006 (FR-WS-006-AC-001), AC-WORK-010; UXC-SHELL-01-P06, P17..P19, R03.
// Live folder updates (SHIP-08): FR-WS-002, AC-WORK-006 (part); UXC-SHELL-01-S24. See WorkspaceWatcher.
// Changed on disk (SHIP-10): AC-WORK-006; UXC-SHELL-01-X01..X06, X11, X13; decision P-1 / D9(b). See the
// "Changes on disk" extension below and ExternalChangeBanner.
// Unreadable file (M1-06, SHIP-10-F9): AC-WORK-006, DR-K4-001; UXC-SHELL-01-X16, X17. The banner says why and how
// to fix it, and offers Try Again, Keep My Text and Close.
// Deleted banner at once (M1-07, SHIP-10-F2, F10): AC-WORK-006; UXC-SHELL-01-X02, X05. A save that finds the file
// gone shows the banner at once; a background check reads a missing file once more after 500 ms first.
// New Markdown file (SHIP-11 part b): FR-WS-003, AC-WORK-007, 008, 009; UXC-FILEOPS-01 T01, T02, M01, N01..N05, N07,
// N08, NR01..NR07, E01..E07, E09, A01. See the "New Markdown file" extension below; the core is WorkspaceFileOperations.
// Save through the engine (M1-22): AC-DOC-006, AC-WORK-013, FR-EXP-001. The open file lives in a `DocumentEditor`
// (package DocumentEngine), and every change of the window text is a typed edit there.
// Save off the main actor (M1-22-F2): `save()` takes the bytes from the engine and returns; `WorkspaceFiles.write`
// writes, reads back and checks them on a background thread, and `finishSave` records the result here. The user can
// type all that time. One save runs at a time. The document stays marked Edited until the save is proven, and
// everything that would replace the document, close the window or quit waits for it. See "Save" below.
// Autosave into the file (M1-24a): UXC-AUTOSAVE-01. Timer and states in WorkspaceModel+Autosave; it saves through `save`.
import Foundation
import MarkdownParser
import Observation

/// An action that would replace the editor text (UXC-EDIT-01 section 1, "losing action").
enum LosingAction: Equatable, Sendable {
    case selectFile(WorkspaceFile)
    case openFolder(URL)
    case closeWindow
    /// Close on the "moved or deleted" banner (UXC-SHELL-01-X05): back to the placeholder.
    case closeDocument
    /// New Markdown File (SHIP-11): the new empty file opens in the window, so edits are asked about first.
    /// `folder` is the target folder and `relativePath` its path in the workspace ("" for the root).
    case newMarkdownFile(folder: URL, relativePath: String)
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
    var sidebarSelection: String? {
        didSet { if sidebarSelection != oldValue { updateNewFileAvailability() } }
    }
    /// File shown in the content area. Selecting a folder does not change it (UXC-SHELL-01-S22).
    var selection: WorkspaceFile?
    /// The pinned documents of the open folder (AC-WORK-017); see `WorkspaceModel+Pins.swift`.
    var pinned = PinnedDocuments()
    @ObservationIgnored var pinsSaveWarned = false
    /// Files whose hard-link warning was shown in this window (HARDLINK-001): once each.
    @ObservationIgnored var hardLinkWarned = Set<String>()
    /// The task listing the folder; tests await it.
    private(set) var loadTask: Task<Void, Never>?
    private var loadGeneration = 0
    var text: String = "" {
        didSet {
            // A change that did not come from loading a file is a user edit: it makes undo history (P-1), and
            // Undo Reload from Disk would now drop that typing, so the restore point is dropped instead.
            guard !loadingText, text != oldValue else { return }
            hasUndoHistory = true
            textBeforeReload = nil
            typeIntoEngine()
            noteEditForAutosave()
        }
    }
    private var savedText: String = ""
    @ObservationIgnored private var loadingText = false
    /// The user has changed the text since the file was loaded (P-1: "the undo stack is empty").
    @ObservationIgnored private(set) var hasUndoHistory = false
    /// The bytes the app last read or wrote for the open file. A save checks the disk against them first.
    @ObservationIgnored private var diskBaseline: Data?
    /// M1-22: the open document in the engine. It holds the bytes last saved or adopted; nil for no document.
    @ObservationIgnored private(set) var document: DocumentEditor?
    /// M1-22: why the engine refused the latest edit (read only, a NUL character, the byte order mark), or nil.
    /// The window keeps the text; Save shows the same reason in words. Cleared by the next edit the engine takes.
    @ObservationIgnored private(set) var engineRefusal: Error?
    /// M1-22: the engine's own dirty state for the bytes it holds (false after a confirmed save). The Edited mark
    /// still follows the window text (`isEdited`) until the editor (M1-21) sends its edits to the engine directly.
    var engineIsDirty: Bool { document?.isDirty ?? false }
    /// M1-22-F2: the window text that the running save writes; nil while no save runs.
    private var savingText: String?
    /// The running (or last) save, with everything that `finishSave` does; quit and tests await it.
    @ObservationIgnored private(set) var saveTask: Task<Void, Never>?
    /// Who asked for the running save. Cmd+S during an autosave raises it, so a failure answers the user.
    @ObservationIgnored private var savingKind = SaveKind.manual
    /// Save was asked again while a save ran, and the text had changed: the newer text is saved next.
    @ObservationIgnored private var saveAgain: SaveKind?
    /// A folder event came while a save ran: the disk is read again when the save ends.
    @ObservationIgnored private var checkDiskAfterSave = false
    /// A losing action that waits for the running save.
    @ObservationIgnored private var held: HeldAction?
    /// Makes the writer of each save. Tests put a slow or failing one here.
    @ObservationIgnored var makeSafeSave: @Sendable () -> SafeSave = { SafeSave() }
    /// STATUS-ENC: "UTF-8, LF" for the status bar; set when a file is put in the window. Display only.
    private(set) var fileFormat: String?
    /// Set by the window: closes it when a held Close Window may go on. The window asks its own close questions again.
    @ObservationIgnored var closeWindow: (@MainActor () -> Void)?
    /// M1-24a: the app's autosave choice; nil means autosave is off (most unit tests).
    let autosaveSettings: AutosaveSettings?
    @ObservationIgnored var autosave = AutosaveState()
    /// Why the last autosave could not write (UXC-AUTOSAVE-01 section 5), or nil.
    var autosaveProblem: AutosaveProblem?
    /// Looks at the disk for what stops a save (read-only, a link out of the folder). Tests put a slow one here.
    @ObservationIgnored var autosaveObstacle: @Sendable (WorkspaceFile) -> AutosaveProblem? = { AutosaveProblem.obstacle(for: $0) }
    /// The check whether a read-only file can be written again; tests await it.
    @ObservationIgnored var autosaveCheckTask: Task<Void, Never>?
    /// The user chose Keep My Version (or a save could not be confirmed): the window differs from the disk even if the
    /// text equals what was loaded.
    private var keptOverDisk = false
    /// The user chose Keep My Text on the "can't be read" banner (M1-06). Background checks do not show it again
    /// until the file can be read again, another document opens, or a save fails because of it.
    @ObservationIgnored private(set) var unreadableDismissed = false
    /// Bumped whenever the open document is loaded or saved; a disk check started before is dropped.
    @ObservationIgnored var documentGeneration = 0
    @ObservationIgnored private var diskCheckRequest = 0
    /// The disk check in progress (SHIP-10); tests await it.
    @ObservationIgnored private(set) var diskCheckTask: Task<Void, Never>?
    /// The open file changed on disk and the user must choose, or it was moved or deleted (banner).
    var externalChange: ExternalChange? {
        didSet { if externalChange != oldValue { updateAutosave() } }
    }
    /// Short status shown as the window subtitle, such as "Updated from disk" (UXC-SHELL-01-X01).
    private(set) var statusNotice: String?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// Text for VoiceOver to announce politely; the view posts it (X01, X06).
    private(set) var announcement: Announcement?
    @ObservationIgnored private var lastAnnouncement: (path: String, at: Date)?
    /// The window text just before a reload from disk, for Edit > Undo Reload from Disk (P-1 restore command).
    private(set) var textBeforeReload: String?
    var errorMessage: String?
    /// M1-12f (D07, D08): the file that could not be opened, explained in the content area. nil when none.
    private(set) var openProblem: OpenProblem?
    /// Title of the error alert; nil uses the app name.
    var errorTitle: String?
    /// The losing action waiting for an answer on the unsaved-changes sheet. Only one at a time (UXC-EDIT-01-S06).
    private(set) var pendingAction: LosingAction? {
        didSet { if pendingAction != oldValue { updateAutosave() } }
    }
    /// Bumped when a sidebar pick is held or cancelled, so the sidebar redraws the edited file as selected (L01).
    private(set) var sidebarRevision = 0
    /// Folder rows that are open in the sidebar, by id. Kept across live updates; a new file's folder is opened
    /// (UXC-FILEOPS-01-T02).
    var expandedFolders: Set<String> = []
    /// Counts Reveal in Sidebar requests; the sidebar scrolls to the selected row when it changes (R5-09).
    var revealRequest = 0
    /// R5-11: what is typed in the sidebar filter. View state of this window only; never written anywhere.
    var sidebarFilter = ""
    /// Counts Filter Sidebar requests (Cmd+Opt+F); the sidebar moves the cursor to the field when it changes.
    var sidebarFilterFocusRequest = 0
    var isFilteringSidebar: Bool { !sidebarFilter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// R5-10: the files opened in this window, for Back and Forward. In memory only.
    var navigationHistory = NavigationHistory()
    /// The new file whose name is being edited in the sidebar (UXC-FILEOPS-01 section 4), if any.
    var naming: NewFileNaming?
    /// Text of the name field while `naming` is set.
    var nameDraft = "" {
        didSet { if nameDraft != oldValue { nameCommitError = nil } }
    }
    /// A refusal from the last commit that stays under the field (R03 clash), until the text changes.
    var nameCommitError: String?
    /// True while a create or a rename runs off the main thread; New and a second commit wait for it.
    var isChangingFiles = false
    /// Save was asked while a create or rename ran: it runs when that ends, against the file's new name
    /// (Yazhini PR 55 B1: a save in that window would put the old name back on disk).
    @ObservationIgnored private var saveWhenChangeEnds: SaveKind?
    /// The create or name step in progress; tests await it.
    @ObservationIgnored var fileTask: Task<Void, Never>?
    /// N05: the folder that New would use now can be changed. Checked off the main thread.
    private(set) var newFileTargetWritable = false
    @ObservationIgnored private var availabilityRequest = 0
    /// Checks of `newFileTargetWritable` in progress; tests await it.
    @ObservationIgnored private(set) var availabilityTask: Task<Void, Never>?
    /// Bumped when the name step ends, so the window moves keyboard focus to the document (UXC-FILEOPS-01-A01).
    private(set) var documentFocusRequest = 0
    /// Find in Workspace (P1, search document text): the search sheet is showing.
    var findInWorkspaceShown = false
    /// Check Links (FR-DOC-008): the sheet that lists links pointing nowhere is showing.
    var checkLinksShown = false
    /// Git Changes (FR-WS-008, status): the sheet that lists the files Git sees as changed is showing.
    var gitChangesShown = false
    /// Linked From (FR-DOC-008): the sheet that lists the documents linking to the open file is showing.
    var linkedFromShown = false
    /// Insert Link to File (FR-DOC-008): the file picker for a Markdown link is showing.
    var insertLinkShown = false
    /// Quick Open (P1, search filenames): the file finder sheet is showing.
    var quickOpenShown = false
    /// SHIP-12: a sheet of a file operation (extension change, name clash, links, Trash) waits for an answer.
    var fileSheet: FileSheet?
    @ObservationIgnored var fileSheetHandler: ((Int) -> Void)?
    @ObservationIgnored var fileSheetCount = 0
    /// LINKS-UI: the "Update links?" sheet, the "Checking links..." sheet and what they wait for.
    var linkUpdateSheet: LinkUpdateSheetState?
    var linkCheckShown = false
    /// L16: the "Updating links..." sheet while documents and names are written.
    var linkWriteShown = false
    @ObservationIgnored var linkCancel: LinkCancelFlag?
    @ObservationIgnored var linkUpdateContinuation: CheckedContinuation<LinkUpdateAnswer, Never>?
    @ObservationIgnored var linkSheetCount = 0
    /// Where the backup copies of a link update go. Nil means the app's own storage; tests set a folder of their own.
    @ObservationIgnored var linkBackupBase: URL?
    /// SHIP-12: the file actions that can be undone (UXC-FILEOPS-01-M06, U01). Kept for this window's session only.
    var fileHistory = FileHistory()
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
    /// Git marks for the sidebar (GITMARK-1): read only, empty outside a Git folder.
    private(set) var gitMarks = GitMarkIndex.empty
    @ObservationIgnored
    private var gitMarkTask: Task<Void, Never>?
    @ObservationIgnored
    private var gitRunGate = GitRunGate()
    @ObservationIgnored
    private var gitMarkFolder: URL?
    /// The folder to add to Open Recent once its first listing succeeds (SHIP-07 follow-up: a folder that
    /// cannot be listed is not remembered).
    @ObservationIgnored
    private var folderToRemember: URL?
    /// Bumped by every Open Recent and every folder open; a recent-folder check that finishes later is dropped.
    @ObservationIgnored
    private var recentRequest = 0

    init(recentStore: WorkspaceBookmarkStore? = nil, autosave settings: AutosaveSettings? = nil) {
        self.recentStore = recentStore
        autosaveSettings = settings
        settings?.add(self)
    }

    /// Markdown files in tree order.
    var files: [WorkspaceFile] { tree.allFiles.filter(\.isMarkdown).compactMap(\.file) }

    /// The selected file can be shown and edited as text.
    var selectionIsMarkdown: Bool {
        guard let selection else { return false }
        return WorkspaceFiles.markdownExtensions.contains(selection.url.pathExtension.lowercased())
    }

    /// True until the window text is proven to be on disk, so also while a save of it runs.
    var isEdited: Bool { selection != nil && (savingText != nil || text != savedText || keptOverDisk) }

    /// A save is running in the background (M1-22-F2).
    var isSaving: Bool { savingText != nil }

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
        commitPendingEdit?()
        if hold(.openFolder(folder)) { return }
        if isEdited { ask(.openFolder(folder)) } else { open(folder: folder) }
    }

    /// Window close (L02). Returns true when the window may close now; otherwise the sheet is (or already was) asked.
    func requestClose() -> Bool {
        commitPendingEdit?()
        if pendingAction != nil || hold(.closeWindow) { return false }
        guard isEdited else { return true }
        ask(.closeWindow)
        return false
    }

    /// Holds the action until the user answers. A second losing action while one waits is ignored (S06).
    /// UXC-AUTOSAVE-01-L01, L02: with autosave on the edits are saved first, and the user is asked only if that fails.
    private func ask(_ action: LosingAction, savingFirst: Bool = true) {
        guard pendingAction == nil, held?.answer == nil else { return }
        if autosaveOn && savingFirst {
            commitPendingEdit?()  // the user acts, so a syllable still being composed is part of the text
            if !autosaveIsBlocked {
                held = HeldAction(action: action, answer: nil)
                sidebarRevision += 1
                save(.autosave)
                if !hasSaveInProgress { settleHeldAction(saved: !isEdited, reported: false) }
                return
            }
        }
        pendingAction = action
        sidebarRevision += 1
    }

    /// Applies the user's answer to the waiting action. Returns `.closeWindow` when the window should now close;
    /// every other action is done here. Save runs in the background, so its action is done when the save has ended
    /// (a close then goes through `closeWindow`). Save that fails keeps the edits and cancels the action (S02, F02).
    @discardableResult
    func resolvePending(_ choice: UnsavedChoice) -> LosingAction? {
        guard let action = pendingAction else { return nil }
        pendingAction = nil
        switch choice {
        case .cancel:
            sidebarRevision += 1
            return nil
        case .save:
            saveThenPerform(action)
            return nil
        case .dontSave:
            if isSaving {
                // Save was chosen in the menu while the sheet was up: that save ends first, then the rest is dropped.
                held = HeldAction(action: action, answer: .dontSave)
                return nil
            }
            // Nothing is written; the file on disk is untouched (S03).
            load(savedText)
        }
        if action == .closeWindow { return .closeWindow }
        perform(action)
        return nil
    }

    /// Does a losing action. The document has no unsaved edits now.
    private func perform(_ action: LosingAction) {
        switch action {
        case .selectFile(let file): select(file)
        case .openFolder(let folder): open(folder: folder)
        case .closeWindow: closeWindow?()
        case .closeDocument: closeDocument()
        case .newMarkdownFile(let folder, let relativePath): createMarkdownFile(in: folder, relativePath: relativePath)
        }
    }

    // MARK: Losing actions and quit during a save (M1-22-F2)

    /// A losing action that waits for the running save. `answer` is the user's answer on the sheet, or nil when the
    /// sheet was not shown (then the user is asked after the save, if there are newer edits).
    private struct HeldAction {
        let action: LosingAction
        let answer: UnsavedChoice?
    }

    /// While a save runs, a losing action waits for it: the save may still fail, and the document must not be replaced
    /// under it. The newest one counts, but never over one the user has answered the sheet for (S06).
    /// Returns false when no save runs.
    private func hold(_ action: LosingAction) -> Bool {
        guard isSaving else { return false }
        if pendingAction == nil, held?.answer == nil { held = HeldAction(action: action, answer: nil) }
        sidebarRevision += 1  // the sidebar keeps the open file selected
        return true
    }

    /// The Save answer: the action is done only after the save is proven.
    private func saveThenPerform(_ action: LosingAction) {
        held = HeldAction(action: action, answer: .save)
        saveFromSheet()
        if !hasSaveInProgress { settleHeldAction(saved: !isEdited, reported: true) }  // nothing to wait for
    }

    /// Save on the unsaved-changes sheet or the quit alert.
    func saveFromSheet() { save(autosaveOn ? .sheet : .manual) }

    /// A save ended (or could not start): the waiting action goes on, or is dropped when the save failed (S02, F02).
    /// `reported` is false when no alert told the user about the failure, as for an autosave: then the sheet asks.
    private func settleHeldAction(saved: Bool, reported: Bool) {
        guard !isSaving, let next = held else { return }
        held = nil
        switch next.answer {
        case .dontSave:
            load(savedText)
            perform(next.action)
        case .save, .cancel, nil:
            if !saved {
                sidebarRevision += 1
                if next.answer == nil, isEdited, !reported { ask(next.action, savingFirst: false) }
            } else if !isEdited {
                perform(next.action)
            } else if next.answer == .save {
                saveThenPerform(next.action)  // typed after the answer: that text is saved too, never dropped
            } else {
                ask(next.action)
            }
        }
    }

    /// Quit (L04): there are edits the user was not asked about and that no running save covers.
    var needsQuitQuestion: Bool {
        guard isSaving else { return isEdited }
        return text != savingText && saveAgain == nil && held?.answer == nil
    }

    /// A save runs, or waits for a create or rename to end.
    var hasSaveInProgress: Bool { isSaving || saveWhenChangeEnds != nil }

    /// Ends when no save runs or waits any more. Quit awaits it.
    func waitForSaves() async {
        if saveWhenChangeEnds != nil { await fileTask?.value }
        await waitForRunningSave()
    }

    /// Ends when no save runs. A create or a rename awaits it first, so a save never writes to a name that is changing.
    func waitForRunningSave() async {
        while isSaving, let task = saveTask { await task.value }
    }

    func open(folder: URL) {
        if hold(.openFolder(folder)) { return }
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
        loadPins()
        missingFolder = nil
        folderToRemember = folder
        selection = nil
        sidebarSelection = nil
        expandedFolders = []
        navigationHistory = NavigationHistory()  // R5-10: a new folder starts a new list
        naming = nil
        load("")
        // Watch first, then list: a change made while the first listing runs is not missed.
        watcher = WorkspaceWatcher(root: folder) { [weak self] in
            Task { @MainActor in self?.folderChangedOnDisk(folder) }
        }
        reload()
        Task { [weak self] in await self?.recoverEarlierLinkUpdates(root: folder) }  // L18c
    }

    /// The watcher saw a change below `folder` (SHIP-08). Ignored if another folder was opened since.
    private func folderChangedOnDisk(_ folder: URL) {
        guard folder == root else { return }
        refresh()
        checkOpenDocument()  // SHIP-10: the open file may be the one that changed.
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

    /// R5-12 follow-up: the sidebar was switched to Date Modified. While it was sorted another way, a changed date was not a redraw, so the
    /// dates held by the tree may be old; list again and take the new dates.
    func sidebarSortChanged(to key: SidebarSortKey) {
        // A later listing (for example one the file watcher starts) replaces an earlier one, so the wish for dates
        // is kept here and every listing honours it, not only the one started by this call.
        datesWanted = key == .dateModified
        guard key == .dateModified else { return }
        list(clearing: false, includeDates: true)
    }

    /// True after the sidebar sort was switched to Date Modified in this window (see `sidebarSortChanged`).
    private var datesWanted = false

    /// R5-11 follow-up: a row that is about to be named (new file, new folder) must be seen, so a filter that would hide it is cleared.
    func showAllRowsForNaming() {
        if !sidebarFilter.isEmpty { sidebarFilter = "" }
    }

    private func list(clearing: Bool, includeDates: Bool = false) {
        guard let folder = root else { return }
        loadGeneration += 1
        let generation = loadGeneration
        if clearing {
            isLoading = true
            tree = WorkspaceTree(nodes: [], rootUnreadable: false)
            gitMarks = .empty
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
            // R5-12: dates matter only while the sidebar is sorted by date; otherwise a save of the open file is no redraw.
            let byDate = includeDates || self.datesWanted || SidebarSortKey(stored: UserDefaults.standard.string(forKey: SidebarSortKey.storageKey)) == .dateModified
            if listed != self.tree || (byDate && listed.datesDiffer(from: self.tree)) { self.tree = listed }
            if !clearing { self.liveRefreshCount += 1 }
            self.isLoading = false
            self.updateNewFileAvailability()
            self.rememberAfterListing(folder, listed)
            self.refreshGitMarks(folder, generation: generation)
        }
    }

    /// One queue of its own for the Git marks. `GitStatus.status` blocks while its git programs run (up to three per call),
    /// and a blocked thread of the shared task pool can starve other work (the watcher, saves, tests) on a busy computer.
    private static let gitMarkQueue = DispatchQueue(label: "iyal.gitmarks", qos: .utility)

    /// Reads the Git status and whether the volume is case sensitive, on the Git marks queue.
    private static func gitStatus(of folder: URL) async -> (GitStatusOutcome, Bool) {
        await withCheckedContinuation { continuation in
            gitMarkQueue.async {
                let caseSensitive = (try? folder.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]))?.volumeSupportsCaseSensitiveNames ?? false
                continuation.resume(returning: (GitStatus.status(of: folder), caseSensitive))
            }
        }
    }

    /// GITMARK-1: reads `git status` off the main actor after a listing. Only one read runs at a time (a read that
    /// has started cannot be stopped); a request that comes meanwhile runs once when it ends. An answer for an older
    /// listing or another folder is dropped. A folder that is not a repository, or no git program, means no marks.
    private func refreshGitMarks(_ folder: URL, generation: Int) {
        gitMarkFolder = folder
        guard gitRunGate.request() else { return }
        runGitMarks()
    }

    private func runGitMarks() {
        guard let folder = gitMarkFolder else { _ = gitRunGate.finished(); return }
        let generation = loadGeneration
        gitMarkTask = Task { [weak self] in
            let read = await Self.gitStatus(of: folder)
            guard let self else { return }
            if generation == self.loadGeneration, folder == self.root {
                var index = GitMarkIndex.empty
                if case .ok(_, let changes, _) = read.0 { index = GitMarkIndex(changes: changes, caseSensitive: read.1) }
                if index != self.gitMarks { self.gitMarks = index }
            }
            if self.gitRunGate.finished() { self.runGitMarks() }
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
        commitPendingEdit?()
        guard file != selection else { return }
        rememberViewPlace()
        if let file, WindowTabs.focusOtherTab(showing: file, from: self) { return }  // TABS-1 T02: one tab per file
        if isSaving {
            if let file { _ = hold(.selectFile(file)) }
            return
        }
        if isEdited {
            // L01: ask; the sidebar keeps the edited file selected until the user answers.
            if let file { ask(.selectFile(file)) }
            return
        }
        openProblem = nil
        guard let file else { selection = nil; load(""); return }
        guard WorkspaceFiles.markdownExtensions.contains(file.url.pathExtension.lowercased()) else {
            // Shown normally, opens to a placeholder (UXC-SHELL-01-S06); never read or written.
            selection = file
            sidebarSelection = file.relativePath
            navigationHistory.record(file.relativePath)
            load("")
            return
        }
        do {
            let opened = try WorkspaceFiles.open(file)
            selection = file
            sidebarSelection = file.relativePath
            navigationHistory.record(file.relativePath)  // R5-10
            prepareViewPlace(for: file)
            load(opened.text, model: opened.model)
            warnIfHardLinked(file)
        } catch {
            // M1-12f: no modal alert. The content area says why, with the buttons that fit. Nothing is selected, so nothing can be
            // edited or saved; the row stays marked in the sidebar.
            selection = nil
            sidebarSelection = file.relativePath
            load("")
            openProblem = OpenProblem(path: file.relativePath, kind: OpenProblem.kind(for: error))
            announcement = Announcement(id: (announcement?.id ?? 0) + 1,
                                        text: "Could not open \(file.url.lastPathComponent). \(openProblem?.message ?? "")")
            lastOpenFailure = file
        }
    }

    /// The file of the last failed open, for Try Again.
    @ObservationIgnored private var lastOpenFailure: WorkspaceFile?

    /// Try Again (D08): reads the file once more. A file that is still unreadable shows the explanation again.
    func retryOpen() {
        guard let file = lastOpenFailure else { return }
        openProblem = nil
        select(file)
    }

    /// Set by the editor: commits an input method's marked text into `text` (Tamil syllable still being composed).
    /// Save, close and quit call it first, so no typed character is left out of the file.
    @ObservationIgnored var commitPendingEdit: (@MainActor () -> Void)?

    /// DOC-STATE-1: set by the editor, it reads the caret and scroll place now. Nil when no editor is up.
    @ObservationIgnored var readViewPlace: (@MainActor () -> DocumentViewState?)?
    /// DOC-STATE-1: the place to show next, once the editor has the text of the file just opened (taken once).
    @ObservationIgnored var pendingViewPlace: DocumentViewState?
    /// DOC-STATE-1: where places are kept (the app's own storage). Tests give their own.
    @ObservationIgnored var viewStateStore: DocumentViewStateStore? = WorkspaceModel.sharedViewStateStore

    /// M1-22: every change of the window text is one typed edit in the engine, made when the change happens (one per
    /// key; `adopt` finds the smallest range that differs, on character boundaries). The engine, not the text box,
    /// holds the bytes that Save writes. A refused edit leaves the engine as it was and keeps the text in the window.
    private func typeIntoEngine() {
        var doc = document ?? DocumentEditor(bytes: Array(savedText.utf8))
        do {
            try doc.adopt(Array(text.utf8), expectedVersion: doc.version)
            engineRefusal = nil
        } catch {
            engineRefusal = error
        }
        document = doc
    }

    /// Set by the editor: an input method holds marked text now. Autosave waits for it and never ends it (T03).
    @ObservationIgnored var isComposing: (@MainActor () -> Bool)?

    // MARK: Save (M1-22, M1-22-F2)

    /// File > Save (Cmd+S).
    func save() { save(.manual) }

    /// Starts a save and returns at once. `finishSave` records the result; until then the document stays Edited.
    func save(_ kind: SaveKind) {
        if kind != .autosave { commitPendingEdit?() }  // M1-31 G1: only a save the user asked for ends a composition
        guard let file = selection, selectionIsMarkdown, isEdited else { return }
        guard !isChangingFiles else {
            // Runs when the create or rename ends; quit waits for both.
            saveWhenChangeEnds = max(kind, saveWhenChangeEnds ?? kind)
            return
        }
        if let savingText {
            // REL-1226-F4b: the write that runs keeps its own rules (an autosave never puts a deleted file back). Cmd+S
            // that joins it only changes how the result is shown, so `onlyIfExists` must not be set from `savingKind`.
            savingKind = max(savingKind, kind)
            if text != savingText { saveAgain = max(kind, saveAgain ?? kind) }
            return
        }
        // AC-WORK-006: never save over a version another app wrote that the user has not seen. SafeSave compares
        // the disk with the baseline right before its swap (SHIP-10-F4), so a change the watcher has not reported
        // yet is still caught, and a file it cannot read is not saved over (SHIP-10-F3).
        // M1-22: the text went into the engine as typed edits while the user typed (`typeIntoEngine`); adopting again
        // here is a safety net that finds nothing to do (and shows a refusal in words). The engine gives the bytes
        // to write and counts them as saved only after the file is read back. A refused edit keeps the text and the
        // Edited mark.
        let expected = diskBaseline ?? Data(savedText.utf8)
        var doc = document ?? DocumentEditor(bytes: Array(savedText.utf8))
        let ticket: SaveTicket
        do {
            // After a failed save `document` holds the adopted bytes that are not on disk (Vignesh PR 112 N3). That is
            // safe: `adopt` always starts from the engine's bytes.
            defer { document = doc }
            try doc.adopt(Array(text.utf8), expectedVersion: doc.version)
            ticket = try WorkspaceFiles.ticket(for: doc)
        } catch {
            let reason = (error as? WorkspaceFileError)?.localizedDescription
                ?? "\(Self.saveRefusal(error)) The file on disk was not changed."
            if kind == .manual {
                errorTitle = "The document \u{201C}\(documentName)\u{201D} could not be saved."
                errorMessage = "\(reason) Your changes are still in the window."
            }
            noteAutosaveProblem(.unsaveableText(reason: reason), file: file)
            updateAutosave()
            return
        }
        let snapshot = text
        let makeSafeSave = makeSafeSave
        savingText = snapshot
        savingKind = kind
        autosave.schedule.saveStarted()
        updateAutosave()  // no timer while a save runs
        // The task keeps the model until the save has ended, so its result is never lost.
        saveTask = Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                var safeSave = makeSafeSave()
                safeSave.onlyIfExists = kind == .autosave  // M1-31 G2
                return WorkspaceModel.runSave(ticket, to: file, expecting: expected, using: safeSave)
            }.value
            finishSave(outcome, ticket: ticket, text: snapshot, file: file)
        }
    }

    /// What the background part of a save came to.
    private enum SaveOutcome: Sendable {
        case saved(VerifiedSave)
        case notVerified(written: Data, disk: Data?)
        case changedOnDisk(Data)
        /// Nothing was written. `disk` is what the disk held right after, so the right banner shows at once.
        /// `obstacle` is set when trying again cannot help (read-only, a link that leads outside).
        case failed(reason: String, disk: DiskState, obstacle: AutosaveProblem?)
    }

    /// The slow part of a save, on a background thread: write, read back, check.
    nonisolated private static func runSave(_ ticket: SaveTicket, to file: WorkspaceFile, expecting expected: Data,
                                            using safeSave: SafeSave) -> SaveOutcome {
        do {
            return .saved(try WorkspaceFiles.write(ticket, to: file, expecting: expected, using: safeSave))
        } catch WorkspaceFileError.notVerified(let written, let disk) {
            return .notVerified(written: written, disk: disk)
        } catch WorkspaceFileError.changedOnDisk(let data) {
            return .changedOnDisk(data)
        } catch {
            return .failed(reason: error.localizedDescription, disk: diskState(of: file, baseline: expected),
                           obstacle: AutosaveProblem.obstacle(for: file))
        }
    }

    /// Back on the main actor: records the result, then starts what waited for the save.
    private func finishSave(_ outcome: SaveOutcome, ticket: SaveTicket, text snapshot: String, file: WorkspaceFile) {
        savingText = nil
        var saved = false
        let kind = savingKind
        let current = document?.accepts(ticket) == true
        if current {
            saved = record(outcome, text: snapshot, file: file, kind: kind)
        } else {
            // Reload on the banner replaced the document while the save ran. The result belongs to the old text; the
            // disk is read again, so a difference shows. An action that waited for the save is dropped on purpose: the
            // user chose to look at the new text instead.
            checkDiskAfterSave = true
        }
        let again = saveAgain
        saveAgain = nil
        if let again, saved || !current { save(again) }  // the newer text the user asked to save
        if checkDiskAfterSave {
            checkDiskAfterSave = false
            checkOpenDocument()  // waits again if a save runs
        }
        settleHeldAction(saved: saved, reported: kind == .manual || !current)
        updateAutosave()  // typed or undone during the save, or a failed save to try again
    }

    /// Returns true when the save is proven. The window text may be newer than `snapshot`; it is never touched here.
    /// An alert answers Cmd+S; any other save answers with a banner (UXC-AUTOSAVE-01 section 8, F01).
    private func record(_ outcome: SaveOutcome, text snapshot: String, file: WorkspaceFile, kind: SaveKind) -> Bool {
        func alert(_ title: String, _ message: String) {
            guard kind == .manual else { return }
            errorTitle = title
            errorMessage = message
        }
        switch outcome {
        case .saved(let proof):
            diskBaseline = Data(proof.ticket.bytes)  // first: these bytes are on disk, whatever the engine answers
            do { try document?.recordSaved(proof) } catch { return false }  // stale only: checked by the caller
            savedText = snapshot
            keptOverDisk = false
            autosaveProblem = nil
            autosave.schedule.saveSucceeded()
            externalChange = nil  // a moved or deleted file is now back where it was
            documentGeneration += 1
            return true
        case .notVerified(let written, let disk):
            // The new bytes went out, so the old baseline is gone. The document stays Edited, whatever the user types
            // or undoes, so Save can run again.
            diskBaseline = written
            keptOverDisk = true
            documentGeneration += 1
            if let disk, disk != written {
                // Another app wrote right after the swap: the banner shows it. The window is still Edited here, so this
                // never reloads by itself (Vignesh PR 112 N2: a silent reload needs no edits and no undo history).
                noteChanged(file, disk)
            } else if disk != nil {
                // Yazhini PR 112 finding 3: the disk holds exactly the written bytes, but the engine could not confirm
                // that they reopen the same way.
                let reason = "IYAL saved the file, but could not confirm that it opens again exactly as saved."
                alert("The document \u{201C}\(displayName(file))\u{201D} may not be saved correctly.",
                      "\(reason) Your changes are still in the window. Save again to make sure.")
                noteAutosaveProblem(.failed(reason: reason), file: file)
            } else {
                let reason = WorkspaceFileError.notVerified(written: written, diskData: disk).localizedDescription
                alert("The document \u{201C}\(displayName(file))\u{201D} may not be saved.",
                      "\(reason) Your changes are still in the window. Save again to make sure.")
                noteAutosaveProblem(.failed(reason: reason), file: file)
                checkOpenDocument()
            }
        case .changedOnDisk(let data):
            noteChanged(file, data)
            alert("The document \u{201C}\(displayName(file))\u{201D} was not saved.",
                  "It changed on disk. Choose Keep My Version to save over it, or Reload to see the new "
                    + "version. Your changes are still in the window.")
        case .failed(let reason, let disk, let obstacle):
            // UXC-EDIT-01-F01: the edits and the Edited mark stay.
            alert("The document \u{201C}\(documentName)\u{201D} could not be saved.",
                  "\(reason) Your changes are still in the window.")
            if disk != .missing { noteAutosaveProblem(obstacle ?? .failed(reason: reason), file: file) }
            // M1-06: when the reason is that the file cannot be read, the banner shows how to fix it.
            // M1-07 (SHIP-10-F10): when the file (or its folder) is gone, the "moved or deleted" banner shows now,
            // not only when the watcher reports it. A check that started before this save is older, so it is dropped.
            switch disk {
            case .unreadable(let noPermission):
                unreadableDismissed = false
                showUnreadable(file, noPermission: noPermission)
            case .missing:
                unreadableDismissed = false
                diskCheckRequest += 1
                showDeleted(file)
            case .same, .changed:
                break
            }
        }
        return false
    }
}

/// The open file and the disk disagree in a way the user must see (SHIP-10, AC-WORK-006).
enum ExternalChange: Equatable, Sendable {
    /// Another app changed the file and the window was not reloaded: the window has unsaved edits or undo
    /// history (P-1). `diskText` is nil when the new content is not UTF-8 text, so it cannot be shown.
    case changed(diskText: String?, diskData: Data)
    /// The file was moved, deleted or replaced by a folder (UXC-SHELL-01-X05, X13, X15).
    case deleted
    /// The file is there but cannot be read now (M1-06; X16, X17). `noPermission` is true when the file's
    /// permissions do not let this user read it; otherwise the reason is unknown (I/O error, a link that leads
    /// outside the folder). The window text is kept; IYAL cannot save until it can read the file (SHIP-10-F3).
    case unreadable(noPermission: Bool)
}

/// One polite VoiceOver announcement. `id` makes two equal texts two announcements.
struct Announcement: Equatable, Sendable {
    let id: Int
    let text: String
}

/// What the disk holds for the open file, compared with the bytes the app last read or wrote.
enum DiskState: Equatable, Sendable {
    case same
    case changed(Data)
    case missing
    /// Could not be read now (permission, I/O, a link that leads outside); the display is kept.
    case unreadable(noPermission: Bool)

    /// UXC-SHELL-01-X02: an empty or unreadable file may be in the middle of a write by another app. A missing file
    /// may be too: some apps and tools remove the file and then write the new one (SHIP-10-F2), so a background
    /// check reads it once more before it shows the "moved or deleted" banner.
    var mayBeMidWrite: Bool { isUnreadable || self == .missing || self == .changed(Data()) }

    var isUnreadable: Bool {
        if case .unreadable = self { return true }
        return false
    }
}

// MARK: Changes on disk (SHIP-10)

extension WorkspaceModel {
    /// UXC-SHELL-01-X01: the subtitle shows the notice for 5 s.
    static let noticeSeconds: Duration = .seconds(5)
    /// UXC-SHELL-01-X04: at most one announcement per 3 s per document.
    static let announcementGap: TimeInterval = 3
    /// UXC-SHELL-01-X02, SHIP-10-F2: an empty, unreadable or missing file may be in the middle of a write; read once
    /// more after this.
    static let retryDelay: Duration = .milliseconds(500)

    /// Puts a freshly read (or emptied) document in the window: no edits, no undo history, nothing pending.
    /// M1-22: the engine takes the same bytes; `model` is the one the read already made (saves a second scan).
    /// A reload is a barrier in the engine (`reset`), and its version keeps growing for the editor (M1-21).
    func load(_ s: String, model: SourceModel? = nil) {
        let source = model ?? SourceModel(bytes: Array(s.utf8))
        fileFormat = source.formatLabel
        if document == nil { document = DocumentEditor(model: source) } else { document?.reset(model: source) }
        loadingText = true
        text = s
        loadingText = false
        savedText = s
        diskBaseline = Data(s.utf8)
        hasUndoHistory = false
        keptOverDisk = false
        unreadableDismissed = false
        externalChange = nil
        textBeforeReload = nil
        documentGeneration += 1
        updateAutosave()
    }

    func displayName(_ file: WorkspaceFile) -> String { file.url.lastPathComponent }

    /// M1-22: why the engine refused to take the window text, in plain words.
    static func saveRefusal(_ error: Error) -> String {
        switch error as? EditError {
        case .readOnly(.notUTF8)?: return "The file is not UTF-8 text, so IYAL opens it read only."
        case .readOnly(.tilingIncomplete)?:
            return "IYAL could not prove that it can save this file without changing other parts of it."
        case .touchesByteOrderMark?:   // not reached through `adopt`, which keeps the mark; kept for M1-21 edits
            return "The invisible byte order mark at the start of the file can\u{2019}t be changed or removed."
        case .replacementContainsNul?: return "The text contains a NUL character, which IYAL does not save."
        default: return "IYAL could not turn the changes into a safe edit."
        }
    }

    /// Reads the open file in the background and acts on what changed (called after every folder event).
    /// The newest check wins, and a check is dropped if the document was loaded or saved while it ran. While a save
    /// runs, the check waits for its end, so the app's own save never shows as a change from outside.
    func checkOpenDocument() {
        guard let file = selection, selectionIsMarkdown else { return }
        guard !isSaving else {
            checkDiskAfterSave = true  // the disk may hold the new bytes before the baseline does
            return
        }
        let baseline = diskBaseline
        let generation = documentGeneration
        diskCheckRequest += 1
        let request = diskCheckRequest
        diskCheckTask = Task { [weak self] in
            var state = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.diskState(of: file, baseline: baseline)
            }.value
            if state.mayBeMidWrite {
                try? await Task.sleep(for: WorkspaceModel.retryDelay)
                state = await Task.detached(priority: .userInitiated) {
                    WorkspaceModel.diskState(of: file, baseline: baseline)
                }.value
            }
            guard let self, request == self.diskCheckRequest, generation == self.documentGeneration,
                  self.selection == file else { return }
            guard !self.isSaving else {
                self.checkDiskAfterSave = true  // a save started meanwhile: this answer may show its new bytes
                return
            }
            self.apply(state, to: file)
        }
    }

    /// Reads the file's bytes inside the workspace. Never writes.
    nonisolated static func diskState(of file: WorkspaceFile, baseline: Data?) -> DiskState {
        let fm = FileManager.default
        guard let target = try? WorkspacePath.resolve(file.url, inside: file.root) else {
            return fm.fileExists(atPath: file.url.path) ? .unreadable(noPermission: false) : .missing
        }
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: target.path, isDirectory: &isFolder) else { return .missing }
        if isFolder.boolValue { return .missing }  // replaced by a folder: the "deleted" banner family (X15)
        guard let data = try? Data(contentsOf: target) else {
            return .unreadable(noPermission: !fm.isReadableFile(atPath: target.path))
        }
        return data == baseline ? .same : .changed(data)
    }

    private func apply(_ state: DiskState, to file: WorkspaceFile) {
        if !state.isUnreadable { unreadableDismissed = false }  // readable again: a new failure shows the banner
        switch state {
        case .unreadable(let noPermission):
            showUnreadable(file, noPermission: noPermission)
        case .same:
            // The file came back as it was, or the other app undid its change: nothing to choose any more.
            if externalChange != nil { externalChange = nil }
        case .missing:
            showDeleted(file)
        case .changed(let data):
            noteChanged(file, data)
        }
        recheckAutosaveProblem()
    }

    /// X05: the "moved or deleted" banner, announced politely once. The window text is kept.
    private func showDeleted(_ file: WorkspaceFile) {
        guard externalChange != .deleted else { return }
        externalChange = .deleted
        announce("\(displayName(file)) was moved or deleted", for: file)
    }

    /// M1-06: the "can't be read" banner, unless the user chose Keep My Text. It replaces any other banner,
    /// because while the file cannot be read, neither Reload nor Save can work.
    func showUnreadable(_ file: WorkspaceFile, noPermission: Bool) {
        let change = ExternalChange.unreadable(noPermission: noPermission)
        guard !unreadableDismissed, externalChange != change else { return }
        externalChange = change
        announce("\(displayName(file)) can\u{2019}t be read", for: file)
    }

    /// P-1 / D9(b): a document with no edits and no undo history reloads by itself with a notice; any other
    /// document keeps the window text and shows the banner. Nothing is ever written here.
    func noteChanged(_ file: WorkspaceFile, _ data: Data) {
        let diskText = String(validating: data, as: UTF8.self)
        if let diskText, !isEdited, !hasUndoHistory, pendingAction == nil {
            reload(with: diskText, file: file)
            return
        }
        let change = ExternalChange.changed(diskText: diskText, diskData: data)
        guard externalChange != change else { return }
        externalChange = change
        announce("\(displayName(file)) changed on disk", for: file)
    }

    private func reload(with diskText: String, file: WorkspaceFile) {
        let before = text
        load(diskText)
        if before != diskText { textBeforeReload = before }
        showNotice("Updated from disk")
        announce("\(displayName(file)) updated from disk", for: file)
    }

    // MARK: Banner and menu actions

    /// Reload on the banner. The view asks first when the window has unsaved edits. The window text before the
    /// reload stays reachable with Edit > Undo Reload from Disk.
    func reloadFromDisk() {
        guard let file = selection, case .changed(let diskText?, _) = externalChange else { return }
        reload(with: diskText, file: file)
    }

    /// Keep My Version on the banner: the window text stays and is marked Edited, so Save writes it over the
    /// version on disk only when the user saves.
    func keepMyVersion() {
        guard case .changed(_, let data) = externalChange else { return }
        diskBaseline = data
        keptOverDisk = true
        externalChange = nil
        documentGeneration += 1
    }

    /// Try Again on the "can't be read" banner (M1-06, X17): reads the file again. The banner goes away when the
    /// file can be read; a change made meanwhile shows as usual.
    func tryReadAgain() {
        guard case .unreadable = externalChange else { return }
        checkOpenDocument()
    }

    /// Keep My Text on the "can't be read" banner (M1-06): hides the banner and keeps the window text as it is.
    /// Nothing is read or written. Save still checks the disk first, so it cannot save over a file IYAL cannot read.
    func keepMyText() {
        guard case .unreadable = externalChange else { return }
        unreadableDismissed = true  // first: autosave stays off until the file can be read again
        externalChange = nil
    }

    /// Close on the "moved or deleted" or "can't be read" banner (X05, M1-06). With unsaved edits the Save / Don't Save / Cancel sheet
    /// comes first; Save writes the file back where it was.
    func requestCloseDocument() {
        if hold(.closeDocument) { return }
        if isEdited { ask(.closeDocument) } else { closeDocument() }
    }

    func closeDocument() {
        rememberViewPlace()
        selection = nil
        sidebarSelection = nil
        load("")
    }

    /// Edit > Undo Reload from Disk: the text from before the last reload comes back as an unsaved edit.
    func undoReloadFromDisk() {
        guard let before = textBeforeReload else { return }
        text = before
        textBeforeReload = nil
    }

    // MARK: Notice and announcement

    func showNotice(_ notice: String) {  // PREVIEW-5-F1: the preview uses it for links it cannot open
        statusNotice = notice
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: WorkspaceModel.noticeSeconds)
            guard !Task.isCancelled, let self, self.statusNotice == notice else { return }
            self.statusNotice = nil
        }
    }

    private func announce(_ text: String, for file: WorkspaceFile) {
        let now = Date()
        if let last = lastAnnouncement, last.path == file.relativePath,
           now.timeIntervalSince(last.at) < Self.announcementGap { return }
        lastAnnouncement = (file.relativePath, now)
        announcement = Announcement(id: (announcement?.id ?? 0) + 1, text: text)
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
        let forgotten = recentFolders.map(\.path)
        Task.detached(priority: .utility) { WorkspaceLinkCheck.forget(paths: forgotten) }   // WSINDEX-F1
        do {
            try recentStore?.clear()
        } catch {
            recentsLog.error("could not clear recent folders: \(error.localizedDescription, privacy: .public)")
        }
    }
}

// MARK: New Markdown file (SHIP-11 part b)

/// The name step of a new file (UXC-FILEOPS-01 section 4, steps 3 to 6).
struct NewFileNaming: Equatable, Sendable {
    /// What the name field is for. A new item is named after it was made (section 4); Rename names an existing one
    /// (section 5.1).
    enum Kind: Equatable, Sendable { case newFile, newFolder, renameFile, renameFolder }

    /// The sidebar row id: the path relative to the workspace root.
    let id: String
    let url: URL
    var kind: Kind = .newFile
    /// The name the file has on disk now. An empty name, Esc or a bad name on a click elsewhere keeps it (NR01).
    var name: String { url.lastPathComponent }
}

extension WorkspaceModel {
    /// N03: shown under the field while the typed name has another extension.
    static let markdownExtensionNote = "Markdown files end in .md."
    /// N05: tooltip of the disabled New items.
    static let folderCannotChangeHelp = "This folder can\u{2019}t be changed."

    /// T01: the folder New uses for the sidebar row `id`. A folder row is the folder itself, a file row its parent,
    /// and no row (nil, or a row no longer listed) the workspace root. `relativePath` is "" for the root.
    func newFileTarget(forRow id: String?) -> (url: URL, relativePath: String)? {
        guard let root else { return nil }
        guard let id, let node = SidebarMenuItem.node(withID: id, in: tree.nodes) else { return (root, "") }
        switch node.kind {
        case .folder: return (node.url, node.relativePath)
        case .file: return (node.url.deletingLastPathComponent(), (node.relativePath as NSString).deletingLastPathComponent)
        case .accessNeeded: return nil
        }
    }

    /// The parts of "New may be used now" that need no disk check: a listed workspace, and no name step, create
    /// or unsaved-changes sheet in progress.
    var newFileStateAllows: Bool {
        root != nil && !isLoading && !tree.rootUnreadable && naming == nil && !isChangingFiles && pendingAction == nil
            && fileSheet == nil && linkUpdateSheet == nil
    }

    /// File > New Markdown File is enabled (M01, N05): the state allows it and the selected row's folder can be changed.
    var canCreateNewFile: Bool { newFileStateAllows && newFileTargetWritable }

    /// N05: checks off the main thread whether the folder New would use now can be changed. The newest check wins.
    func updateNewFileAvailability() {
        availabilityRequest += 1
        let request = availabilityRequest
        guard let root, let folder = newFileTarget(forRow: sidebarSelection)?.url else {
            availabilityTask = nil
            newFileTargetWritable = false
            return
        }
        availabilityTask = Task { [weak self] in
            let writable = await Task.detached(priority: .userInitiated) {
                WorkspaceFileOperations.canCreateItems(in: folder, inside: root)
            }.value
            guard let self else { return }
            guard request == self.availabilityRequest else {
                // A newer check replaced this one (for example the watcher listed the folder again while this one
                // ran). Its result is dropped, but, as for listings (SHIP-07-F), this task ends only when the
                // newest check has ended, so whoever awaits any check sees the newest answer. A newer request
                // always sets a newer task or nil, never this one, so the chain ends.
                await self.availabilityTask?.value
                return
            }
            self.newFileTargetWritable = writable
        }
    }

    /// File > New Markdown File (M01): in the folder of the selected row (T01).
    func newMarkdownFile() { newMarkdownFile(forRow: sidebarSelection) }

    /// New Markdown File for the sidebar row `id`, or for the workspace root when `id` is nil (T01, context menus).
    /// The new file opens in the window, so with unsaved edits the Save / Don't Save / Cancel sheet comes first;
    /// Cancel creates nothing.
    func newMarkdownFile(forRow id: String?) {
        guard newFileStateAllows, let target = newFileTarget(forRow: id) else { return }
        if hold(.newMarkdownFile(folder: target.url, relativePath: target.relativePath)) { return }
        if isEdited {
            ask(.newMarkdownFile(folder: target.url, relativePath: target.relativePath))
            return
        }
        createMarkdownFile(in: target.url, relativePath: target.relativePath)
    }

    /// N01, N02: the core makes one empty "Untitled.md" (or the next free number) off the main thread. Then the
    /// sidebar is listed again, the new row is shown, selected and opened, and its name step starts (steps 2 to 4).
    func createMarkdownFile(in folder: URL, relativePath: String) {
        guard let root, !isChangingFiles else { return }
        isChangingFiles = true
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()  // M1-22-F2: a new save waits for this change (`isChangingFiles`)
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.run(item: folder.lastPathComponent) {
                    try WorkspaceFileOperations().newMarkdownFile(in: folder, inside: root)
                }
            }.value
            await self?.finishCreate(result, folder: folder, folderPath: relativePath, root: root)
        }
    }

    private func finishCreate(_ result: Result<URL, FileOperationError>, folder: URL, folderPath: String,
                              root: URL) async {
        defer { changeEnded() }
        guard root == self.root else { return }  // another folder was opened meanwhile
        refresh()  // on failure too: the sidebar matches the disk (N07)
        let url: URL
        switch result {
        case .failure(let error):
            showFileError(error)
            return
        case .success(let created):
            url = created
        }
        await loadTask?.value
        guard root == self.root else { return }
        let id = folderPath.isEmpty ? url.lastPathComponent : folderPath + "/" + url.lastPathComponent
        // T02: open the target folder and the folders above it, so the new row shows.
        var path = folderPath
        while !path.isEmpty {
            expandedFolders.insert(path)
            path = (path as NSString).deletingLastPathComponent
        }
        showAllRowsForNaming()  // a filter must not hide the row that is being named
        select(WorkspaceFile(relativePath: id, url: url))  // S20: the empty document opens (step 4)
        guard selection?.url == url else { return }  // could not open it; the error says why
        fileHistory.record(FileEntry(kind: .created, before: url, after: url, isFolder: false, identity: ItemIdentity.of(url)))  // N06
        naming = NewFileNaming(id: id, url: url)
        nameDraft = url.lastPathComponent
        nameCommitError = nil
        let place = folderPath.isEmpty ? root.lastPathComponent : folder.lastPathComponent
        announceNow("New file \(url.lastPathComponent) created in \(place). Editing name.")  // N08
    }

    /// N03: the name a commit writes now, or nil when the field is empty (NR01: keep the name).
    var proposedName: String? {
        // N03 adds ".md" to a new file's name only; a folder and an existing item keep the name as typed (R08: trimmed).
        let kind = naming?.kind ?? .newFile
        let name = kind == .newFile ? FileNames.markdownName(fromTyped: nameDraft) : FileNames.trimmed(nameDraft)
        return name.isEmpty ? nil : name
    }

    /// N04, NR02..NR04, NR06, R03: the red message under the field. Return does nothing while it shows.
    var nameError: String? {
        guard naming != nil, let name = proposedName else { return nil }
        return FileNames.problem(in: name)?.message ?? nameCommitError
    }

    /// NR05: the yellow warning under the field; Return still commits.
    var nameWarning: String? {
        guard naming != nil, let name = proposedName else { return nil }
        return FileNames.warning(for: name)
    }

    /// N03: shown while the field has focus and the typed name ends in another extension ("notes.txt").
    var extensionNote: String? {
        guard naming?.kind == .newFile else { return nil }
        let ext = (FileNames.trimmed(nameDraft) as NSString).pathExtension
        return ext.isEmpty || ext.lowercased() == "md" ? nil : Self.markdownExtensionNote
    }

    /// Return (`fieldHasFocus` true) or a click elsewhere (false) commits the name (step 5). An empty name or the
    /// same name keeps the file as it is (NR01). With a bad name, Return does nothing (N04) and a click elsewhere
    /// keeps the old name. The rename runs off the main thread; a clash found then stays under the field (R03),
    /// or shows as a sheet when the field no longer has focus. Returns false when the field stays open.
    @discardableResult
    func commitName(fieldHasFocus: Bool) -> Bool {
        guard let naming else { return true }
        guard !isChangingFiles, fileSheet == nil else { return false }
        guard let name = proposedName, name != naming.name else {
            endNaming()
            return true
        }
        if nameError != nil {
            guard !fieldHasFocus else { return false }
            endNaming()
            return true
        }
        if askAboutExtensionChange(naming, typed: name, fieldHasFocus: fieldHasFocus) { return false }  // R04
        startRename(naming, to: name, fieldHasFocus: fieldHasFocus)
        return false
    }

    /// The rename runs off the main thread (R01, R02, R03).
    func startRename(_ naming: NewFileNaming, to name: String, fieldHasFocus: Bool) {
        guard let root else { return }
        isChangingFiles = true
        let url = naming.url
        let wantsLinks = naming.kind == .renameFile || naming.kind == .renameFolder
        fileTask = Task { [weak self] in
            await self?.waitForRunningSave()  // M1-22-F2: a new save waits for this change (`isChangingFiles`)
            if wantsLinks, let self {
                // LINKS-UI: links to the item may be updated in the same step (UXC-FILEOPS-01 section 8).
                let target = url.deletingLastPathComponent().appendingPathComponent(name)
                let moves = [LinkMove(from: self.relativePath(of: url), to: self.relativePath(of: target))]
                switch await self.linkUpdateStep(moves: moves, itemName: url.lastPathComponent, itemCount: 1, root: root) {
                case .cancel:
                    if fieldHasFocus { self.changeEnded() } else { self.endNaming(); self.changeEnded() }
                    return
                case .failed(let error):
                    self.finishRename(naming, .failure(error), fieldHasFocus: fieldHasFocus)
                    return
                case .committed(let receipt):
                    self.finishRename(naming, .success(target), fieldHasFocus: fieldHasFocus, receipt: receipt)
                    return
                case .reported:
                    self.endNaming()
                    self.refresh()
                    self.changeEnded()
                    return
                case .plain:
                    break
                }
            }
            let result = await Task.detached(priority: .userInitiated) {
                WorkspaceModel.run(item: url.lastPathComponent) {
                    try WorkspaceFileOperations().rename(url, to: name, inside: root)
                }
            }.value
            self?.finishRename(naming, result, fieldHasFocus: fieldHasFocus)
        }
    }

    /// Esc keeps the default name: the file already exists, and Esc never deletes it (step 5).
    func cancelNaming() {
        guard naming != nil, !isChangingFiles else { return }
        endNaming()
    }

    private func finishRename(_ named: NewFileNaming, _ result: Result<URL, FileOperationError>, fieldHasFocus: Bool,
                              receipt: LinkRewriteReceipt? = nil) {
        defer { changeEnded() }
        guard naming == named else { return }  // the step ended meanwhile (another folder was opened)
        switch result {
        case .success(let newURL):
            // The open document is the renamed file, or inside the renamed folder (R05..R07): its text, edits and disk
            // baseline stay. A disk check that started with the old name is dropped, and a "moved or deleted"
            // banner it showed is taken away.
            retarget(from: named.url, to: newURL)
            switch named.kind {
            case .newFile, .newFolder: fileHistory.renameCreated(from: named.url, to: newURL)
            case .renameFile, .renameFolder:
                fileHistory.record(FileEntry(kind: .renamed, before: named.url, after: newURL,
                                             isFolder: named.kind == .renameFolder,
                                             stamp: named.kind == .renameFile ? FileStamp.of(newURL) : nil,
                                             identity: ItemIdentity.of(newURL), receipt: receipt))
            }
            endNaming()
            refresh()
            announceNow("Renamed to \(newURL.lastPathComponent).")  // N08
            if receipt != nil { checkOpenDocument() }  // L15: a clean open document is read again from disk
        case .failure(let error):
            switch error {
            case .nameTaken, .invalidName:
                if fieldHasFocus {
                    nameCommitError = error.message.isEmpty ? error.title : "\(error.title) \(error.message)"
                    return
                }
            default:
                break
            }
            endNaming()
            refresh()
            showFileError(error)
        }
    }

    /// The create or rename is over: a save asked meanwhile runs now, after the selection follows the new name.
    func changeEnded() {
        isChangingFiles = false
        if let kind = saveWhenChangeEnds {
            saveWhenChangeEnds = nil
            save(kind)
            settleHeldAction(saved: !isEdited, reported: kind == .manual)  // only when no save had to start
        }
        updateAutosave()  // the timer waited for the change
    }

    func endNaming() {
        let kind = naming?.kind
        naming = nil
        nameDraft = ""
        nameCommitError = nil
        // A01: a new file's name step ends in the document. A folder, and Rename, keep focus on the row (A02).
        if kind == nil || kind == .newFile { documentFocusRequest += 1 }
    }

    /// Section 7: a sheet with the item and the reason in plain words.
    func showFileError(_ error: FileOperationError) {
        errorTitle = error.title
        errorMessage = error.message
    }

    func announceNow(_ text: String) {
        announcement = Announcement(id: (announcement?.id ?? 0) + 1, text: text)
    }

    /// Runs a core file operation and turns any error into a `FileOperationError` for the sheet.
    nonisolated static func run(item: String,
                                        _ operation: () throws -> URL) -> Result<URL, FileOperationError> {
        do {
            return .success(try operation())
        } catch let error as FileOperationError {
            return .failure(error)
        } catch {
            return .failure(.failed(item: item, reason: error.localizedDescription))
        }
    }
}
