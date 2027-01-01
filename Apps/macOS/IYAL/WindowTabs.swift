// Native window tabs (TABS-1, UXC-TABS-01, FR-WS-004, AC-WORK-016): one window per open document; the system joins the
// windows of one workspace into one tab bar. IYAL draws no tab bar of its own. This file holds the window part: the
// workspace's tab identity (T01), Open in New Tab (T02) and open-once per file. The pure rules are `TabSet`.
// UNVERIFIED until a Mac run: how SwiftUI creates the window that `newWindowForTab` asks for (see `openInNewTab`).
import AppKit
import Foundation
import MarkdownParser

@MainActor
enum WindowTabs {
    /// What the next new window must do (Open in New Tab): join `parent`'s tab group and show `path` of `folder`.
    struct Request {
        let folder: URL
        let path: String
        weak var parent: NSWindow?
        let made: Date
    }

    private static var pending: Request?
    private static var adopted = Set<ObjectIdentifier>()
    /// A request older than this (seconds) is dropped, so a window made for another reason never takes it.
    static let requestLifetime: TimeInterval = 3
    weak static var registry: WindowRegistry?

    private static var restoredKeys = Set<String>()
    /// Folders whose restore has ended (or was skipped). Tabs are saved for a folder only after that, so the saved list is
    /// never overwritten by the empty start-up state before it was read (Yazhini, PR 187).
    private static var restoreEnded = Set<String>()
    private static var restoring = false
    private static var terminating = false
    private static var observing = false

