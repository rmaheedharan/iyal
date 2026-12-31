// R6-14 (FR-DOC-002, AC-WORK-010): a word or character goal per document, and the progress toward it. Pure: the numbers come from the
// existing statistics (words, characters); the goals are saved by the app in its own storage (Application Support), never in the
// workspace: `WritingGoals` only turns the list into data and back.
//
// Rules (checked by `WritingGoalTests`):
//   - A goal of zero or less means no goal: there is no progress to show.
//   - The text says the real number ("620 of 500"); only the bar is capped at full (`barFraction` never goes above 1).
//   - `reached` is true from the target on (320 of 500 is not, 500 of 500 is).
//   - Unreadable stored data gives no goals instead of an error, and never changes anything else.

import Foundation

public struct WritingGoal: Codable, Equatable, Sendable {
    public enum Unit: String, Codable, Sendable {
        case words
        case characters

        public var title: String { self == .words ? "words" : "characters" }
    }

    public var unit: Unit
    public var target: Int

    public init(unit: Unit = .words, target: Int) {
        self.unit = unit
        self.target = target
    }

    public var isSet: Bool { target > 0 }

    public struct Progress: Equatable, Sendable {
        public let current: Int
        public let target: Int
        public let unit: Unit
        public let reached: Bool
        /// 0 to 1, for a progress bar. Never above 1.
        public let barFraction: Double
        /// The whole percent, not capped (620 of 500 is 124).
        public let percent: Int
        /// "320 of 500".
        public var label: String { "\(current) of \(target)" }
        /// "320 of 500 words", for VoiceOver and the status bar.
        public var spokenLabel: String { "\(label) \(unit.title)" }
    }

    /// The progress for these counts, or nil when there is no goal.
    public func progress(words: Int, characters: Int) -> Progress? {
        guard isSet else { return nil }
        let current = max(0, unit == .words ? words : characters)
        return Progress(current: current, target: target, unit: unit, reached: current >= target,
                        barFraction: min(1, Double(current) / Double(target)),
                        percent: Int((Double(current) / Double(target) * 100).rounded(.down)))
    }
}

/// The goals of the documents, by a key the app chooses (for example the file's identity). Becomes data and back; no file access.
public struct WritingGoals: Codable, Equatable, Sendable {
    public private(set) var goals: [String: WritingGoal] = [:]

    public init() {}

    public func goal(for key: String) -> WritingGoal? { goals[key].flatMap { $0.isSet ? $0 : nil } }

    /// Setting zero or less removes the goal.
    public mutating func set(_ goal: WritingGoal?, for key: String) {
        if let goal, goal.isSet { goals[key] = goal } else { goals[key] = nil }
    }

    /// The same goal under a new key (a file was moved or renamed). Nothing happens when there is no goal.
    public mutating func move(from old: String, to new: String) {
        guard old != new, let goal = goals[old] else { return }
        goals[old] = nil
        goals[new] = goal
    }

    public func encoded() -> Data { (try? JSONEncoder.sorted.encode(self)) ?? Data() }

    public static func decoded(from data: Data) -> WritingGoals {
        guard let value = try? JSONDecoder().decode(WritingGoals.self, from: data) else { return WritingGoals() }
        var clean = WritingGoals()
        for (key, goal) in value.goals { clean.set(goal, for: key) }  // a stored zero or negative goal is dropped
        return clean
    }
}

private extension JSONEncoder {
    static var sorted: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }
}
