// R5-12 (FR-WS-002, AC-WORK-002): the order of the sidebar rows. Name (the default), Date Modified, Kind. Folders always come
// first. Pure: nothing is read from the disk; the caller gives each row's name, whether it is a folder and its modified date.
//
// Rules (checked by `SidebarSortTests`):
//   - Name: the Finder's order for numbers and letters (`localizedStandardCompare`), so "note 2" comes before "note 10".
//   - Date Modified: newest first. A row without a date goes last. Equal dates are ordered by name.
//   - Kind: Markdown files first, then the other kinds by extension (a file without an extension first among them), and by
//     name inside a kind. Folders are one kind and go by name.
//   - The sort is stable and does not depend on the order of the input.

import Foundation

public enum SidebarSortKey: String, Sendable, CaseIterable {
    case name
    case dateModified
    case kind

    public static let `default`: SidebarSortKey = .name

    /// The setting as stored; anything unknown gives the default (Name).
    public init(stored: String?) { self = stored.flatMap(SidebarSortKey.init(rawValue:)) ?? .default }

    public var title: String {
        switch self {
        case .name: return "Name"
        case .dateModified: return "Date Modified"
        case .kind: return "Kind"
        }
    }
}

public struct SidebarSortInfo: Sendable {
    public let name: String
    public let isFolder: Bool
    public let modified: Date?

    public init(name: String, isFolder: Bool, modified: Date?) {
        self.name = name
        self.isFolder = isFolder
        self.modified = modified
    }
}

public enum SidebarSort {
    public static func ordered<T>(_ items: [T], by key: SidebarSortKey, info: (T) -> SidebarSortInfo) -> [T] {
        let keyed = items.map { (item: $0, info: info($0)) }
        let folders = keyed.filter(\.info.isFolder)
        let files = keyed.filter { !$0.info.isFolder }
        let order: ((item: T, info: SidebarSortInfo), (item: T, info: SidebarSortInfo)) -> Bool = { a, b in
            switch key {
            case .name:
                return byName(a.info, b.info)
            case .dateModified:
                switch (a.info.modified, b.info.modified) {
                case let (x?, y?): return x != y ? x > y : byName(a.info, b.info)
                case (nil, _?): return false
                case (_?, nil): return true
                case (nil, nil): return byName(a.info, b.info)
                }
            case .kind:
                if a.info.isFolder { return byName(a.info, b.info) }
                let (x, y) = (rank(a.info.name), rank(b.info.name))
                return x != y ? x < y : byName(a.info, b.info)
            }
        }
        return (folders.sorted(by: order) + files.sorted(by: order)).map(\.item)
    }

    private static func byName(_ a: SidebarSortInfo, _ b: SidebarSortInfo) -> Bool {
        let result = a.name.localizedStandardCompare(b.name)
        if result != .orderedSame { return result == .orderedAscending }
        return a.name < b.name  // a fixed answer for names that only differ in form
    }

    /// Markdown first (0), a name without an extension next (1), then the other extensions in letter order.
    private static func rank(_ name: String) -> String {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name.index(after: dot) != name.endIndex else { return "1" }
        let ext = name[name.index(after: dot)...].lowercased()
        return ["md", "markdown"].contains(ext) ? "0" : "2" + ext
    }
}
