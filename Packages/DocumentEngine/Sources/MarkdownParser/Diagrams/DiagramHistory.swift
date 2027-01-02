// R3-VIS-3 (AC-DIAG-007): a small undo and redo stack of Mermaid source snapshots. A plain value: it holds the text
// of the diagram as it was after each user action, the newest last. One user action is one `record`.
import Foundation

public struct DiagramHistory: Sendable, Equatable {
    /// The most steps kept; the oldest is dropped when there are more.
    public static let defaultLimit = 100

    public let limit: Int
    /// The text now.
    public private(set) var current: String
    private var past: [String] = []
    private var future: [String] = []

    public init(initial: String, limit: Int = DiagramHistory.defaultLimit) {
        self.current = initial
        self.limit = max(1, limit)
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public var undoCount: Int { past.count }
    public var redoCount: Int { future.count }

    /// A new text after one user action. The same text as now is not a step. A new action clears redo.
    public mutating func record(_ text: String) {
        guard text != current else { return }
        past.append(current)
        if past.count > limit { past.removeFirst(past.count - limit) }
        current = text
        future = []
    }

    /// Goes back one step and gives the text, or nil when there is nothing to undo.
    @discardableResult
    public mutating func undo() -> String? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        current = previous
        return previous
    }

    /// Goes forward one step and gives the text, or nil when there is nothing to redo.
    @discardableResult
    public mutating func redo() -> String? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        current = next
        return next
    }
}
