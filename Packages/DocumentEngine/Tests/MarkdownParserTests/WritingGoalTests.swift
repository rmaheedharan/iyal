// covers: AC-WORK-010
// The writing goal and its progress (R6-14, FR-DOC-002). Pure; the app keeps the goals outside the workspace.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct WritingGoalTests {
    @Test func progressIsThreeTwentyOfFiveHundred() throws {
        let p = try #require(WritingGoal(target: 500).progress(words: 320, characters: 1_900))
        #expect(p.label == "320 of 500" && p.spokenLabel == "320 of 500 words")
        #expect(!p.reached && p.percent == 64 && p.barFraction == 0.64)
    }

    @Test func noGoalGivesNoProgress() {
        #expect(WritingGoal(target: 0).progress(words: 5, characters: 5) == nil)
        #expect(WritingGoal(target: -10).progress(words: 5, characters: 5) == nil)
        #expect(!WritingGoal(target: 0).isSet)
    }

    @Test func overTheGoalTheBarIsCappedButTheTextIsNot() throws {
        let p = try #require(WritingGoal(target: 500).progress(words: 620, characters: 0))
        #expect(p.label == "620 of 500" && p.barFraction == 1 && p.percent == 124 && p.reached)
    }

    @Test func reachedFromTheTargetOn() throws {
        #expect(try #require(WritingGoal(target: 500).progress(words: 499, characters: 0)).reached == false)
        #expect(try #require(WritingGoal(target: 500).progress(words: 500, characters: 0)).reached)
    }

    @Test func aCharacterGoalUsesTheCharacterCount() throws {
        let p = try #require(WritingGoal(unit: .characters, target: 1_000).progress(words: 10, characters: 250))
        #expect(p.current == 250 && p.spokenLabel == "250 of 1000 characters" && p.barFraction == 0.25)
    }

    @Test func aNegativeCountIsZero() throws {
        #expect(try #require(WritingGoal(target: 10).progress(words: -4, characters: 0)).current == 0)
    }

    @Test func goalsAreSetReadAndRemoved() {
        var goals = WritingGoals()
        goals.set(.init(target: 500), for: "a.md")
        #expect(goals.goal(for: "a.md") == .init(target: 500) && goals.goal(for: "b.md") == nil)
        goals.set(.init(target: 0), for: "a.md")
        #expect(goals.goal(for: "a.md") == nil && goals.goals.isEmpty)
        goals.set(.init(target: 3), for: "a.md")
        goals.set(nil, for: "a.md")
        #expect(goals.goals.isEmpty)
    }

    @Test func aMovedFileKeepsItsGoal() {
        var goals = WritingGoals()
        goals.set(.init(unit: .characters, target: 90), for: "old.md")
        goals.move(from: "old.md", to: "new/name.md")
        #expect(goals.goal(for: "old.md") == nil && goals.goal(for: "new/name.md") == .init(unit: .characters, target: 90))
        goals.move(from: "none.md", to: "x.md")
        #expect(goals.goal(for: "x.md") == nil)
    }

    @Test func goalsSurviveEncodingAndBadDataGivesNone() {
        var goals = WritingGoals()
        goals.set(.init(target: 500), for: "குறிப்பு.md")
        let back = WritingGoals.decoded(from: goals.encoded())
        #expect(back == goals)
        #expect(WritingGoals.decoded(from: Data("not json".utf8)).goals.isEmpty)
        #expect(WritingGoals.decoded(from: Data()).goals.isEmpty)
    }

    @Test func aStoredZeroGoalIsDroppedWhenRead() {
        let json = #"{"goals":{"a.md":{"unit":"words","target":0},"b.md":{"unit":"words","target":7}}}"#
        let goals = WritingGoals.decoded(from: Data(json.utf8))
        #expect(goals.goals.keys.sorted() == ["b.md"])
    }
}
