// R5-10 (FR-WS-004, AC-WORK-016): the Back and Forward list of one window. It remembers the last 50 files that were opened,
// by their path in the workspace, in memory only: nothing is written anywhere. Pure.
//
// Rules (checked by `NavigationHistoryTests`):
//   - Opening a file adds it after the current place and drops everything that was forward of it (as a browser does).
//     Opening the file that is already current adds nothing, so a Back or Forward that opens its file is not recorded again.
//   - Only the last 50 files are kept; the oldest one goes first.
//   - Back and Forward skip a file that can no longer be opened (deleted or moved) and say how many were skipped, so the
//     screen can show one quiet note. A skipped file is removed from the list.

import Foundation

public struct NavigationHistory: Sendable, Equatable {
    public static let limit = 50

    /// Where a Back or Forward went, and how many unavailable files it passed on the way.
    public struct Step: Sendable, Equatable {
        public let path: String
        public let skipped: Int
    }

    public private(set) var paths: [String] = []
    /// The index of the current file in `paths`; nil when nothing was opened yet.
    public private(set) var current: Int?

    public init() {}

    public var currentPath: String? { current.map { paths[$0] } }

    /// A file was opened by the user (or by Back or Forward).
    public mutating func record(_ path: String) {
        if path == currentPath { return }
        if let current { paths.removeSubrange((current + 1)...) }
        paths.append(path)
        if paths.count > Self.limit { paths.removeFirst(paths.count - Self.limit) }
        current = paths.count - 1
    }

    /// Whether Back or Forward would have a file to go to, judged by the list alone.
    public var canGoBack: Bool { (current ?? 0) > 0 }
    public var canGoForward: Bool { current.map { $0 < paths.count - 1 } ?? false }

    /// Moves to the nearest earlier file that `isAvailable`. Unavailable files passed on the way are removed.
    /// Returns nil, and changes nothing, when there is none.
    public mutating func goBack(isAvailable: (String) -> Bool) -> Step? {
        guard let current, current > 0 else { return nil }
        var index = current - 1
        while index >= 0, !isAvailable(paths[index]) { index -= 1 }
        guard index >= 0 else { return nil }
        let skipped = current - 1 - index
        let path = paths[index]
        paths.removeSubrange((index + 1)..<current)
        self.current = index
        return Step(path: path, skipped: skipped)
    }

    /// Moves to the nearest later file that `isAvailable`. Unavailable files passed on the way are removed.
    public mutating func goForward(isAvailable: (String) -> Bool) -> Step? {
        guard let current, current < paths.count - 1 else { return nil }
        var index = current + 1
        while index < paths.count, !isAvailable(paths[index]) { index += 1 }
        guard index < paths.count else { return nil }
        let skipped = index - current - 1
        let path = paths[index]
        paths.removeSubrange((current + 1)..<index)
        self.current = current + 1
        return Step(path: path, skipped: skipped)
    }
}
