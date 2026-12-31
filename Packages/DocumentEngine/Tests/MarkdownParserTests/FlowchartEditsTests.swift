// covers: AC-DIAG-002
// covers: AC-DIAG-007
// Typed edits on the flowchart model (MMD-2, FR-DIAG-001): each edit says what it did, has an exact undo, keeps ids
// stable and leaves every line it did not touch byte for byte as it was.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FlowchartEditsTests {
    let source = "flowchart TD\n    %% keep me\n    A[Start] --> B{Choice}\n    B -->|yes| C([Done])\n    B -.-> D\n    subgraph S\n      E\n    end\n    style A fill:#f9f\n"

    func model(_ text: String? = nil) throws -> FlowchartModel { try FlowchartParser.parse(text ?? source) }
    func written(_ m: FlowchartModel) -> String { FlowchartSerializer.preserving(m) }

    @Test func addNodeAddsOneLineAndLeavesTheRestAlone() throws {
        var m = try model()
        let r = try FlowchartEditor.apply(.addNode(id: "F", text: "Fresh", shape: .circle), to: &m)
        #expect(written(m) == source + "    F((Fresh))\n")
        #expect(r.summary == "Added the node F.")
        #expect(m.nodes.map(\.id).contains("F"))
    }

    @Test func addNodeWhenTheLastLineHasNoEnding() throws {
        var m = try model("flowchart TD\n  A --> B")
        try FlowchartEditor.apply(.addNode(id: "C", text: nil, shape: .rectangle), to: &m)
        #expect(written(m) == "flowchart TD\n  A --> B\n  C[C]")
    }

    @Test func renameChangesEveryUseAndOnlyThoseLines() throws {
        var m = try model()
        let r = try FlowchartEditor.apply(.renameNode(id: "B", to: "Q"), to: &m)
        #expect(written(m) == source.replacingOccurrences(of: "B{Choice}", with: "Q{Choice}").replacingOccurrences(of: "B -->|yes|", with: "Q -->|yes|").replacingOccurrences(of: "B -.->", with: "Q -.->"))
        #expect(m.nodes.map(\.id) == ["A", "Q", "C", "D", "E"])
        #expect(r.changedNothing == false)
    }

    @Test func aNameThatIsUsedIsRefusedAndNothingChanges() throws {
        var m = try model()
        let before = m
        #expect(throws: FlowchartEditError.nameClash("C")) { try FlowchartEditor.apply(.renameNode(id: "B", to: "C"), to: &m) }
        #expect(throws: FlowchartEditError.nameClash("A")) { try FlowchartEditor.apply(.addNode(id: "A", text: nil, shape: .rectangle), to: &m) }
        #expect(m == before)
    }

    @Test func badIdsAndMissingNodesAreRefused() throws {
        var m = try model()
        for bad in ["", "1a", "a-b", "a b", "end", "தமிழ்", "a\n"] {
            #expect(throws: FlowchartEditError.invalidId(bad)) { try FlowchartEditor.apply(.addNode(id: bad, text: nil, shape: .rectangle), to: &m) }
        }
        #expect(throws: FlowchartEditError.noSuchNode("Z")) { try FlowchartEditor.apply(.renameNode(id: "Z", to: "Y"), to: &m) }
        #expect(throws: FlowchartEditError.noSuchNode("Z")) { try FlowchartEditor.apply(.connect(from: "A", to: "Z", link: FlowLink()), to: &m) }
        #expect(throws: FlowchartEditError.invalidText) { try FlowchartEditor.apply(.setNodeText(id: "A", text: "a\nb"), to: &m) }
        #expect(throws: FlowchartEditError.noSuchEdge(9)) { try FlowchartEditor.apply(.labelEdge(index: 9, label: "x"), to: &m) }
    }

    @Test func changeShapeAndText() throws {
        var m = try model()
        try FlowchartEditor.apply(.changeShape(id: "A", shape: .hexagon), to: &m)
        try FlowchartEditor.apply(.setNodeText(id: "C", text: "Finish \"now\""), to: &m)
        #expect(written(m).contains("A{{Start}} --> B{Choice}"))
        #expect(written(m).contains("C([\"Finish #quot;now#quot;\"])"))
        // A node that was only a reference gets a shape of its own.
        try FlowchartEditor.apply(.changeShape(id: "D", shape: .diamond), to: &m)
        #expect(written(m).contains("B -.-> D{D}"))
        let again = try FlowchartEditor.apply(.changeShape(id: "A", shape: .hexagon), to: &m)
        #expect(again.changedNothing)
    }

    @Test func connectAndLabelAnEdge() throws {
        var m = try model()
        try FlowchartEditor.apply(.connect(from: "D", to: "A", link: FlowLink(style: .thick, head: .arrow, label: "again")), to: &m)
        #expect(written(m).hasSuffix("    D ==>|again| A\n"))
        #expect(m.edges.count == 4)
        let r = try FlowchartEditor.apply(.labelEdge(index: 2, label: "maybe"), to: &m)
        #expect(written(m).contains("B -.->|maybe| D"))
        #expect(r.summary == "Labelled edge 3.")
        try FlowchartEditor.apply(.labelEdge(index: 1, label: nil), to: &m)
        #expect(written(m).contains("    B --> C([Done])"))
    }

    @Test func edgeStyleChangesOnlyThatEdgeAndKeepsTheLabel() throws {
        var m = try model()
        let before = m
        let r = try FlowchartEditor.apply(.styleEdge(index: 1, style: .dotted, head: .none), to: &m)
        #expect(r.summary == "Changed the line of edge 2.")
        #expect(m.edges[1].link.style == .dotted && m.edges[1].link.head == FlowArrowHead.none)
        #expect(m.edges[0] == before.edges[0] && m.edges[2] == before.edges[2])
        try FlowchartEditor.apply(.labelEdge(index: 1, label: "x"), to: &m)
        try FlowchartEditor.apply(.styleEdge(index: 1, style: .thick, head: .arrow), to: &m)
        #expect(m.edges[1].link.label == "x" && m.edges[1].link.style == .thick)
        let again = try FlowchartParser.parse(written(m))
        #expect(again.edges == m.edges)
        #expect(throws: FlowchartEditError.noSuchEdge(9)) { try FlowchartEditor.apply(.styleEdge(index: 9, style: .solid, head: .arrow), to: &m) }
        // The exact undo brings the first model back.
        var n = before
        let u = try FlowchartEditor.apply(.styleEdge(index: 0, style: .thick, head: .none), to: &n)
        u.undo(&n)
        #expect(n == before)
    }

    @Test func theSameEdgeStyleChangesNothing() throws {
        var m = try model()
        let before = m
        let current = m.edges[1].link
        let r = try FlowchartEditor.apply(.styleEdge(index: 1, style: current.style, head: current.head), to: &m)
        #expect(r.changedNothing && m == before && written(m) == written(before))
    }

    @Test func freshIdsAreNewAndNeverATakenOrKeptWord() throws {
        var m = try FlowchartParser.parse("flowchart TD\n  a --> B\n  style C fill:#f9f\n  %% D note\n")
        #expect(FlowchartEditor.freshId(in: m) == "E")   // a and B are used (any case), C and D are named by kept lines
        try FlowchartEditor.apply(.addNode(id: "E", text: nil, shape: .rectangle), to: &m)
        #expect(FlowchartEditor.freshId(in: m) == "F")
        // After Z the ids go on with a number.
        var big = "flowchart TD\n"
        for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" { big += "  \(c)\n" }
        #expect(FlowchartEditor.freshId(in: try FlowchartParser.parse(big)) == "A1")
    }

    @Test func duplicateCopiesNodesAndTheirInnerEdgesOnly() throws {
        var m = try model()
        let before = m
        let r = try FlowchartEditor.apply(.duplicate(ids: ["B", "A"]), to: &m)   // the order of the diagram decides
        #expect(r.createdIds.count == 2)
        #expect(m.nodes.count == before.nodes.count + 2)
        let a2 = r.createdIds[0], b2 = r.createdIds[1]
        let original = before.edges.first { $0.from == "A" && $0.to == "B" }!
        #expect(m.edges.contains { $0.from == a2 && $0.to == b2 && $0.link == original.link })
        #expect(m.edges.count == before.edges.count + 1, "edges that leave the copied set are not copied")
        let copyOfA = m.nodes.first { $0.id == a2 }!, a = before.nodes.first { $0.id == "A" }!
        #expect(copyOfA.label == a.label && copyOfA.shape == a.shape)
        // The text reads again as the same graph, and the lines that were not touched keep their bytes.
        #expect(try FlowchartParser.parse(written(m)).nodes == m.nodes)
        #expect(written(m).hasPrefix(written(before).trimmingCharacters(in: .newlines)))
        r.undo(&m)
        #expect(m == before)
        #expect(throws: FlowchartEditError.noSuchNode("Z")) { try FlowchartEditor.apply(.duplicate(ids: ["A", "Z"]), to: &m) }
        let none = try FlowchartEditor.apply(.duplicate(ids: []), to: &m)
        #expect(none.changedNothing && m == before)
    }

    @Test func deleteTakesTheEdgesAndKeepsTheOthers() throws {
        var m = try model()
        let r = try FlowchartEditor.apply(.deleteNode(id: "B"), to: &m)
        #expect(r.summary == "Deleted the node B and 3 edges.")
        #expect(m.nodes.map(\.id) == ["A", "C", "D", "E"])
        #expect(m.edges.isEmpty)
        let text = written(m)
        #expect(text.contains("%% keep me") && text.contains("subgraph S") && text.contains("style A fill:#f9f"))
        // The result is Mermaid the parser reads again, with the same nodes.
        #expect(try FlowchartParser.parse(text).nodes.map(\.id) == ["A", "C", "D", "E"])
    }

    @Test func deleteInTheMiddleOfAChainSplitsIt() throws {
        var m = try model("flowchart LR\n  A --> B --> C --> D\n")
        try FlowchartEditor.apply(.deleteNode(id: "B"), to: &m)
        #expect(written(m) == "flowchart LR\n  A\n  C --> D\n")
        #expect(m.edges.map { $0.from + $0.to } == ["CD"])
    }

    @Test func deleteKeepsTheTextOfOtherNodesInTheSameLine() throws {
        var m = try model("flowchart TD\n  A[Alpha] --> B --> C[Gamma]\n  C --> A\n")
        try FlowchartEditor.apply(.deleteNode(id: "B"), to: &m)
        #expect(try FlowchartParser.parse(written(m)).nodes.count == 2)
        #expect(m.nodes.first { $0.id == "A" }?.label == "Alpha")
        #expect(m.nodes.first { $0.id == "C" }?.label == "Gamma")
    }

    @Test func deleteTellsAboutUnderstoodLinesThatStillMentionTheNode() throws {
        var m = try model()
        let r = try FlowchartEditor.apply(.deleteNode(id: "A"), to: &m)
        #expect(r.lineNumbersToCheck == [9])
        #expect(written(m).contains("style A fill:#f9f"))
    }

    @Test func directionChangesOnlyTheHeader() throws {
        var m = try model("graph TD\n  A --> B\n")
        try FlowchartEditor.apply(.setDirection(.LR), to: &m)
        #expect(written(m) == "graph LR\n  A --> B\n")
        let r = try FlowchartEditor.apply(.setDirection(.LR), to: &m)
        #expect(r.changedNothing)
    }

    @Test func everyEditHasAnExactUndo() throws {
        let edits: [FlowchartEdit] = [
            .addNode(id: "F", text: "x", shape: .stadium), .renameNode(id: "A", to: "Z"), .setNodeText(id: "A", text: "T"),
            .changeShape(id: "B", shape: .circle), .connect(from: "A", to: "C", link: FlowLink()), .labelEdge(index: 0, label: "l"),
            .deleteNode(id: "B"), .setDirection(.BT),
        ]
        for edit in edits {
            var m = try model()
            let start = written(m)
            let r = try FlowchartEditor.apply(edit, to: &m)
            #expect(written(m) != start)
            r.undo(&m)
            #expect(written(m) == start)
            #expect(m == (try model()))
        }
    }

    @Test func editsKeepCRLFAndTheLimitsHold() throws {
        var m = try model("flowchart TD\r\n  A --> B\r\n")
        try FlowchartEditor.apply(.addNode(id: "C", text: nil, shape: .rounded), to: &m)
        #expect(written(m) == "flowchart TD\r\n  A --> B\r\n  C(C)\r\n")
        var big = "flowchart TD\n"
        for i in 0..<FlowchartParser.maxNodes { big += "  N\(i)\n" }
        var b = try model(big)
        #expect(throws: FlowchartEditError.tooManyNodes) { try FlowchartEditor.apply(.addNode(id: "Extra", text: nil, shape: .rectangle), to: &b) }
    }

    // Review of PR 188 (Vignesh): a node that is only a reference in several lines must stay once.
    @Test func deleteNeverLosesAnotherNodeThatIsOnlyWrittenAsAReference() throws {
        var m = try model("flowchart TD\n  X --> B\n  B --> X")
        try FlowchartEditor.apply(.deleteNode(id: "B"), to: &m)
        #expect(m.nodes.map(\.id) == ["X"])
        #expect(written(m) == "flowchart TD\n  X")
        var n = try model("flowchart TD\n  X --> B\n  B --> X\n  Y --> B\n  B --> Y\n")
        try FlowchartEditor.apply(.deleteNode(id: "B"), to: &n)
        #expect(Set(n.nodes.map(\.id)) == ["X", "Y"])
        #expect(try FlowchartParser.parse(written(n)).nodes.count == 2)
    }

    @Test func deleteIsLinearOnABigDiagram() throws {
        var text = "flowchart TD\n"
        for i in 0..<4000 { text += "  N\(i) --> Hub\n  Hub --> N\(i)\n" }
        var m = try model(text)
        try FlowchartEditor.apply(.deleteNode(id: "Hub"), to: &m)
        #expect(m.nodes.count == 4000)
    }

    // Review of PR 188 (Vignesh): the parser rejects reserved words in any case, so the editor must too.
    @Test func reservedWordsAreRefusedInAnyCase() throws {
        var m = try model()
        for word in ["End", "END", "Graph", "classdef", "ClassDef", "Subgraph", "LinkStyle", "default", "Flowchart"] {
            #expect(throws: FlowchartEditError.invalidId(word)) { try FlowchartEditor.apply(.addNode(id: word, text: nil, shape: .rectangle), to: &m) }
        }
        #expect(FlowchartEditor.isValidId("Ending") && FlowchartEditor.isValidId("endpoint"))
    }

    // MMD-F1 (Vignesh, PR 188)
    @Test func aQuoteInALabelSurvivesWritingAndReading() throws {
        var m = try model("flowchart TD\n  A[Start]\n")
        try FlowchartEditor.apply(.setNodeText(id: "A", text: "Say \"hi\""), to: &m)
        let text = written(m)
        #expect(text.contains("#quot;"))
        let again = try model(text)
        #expect(again.nodes.first { $0.id == "A" }?.label == "Say \"hi\"")
        #expect(written(again) == text)
    }

    @Test func changingTheDirectionKeepsTheWordGraph() throws {
        var m = try model("graph TD\n  A --> B\n")
        try FlowchartEditor.apply(.setDirection(.LR), to: &m)
        #expect(written(m) == "graph LR\n  A --> B\n")
        var f = try model("flowchart TD\n  A --> B\n")
        try FlowchartEditor.apply(.setDirection(.BT), to: &f)
        #expect(written(f) == "flowchart BT\n  A --> B\n")
    }

    // MMD-F2 (Vignesh, PR 191): text that holds an entity as plain text is read back as it was.
    @Test func textThatHoldsAnEntityIsReadBackAsItWas() throws {
        for text in ["use #quot; here", "a #35; b", "#quot;#35;", "mix \"q\" and #quot;", "plain #hash"] {
            var m = try model("flowchart TD\n  A[Start]\n")
            try FlowchartEditor.apply(.setNodeText(id: "A", text: text), to: &m)
            let written1 = written(m)
            let again = try model(written1)
            #expect(again.nodes.first { $0.id == "A" }?.label == text, "text: \(text)")
            #expect(written(again) == written1)
        }
    }
}
