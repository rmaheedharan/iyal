// covers: AC-DIAG-007
// The undo and redo stack of diagram snapshots (R3-VIS-3).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct DiagramHistoryTests {
    @Test func pushUndoAndRedoWalkTheSnapshots() {
        var h = DiagramHistory(initial: "a")
        h.record("b")
        h.record("c")
        #expect(h.current == "c" && h.undoCount == 2)
        #expect(h.undo() == "b")
        #expect(h.undo() == "a")
        #expect(h.undo() == nil)
        #expect(!h.canUndo && h.canRedo)
        #expect(h.redo() == "b")
        #expect(h.redo() == "c")
        #expect(h.redo() == nil)
        #expect(h.current == "c")
    }

    @Test func aNewActionAfterUndoClearsRedo() {
        var h = DiagramHistory(initial: "a")
        h.record("b")
        h.undo()
        #expect(h.canRedo)
        h.record("x")
        #expect(!h.canRedo)
        #expect(h.current == "x")
        #expect(h.undo() == "a")
    }

    @Test func theSameTextIsNotAStep() {
        var h = DiagramHistory(initial: "a")
        h.record("a")
        #expect(!h.canUndo)
        h.record("b")
        h.record("b")
        #expect(h.undoCount == 1)
    }

    @Test func theCapDropsTheOldestSteps() {
        var h = DiagramHistory(initial: "0", limit: 100)
        for i in 1...150 { h.record("\(i)") }
        #expect(h.undoCount == 100)
        var last: String?
        while let step = h.undo() { last = step }
        #expect(last == "50")  // steps 0 to 49 were dropped
    }

    @Test func aLimitBelowOneIsOne() {
        var h = DiagramHistory(initial: "a", limit: 0)
        h.record("b")
        h.record("c")
        #expect(h.undoCount == 1)
        #expect(h.undo() == "b")
    }

    @Test func exactTextComesBackIncludingTamilAndLineEndings() {
        var h = DiagramHistory(initial: "flowchart TD\r\n A[தொடக்கம்] --> B\r\n")
        h.record("flowchart LR\n A --> B\n")
        #expect(h.undo() == "flowchart TD\r\n A[தொடக்கம்] --> B\r\n")
    }
}