    /// T01: all windows of one workspace folder share this identifier, so the system merges them; other folders never do.
    static func identifier(for folder: URL) -> String {
        "iyal.workspace:" + folder.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Called whenever a window attaches to its model (`WindowCoordinator.attach`). Safe to call again and again.
    static func configure(_ window: NSWindow, model: WorkspaceModel, registry: WindowRegistry?) {
        Self.registry = registry ?? Self.registry
        if let request = pending, Date().timeIntervalSince(request.made) > requestLifetime { pending = nil }
        if let request = pending, let parent = request.parent, parent !== window, model.root == nil,
           model.selection == nil, !adopted.contains(ObjectIdentifier(window)) {
            pending = nil
            adopted.insert(ObjectIdentifier(window))
            window.tabbingMode = .preferred
            window.tabbingIdentifier = parent.tabbingIdentifier
            if parent.tabGroup?.windows.contains(window) != true { parent.addTabbedWindow(window, ordered: .above) }
            window.makeKeyAndOrderFront(nil)
            Task { @MainActor in await model.openForTab(folder: request.folder, path: request.path) }
        }
        if let root = model.root {
            window.tabbingMode = .preferred
            let id = identifier(for: root)
            if window.tabbingIdentifier != id { window.tabbingIdentifier = id }
            if restoredKeys.insert(id).inserted { Task { @MainActor in await restoreTabs(model: model, root: root) } }
            saveTabs(model)
        }
        observe()
    }

    // MARK: restore after restart (R01)

    /// Keeps the tabs of the model's folder for the next start. Not while tabs are being restored or the app quits.
    static func saveTabs(_ model: WorkspaceModel) {
        guard !restoring, !terminating, let root = model.root, restoreEnded.contains(identifier(for: root)) else { return }
        // No window shows a file: keep the last list, so closing the last tab (or an app quit that closes windows one by one)
        // never erases it.
        guard let now = snapshot(of: root) else { return }
        OpenTabsStore.shared?.save(now, for: root)
    }

    /// A window closed: its tab leaves the list (unless the whole app is quitting).
    /// When it was the last tab and the app is not quitting, the list is cleared: the user closed everything on purpose,
    /// so nothing comes back at the next start (UXC-TABS-01-R01 restores the tabs that were open).
    static func tabsChanged(afterClosing model: WorkspaceModel) {
        guard !restoring, !terminating, let root = model.root, restoreEnded.contains(identifier(for: root)) else { return }
        if snapshot(of: root) == nil { OpenTabsStore.shared?.save(nil, for: root) } else { saveTabs(model) }
    }

    /// The tabs of `root` now: files in the order of the tab bar, and the selected one. nil when no window shows a file.
    static func snapshot(of root: URL) -> OpenTabsRecord? {
        let key = identifier(for: root)
        let same = (registry?.open ?? []).filter { c in
            guard let r = c.model.root else { return false }
            return identifier(for: r) == key && c.model.selection != nil && c.window != nil
        }
        guard let any = same.first?.window else { return nil }
        let ordered = any.tabGroup?.windows ?? [any]
        let paths = ordered.compactMap { w in same.first { $0.window === w }?.model.selection?.relativePath }
        guard !paths.isEmpty else { return nil }

        // The selected window may be one that is closing (it is no longer in `same`): its neighbour counts then.
        let selectedWindow = any.tabGroup?.selectedWindow ?? any
        var selected = same.first { $0.window === selectedWindow }?.model.selection?.relativePath
        if selected == nil, let at = ordered.firstIndex(of: selectedWindow) {
            let after = ordered[(at + 1)...].lazy.compactMap { w in same.first { $0.window === w }?.model.selection?.relativePath }.first
            let before = ordered[..<at].reversed().lazy.compactMap { w in same.first { $0.window === w }?.model.selection?.relativePath }.first
            selected = after ?? before
        }
        return OpenTabsRecord(tabs: paths, selected: selected)
    }

    /// Opens the tabs that were open at the last quit: this window shows the first one, the others open as new tabs in order,
    /// and the one that was selected is selected again. A file that is gone is skipped without a message. Unsaved edits are
    /// not restored here (UXC-AUTOSAVE-01 decides that).
    private static func restoreTabs(model: WorkspaceModel, root: URL) async {
        defer { restoreEnded.insert(identifier(for: root)); saveTabs(model) }
        var waited = 0
        while model.isLoading || model.files.isEmpty, waited < 100 { try? await Task.sleep(for: .milliseconds(50)); waited += 1 }
        guard model.selection == nil, !restoring, let record = OpenTabsStore.shared?.record(for: root) else { return }
        let present = Set(model.files.map(\.relativePath))
        let set = TabSet(restoring: TabSet.Record(tabs: record.tabs, selected: record.selected), exists: { present.contains($0) })
        guard let first = set.tabs.first, let firstFile = model.files.first(where: { $0.relativePath == first }) else { return }
        restoring = true
        defer { restoring = false }
        model.select(firstFile)
        var parent = registry?.open.first(where: { $0.model === model })?.window
        for id in set.tabs.dropFirst() {
            guard let parentWindow = parent else { break }
            pending = Request(folder: root, path: id, parent: parentWindow, made: Date())
            NSApp.sendAction(#selector(NSResponder.newWindowForTab(_:)), to: nil, from: nil)
            var n = 0
            while window(showing: id, in: root) == nil, n < 100 { try? await Task.sleep(for: .milliseconds(50)); n += 1 }
            // No window came (the system made none): stop, so a failing request costs 5 seconds once, not once per tab.
            guard let made = window(showing: id, in: root) else { pending = nil; break }
            parent = made
        }
        if let selected = set.selected, let w = window(showing: selected, in: root) {
            w.tabGroup?.selectedWindow = w
            w.makeKeyAndOrderFront(nil)
        }
    }

    /// Once: the quit flag, and a save when another tab becomes the selected one.
    private static func observe() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(observer, selector: #selector(TabObserver.willTerminate(_:)),
                                               name: NSApplication.willTerminateNotification, object: nil)
        NotificationCenter.default.addObserver(observer, selector: #selector(TabObserver.windowBecameMain(_:)),
                                               name: NSWindow.didBecomeMainNotification, object: nil)
    }

    private static let observer = TabObserver()

    /// Receives the two notifications on the main thread (selector based, so no value crosses an actor line).
    @MainActor
    private final class TabObserver: NSObject {
        @objc func willTerminate(_ note: Notification) { WindowTabs.quitApproved() }

        @objc func windowBecameMain(_ note: Notification) {
            guard let window = note.object as? NSWindow,
                  let c = WindowTabs.registry?.open.first(where: { $0.window === window }) else { return }
            WindowTabs.saveTabs(c.model)
        }
    }

    /// The window that shows `path` of the folder `root`, if one does (a tab is never made twice for one file).
    static func window(showing path: String, in root: URL) -> NSWindow? {
        let key = identifier(for: root)
        return registry?.open.first { c in
            guard let r = c.model.root, identifier(for: r) == key else { return false }
            return c.model.selection?.relativePath == path
        }?.window
    }

    private static var relaying = false

    /// The other windows of the same workspace folder as `source`.
    private static func siblings(of source: WorkspaceModel) -> [WindowCoordinator] {
        guard let root = source.root else { return [] }
        let key = identifier(for: root)
        return registry?.open.filter { c in
            guard c.model !== source, let r = c.model.root else { return false }
            return identifier(for: r) == key
        } ?? []
    }

    /// F01: a rename or move in one window: the tabs of the other windows that hold the file (or a file below the folder)
    /// follow it. They keep their text and edits (`retarget` does that).
    static func relayMove(from old: URL, to new: URL, source: WorkspaceModel) {
        guard !relaying else { return }
        relaying = true
        defer { relaying = false }
        for c in siblings(of: source) { c.model.retarget(from: old, to: new) }
    }

    /// F02: a file or folder went to the Trash in one window: tabs of other windows that show a file inside it close, when
    /// they have no unsaved edits. A tab with edits stays and shows the "deleted" banner (F03); the user decides there.
    static func relayTrash(_ trashed: URL, source: WorkspaceModel) {
        let base = PathKey.of(trashed)
        for c in siblings(of: source) {
            guard let open = c.model.selection, PathKey.isInside(PathKey.of(open.url), base), !c.model.isEdited else { continue }
            c.window?.performClose(nil)   // asks as a normal close does (a running terminal program is asked about, C03)
        }
    }

    /// T02: a file that another tab already shows is selected there, not opened a second time. Used by `select`.
    /// True when it took the request (the caller then does nothing more).
    static func focusOtherTab(showing file: WorkspaceFile, from model: WorkspaceModel) -> Bool {
        guard let root = model.root, let mine = registry?.open.first(where: { $0.model === model })?.window,
              let other = window(showing: file.relativePath, in: root), other !== mine else { return false }
        other.tabGroup?.selectedWindow = other
        other.makeKeyAndOrderFront(nil)
        return true
    }

    /// The tab windows of the key window's group, in the order of the tab bar (just the key window when it has no tabs).
    private static func tabWindows() -> [NSWindow] {
        guard let key = NSApp.keyWindow else { return [] }
        return key.tabGroup?.windows ?? [key]
    }

    /// T04: whether there is a tab with this number (1 is the first) in the key window's group.
    static func hasTab(number n: Int) -> Bool { n >= 1 && n <= tabWindows().count }

    /// T04: Cmd+1 to Cmd+8. Nothing when there is no such tab.
    static func selectTab(number n: Int) {
        let windows = tabWindows()
        guard n >= 1, n <= windows.count, n <= 8 else { return }
        windows[n - 1].tabGroup?.selectedWindow = windows[n - 1]
        windows[n - 1].makeKeyAndOrderFront(nil)
    }

    /// T04: Cmd+9, the last tab.
    static func selectLastTab() {
        guard let last = tabWindows().last else { return }
        last.tabGroup?.selectedWindow = last
        last.makeKeyAndOrderFront(nil)
    }

    /// The app is quitting for sure: windows that close from now on do not change the saved tabs.
    static func quitApproved() { terminating = true }

    /// T02: Open in New Tab. If the file is open in a tab, that tab is selected. Otherwise a new tab opens next to the
    /// current one. Returns false when nothing could be done.
    @discardableResult
    static func openInNewTab(_ file: WorkspaceFile, from model: WorkspaceModel) -> Bool {
        guard let root = model.root else { return false }
        if let existing = window(showing: file.relativePath, in: root) {
            existing.tabGroup?.selectedWindow = existing
            existing.makeKeyAndOrderFront(nil)
            return true
        }
        guard let parent = registry?.open.first(where: { $0.model === model })?.window else { return false }
        pending = Request(folder: root, path: file.relativePath, parent: parent, made: Date())
        // The system's "new tab" request: SwiftUI makes the window; `configure` joins it and opens the file.
        NSApp.sendAction(#selector(NSResponder.newWindowForTab(_:)), to: nil, from: nil)
        return true
    }
}

extension WorkspaceModel {
    /// The new window of a tab: opens the workspace folder, then shows `path` once the folder is listed.
    func openForTab(folder: URL, path: String) async {
        open(folder: folder)
        var waited = 0
        while isLoading, waited < 100 {   // at most about 5 seconds
            try? await Task.sleep(for: .milliseconds(50))
            waited += 1
        }
        if let file = files.first(where: { $0.relativePath == path }) { select(file) }
    }

    /// File > Open in New Tab: the selected document.
    func openSelectionInNewTab() {
        guard let file = selection else { return }
        WindowTabs.openInNewTab(file, from: self)
    }

    var canOpenInNewTab: Bool { root != nil && selection != nil && selectionIsMarkdown }
}
