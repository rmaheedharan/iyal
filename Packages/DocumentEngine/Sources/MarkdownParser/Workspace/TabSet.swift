// FR-WS-004, AC-WORK-016, AC-WORK-006 (TABS-1, UXC-TABS-01): the model of the open tabs of one workspace. Pure: it holds
// file identities (paths relative to the workspace folder, as the app names files) and which one is selected, and answers
// the questions of the contract: open once per file (T02), order and neighbour on close (C04), tab keys (T04), titles of
// equal names (T05), the follow of a rename (F01), and the restore list (R01). It holds no text and no edits: each tab's
// own text, selection and undo stay with its document (T03). The caller passes ids already normalised for the file system
// (for example one spelling of a case-only different name on a case-insensitive disk).

import Foundation

public struct TabSet: Sendable, Equatable {
    public private(set) var tabs: [String] = []
    public private(set) var selected: String?

    public init() {}

    public var isEmpty: Bool { tabs.isEmpty }
    public var selectedIndex: Int? { selected.flatMap { tabs.firstIndex(of: $0) } }

    /// What an open did, so the window layer knows what to build or close.
    public enum Opened: Sendable, Equatable {
        /// The file was open already; its tab is selected. No second tab.
        case selectedExisting
        /// A new tab was made at `index`.
        case addedTab(index: Int)
        /// The selected tab now shows this file instead of `old` (a plain click in the sidebar).
        case replacedCurrent(old: String)
    }

    /// A click on a sidebar row (T02): the file shows in the current tab. If it is open in another tab, that tab is selected.
    @discardableResult
    public mutating func show(_ id: String) -> Opened {
        if tabs.contains(id) { selected = id; return .selectedExisting }
        guard let current = selected, let i = tabs.firstIndex(of: current) else { return openInNewTab(id) }
        tabs[i] = id
        selected = id
        return .replacedCurrent(old: current)
    }

    /// Double-click, Cmd+Return or Open in New Tab (T02): a new tab next to the current one, or the open tab selected.
    @discardableResult
    public mutating func openInNewTab(_ id: String) -> Opened {
        if tabs.contains(id) { selected = id; return .selectedExisting }
        let at = selectedIndex.map { $0 + 1 } ?? tabs.count
        tabs.insert(id, at: at)
        selected = id
        return .addedTab(index: at)
    }

    /// Selects an open tab. False (and nothing changes) when the file is not open.
    @discardableResult
    public mutating func select(_ id: String) -> Bool {
        guard tabs.contains(id) else { return false }
        selected = id
        return true
    }

    /// Closes a tab. The neighbour on the right is selected, or the one on the left when the last tab closed (C04). Closing a
    /// tab that is not selected keeps the selection. Returns the selected file after the close.
    @discardableResult
    public mutating func close(_ id: String) -> String? {
        guard let i = tabs.firstIndex(of: id) else { return selected }
        tabs.remove(at: i)
        if selected == id { selected = tabs.isEmpty ? nil : tabs[min(i, tabs.count - 1)] }
        return selected
    }

    public enum RenameResult: Sendable, Equatable { case renamed, notOpen, nameInUse }

    /// A rename or move of an open file (F01): the tab stays where it is and follows the new name. Refused when another tab
    /// already shows the new name (two tabs never hold one file).
    @discardableResult
    public mutating func rename(_ old: String, to new: String) -> RenameResult {
        guard let i = tabs.firstIndex(of: old) else { return .notOpen }
        if old == new { return .renamed }
        guard !tabs.contains(new) else { return .nameInUse }
        tabs[i] = new
        if selected == old { selected = new }
        return .renamed
    }

    /// A folder was renamed or moved: every open file below it follows (`oldFolder` and `newFolder` have no trailing "/").
    /// Returns the files that changed. Nothing changes when a new name would clash with an open tab.
    @discardableResult
    public mutating func renameFolder(_ oldFolder: String, to newFolder: String) -> [(old: String, new: String)] {
        let prefix = oldFolder + "/"
        let moved = tabs.filter { $0.hasPrefix(prefix) }.map { (old: $0, new: newFolder + "/" + $0.dropFirst(prefix.count)) }
        let after = Set(tabs.filter { !$0.hasPrefix(prefix) })
        guard moved.allSatisfy({ !after.contains($0.new) }), Set(moved.map(\.new)).count == moved.count else { return [] }
        for m in moved { _ = rename(m.old, to: m.new) }
        return moved
    }

    // MARK: switching (T04)

    /// Ctrl+Tab and Window > Select Next Tab: wraps from the last to the first.
    @discardableResult
    public mutating func selectNext() -> String? { step(1) }
    @discardableResult
    public mutating func selectPrevious() -> String? { step(-1) }

    private mutating func step(_ d: Int) -> String? {
        guard !tabs.isEmpty else { return nil }
        let i = selectedIndex ?? (d > 0 ? -1 : 0)
        selected = tabs[((i + d) % tabs.count + tabs.count) % tabs.count]
        return selected
    }

    /// Cmd+1 to Cmd+8: the tab at that number (1 is the first). Nothing when there is no such tab.
    @discardableResult
    public mutating func selectNumber(_ n: Int) -> String? {
        guard n >= 1, n <= 8, n <= tabs.count else { return nil }
        selected = tabs[n - 1]
        return selected
    }

    /// Cmd+9: the last tab.
    @discardableResult
    public mutating func selectLast() -> String? {
        guard let last = tabs.last else { return nil }
        selected = last
        return last
    }

    // MARK: titles (T05)

    public struct Title: Sendable, Equatable {
        public let id: String
        /// The file name.
        public let name: String
        /// The name of the folder, only when another open tab has the same file name.
        public let subtitle: String?
    }

    public func titles() -> [Title] {
        func name(_ id: String) -> String { id.split(separator: "/").last.map(String.init) ?? id }
        var counts: [String: Int] = [:]
        for id in tabs { counts[name(id), default: 0] += 1 }
        return tabs.map { id in
            let n = name(id)
            let parts = id.split(separator: "/")
            let folder = parts.count >= 2 ? String(parts[parts.count - 2]) : nil
            return Title(id: id, name: n, subtitle: counts[n, default: 0] > 1 ? (folder ?? "Top folder") : nil)
        }
    }

    // MARK: restore (R01)

    /// What is kept in application storage: file identity and order, and the selected file. Never text.
    public struct Record: Sendable, Equatable, Codable {
        public var tabs: [String]
        public var selected: String?
        public init(tabs: [String], selected: String?) { self.tabs = tabs; self.selected = selected }
    }

    public static let maxRestoredTabs = 1_000

    public var record: Record { Record(tabs: tabs, selected: selected) }

    /// Rebuilds the tabs from a record. A file that no longer exists is skipped without a message; a repeated file is kept
    /// once. When the selected file is gone, the tab that took its place (the next one, else the previous) is selected.
    public init(restoring record: Record, exists: (String) -> Bool) {
        var seen = Set<String>()
        var kept: [String] = []
        var selectedGone: Int?   // the number of kept tabs before the selected file's place
        for id in record.tabs.prefix(Self.maxRestoredTabs) {
            if !id.isEmpty, !seen.contains(id), exists(id) { kept.append(id); seen.insert(id) }
            else if id == record.selected { selectedGone = kept.count }
        }
        tabs = kept
        if let s = record.selected, seen.contains(s) { selected = s }
        else if let at = selectedGone, !kept.isEmpty { selected = kept[min(at, kept.count - 1)] }
        else { selected = kept.first }
    }
}
