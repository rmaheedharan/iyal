// covers: AC-DIAG-008
// The text outline of a flowchart (R3-VIS-2).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FlowchartDescriptionTests {
    func lines(_ text: String) throws -> [String] { FlowchartDescription.lines(for: try FlowchartParser.parse(text)) }

    @Test func aSmallChartIsReadInOrderWithLabels() throws {
        let l = try lines("flowchart TD\n A[Start] --> B{Ok?}\n B -->|Yes| C\n B -->|No| D\n")
        #expect(l == [
            "Node A, Start, connects to B.",
            "Node B, Ok?, connects to C (Yes), D (No).",
            "Node C, has no arrows out.",
            "Node D, has no arrows out.",
        ])
    }

    @Test func theSameModelGivesTheSameTextEveryTime() throws {
        let model = try FlowchartParser.parse("flowchart LR\n A --> B\n A --> C\n C --> B\n")
        let first = FlowchartDescription.text(for: model)
        for _ in 0..<5 { #expect(FlowchartDescription.text(for: model) == first) }
    }

    @Test func aLoopIsReadOnceAndASelfLoopSaysItself() throws {
        let l = try lines("flowchart TD\n A --> B\n B --> A\n B --> B\n")
        #expect(l.count == 2)
        #expect(l[0] == "Node A, connects to B.")
        #expect(l[1] == "Node B, connects to A, itself.")
    }

    @Test func aLoopWithNoStartIsStillListed() throws {
        let l = try lines("flowchart TD\n X --> Y\n Y --> X\n")
        #expect(l == ["Node X, connects to Y.", "Node Y, connects to X."])
    }

    @Test func isolatedNodesComeLast() throws {
        let l = try lines("flowchart TD\n Lonely\n A --> B\n")
        #expect(l.last == "Node Lonely, has no arrows out.")
        #expect(l.count == 3)
    }

    @Test func anEmptyChartSaysSo() throws {
        let model = try FlowchartParser.parse("flowchart TD\n")
        #expect(FlowchartDescription.lines(for: model) == ["The diagram is empty."])
        #expect(FlowchartDescription.text(for: model) == "The diagram is empty.")
    }

    @Test func theTextStartsWithTheCountsAndTheDirection() throws {
        let model = try FlowchartParser.parse("flowchart RL\n A --> B\n")
        let text = FlowchartDescription.text(for: model)
        #expect(text.hasPrefix("Flowchart with 2 nodes and 1 arrow, direction right to left.\n"))
    }

    @Test func tamilLabelsAreKept() throws {
        let l = try lines("flowchart TD\n A[தொடக்கம்] --> B[முடிவு]\n")
        #expect(l[0] == "Node A, தொடக்கம், connects to B.")
        #expect(l[1] == "Node B, முடிவு, has no arrows out.")
    }

    @Test func theModelIsNotChanged() throws {
        let model = try FlowchartParser.parse("flowchart TD\n A --> B\n")
        let before = FlowchartSerializer.preserving(model)
        _ = FlowchartDescription.text(for: model)
        #expect(FlowchartSerializer.preserving(model) == before)
    }
}
