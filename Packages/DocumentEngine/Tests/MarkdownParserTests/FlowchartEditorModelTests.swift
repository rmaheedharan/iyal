// covers: AC-DIAG-001
// covers: AC-DIAG-002
// covers: AC-DIAG-006
// covers: AC-DIAG-007
// The state of the flowchart editor (DIAG-EDITOR-1): selection, one undo step per edit, Done and Cancel.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FlowchartEditorModelTests {
    let block = "flowchart TD\n  A[Start] --> B{Ok?}\n  %% a comment\n  B -->|yes| C\n  style A fill:#f9f\n"

    func editor(_ text: String? = nil) throws -> FlowchartEditorModel { try FlowchartEditorModel(blockText: text ?? block) }

    @Test func doneWithoutChangesGivesTheExactOriginal() throws {
        var e = try editor()
        e.select(.node("A"))
        #expect(e.doneText() == block)
        #expect(!e.isChanged)
    }

    @Test func addNodeIsOneStepAndUndoPutsTheTextBack() throws {
        var e = try editor()
        let id = try e.addNode()
        #expect(id == "N1")
        #expect(e.model.nodes.contains { $0.id == "N1" })
        #expect(e.selection == .node("N1"))
        #expect(e.isChanged)
        e.undo()
        #expect(e.doneText() == block)
        #expect(!e.canUndo)
        e.redo()
        #expect(e.model.nodes.contains { $0.id == "N1" })
    }

    @Test func addConnectedNodeAddsOneStepWithAnArrow() throws {
        var e = try editor()
        e.select(.node("C"))
        let id = try e.addConnectedNode()
        #expect(e.model.edges.contains { $0.from == "C" && $0.to == id })
        e.undo()  // one undo takes back the node and the arrow together
        #expect(e.doneText() == block)
    }

    @Test func idsAreNeverReused() throws {
        var e = try editor("flowchart TD\n  N1 --> N2\n")
        let id = try e.addNode()
        #expect(id == "N3")
    }

    @Test func unknownLinesSurviveAnEditRoundTrip() throws {
        var e = try editor()
        e.select(.node("C"))
        try e.setLabel("Finish")
        let text = e.doneText()
        #expect(text.contains("%% a comment\n"))
        #expect(text.contains("style A fill:#f9f\n"))
        #expect(text.contains("Finish"))
        let again = try editor(text)
        #expect(again.model.nodes.first { $0.id == "C" }?.text == "Finish")
    }

    @Test func renameShapeAndDirectionEachAreOneStep() throws {
        var e = try editor()
        e.select(.node("A"))
        try e.renameSelected(to: "Begin")
        #expect(e.selection == .node("Begin"))
        try e.setShape(.circle)
        try e.setDirection(.LR)
        #expect(e.model.direction == .LR)
        e.undo(); e.undo(); e.undo()
        #expect(e.doneText() == block)
    }

    @Test func aBadNameIsRefusedAndNothingChanges() throws {
        var e = try editor()
        e.select(.node("A"))
        #expect(throws: FlowchartEditError.nameClash("B")) { try e.renameSelected(to: "B") }
        #expect(!e.canUndo)
        #expect(e.doneText() == block)
    }

    @Test func connectSelectsTheNewEdgeAndALabelCanBeSetAndRemoved() throws {
        var e = try editor()
        e.select(.node("C"))
        try e.connectSelected(to: "A")
        guard case .edge(let index)? = e.selection else { Issue.record("edge not selected"); return }
        try e.setLabel("again")
        #expect(e.model.edges[index].link.label == "again")
        try e.setLabel("")
        #expect(e.model.edges[index].link.label == nil)
    }

    @Test func selfLoopsAndSecondEdgesAreAllowed() throws {
        var e = try editor()
        e.select(.node("A"))
        try e.connectSelected(to: "A")
        e.select(.node("A"))
        try e.connectSelected(to: "B")
        #expect(e.model.edges.filter { $0.from == "A" && $0.to == "B" }.count == 2)
    }

    @Test func deleteTakesTheNodeAndItsEdgesAndUndoRestores() throws {
        var e = try editor()
        e.select(.node("B"))
        #expect(e.canDeleteSelection)
        try e.deleteSelection()
        #expect(!e.model.nodes.contains { $0.id == "B" })
        #expect(e.selection == nil)
        e.undo()
        #expect(e.doneText() == block)
    }

    @Test func aNewEditClearsRedo() throws {
        var e = try editor()
        _ = try e.addNode()
        e.undo()
        #expect(e.canRedo)
        _ = try e.addNode()
        #expect(!e.canRedo)
    }

    @Test func selectingSomethingThatIsNotThereClearsTheSelection() throws {
        var e = try editor()
        e.select(.node("A"))
        e.select(.node("Nope"))
        #expect(e.selection == nil)
        e.select(.edge(99))
        #expect(e.selection == nil)
    }

    @Test func aBlockThatIsNotAFlowchartCannotBeOpened() {
        #expect(throws: FlowchartParseError.self) { try FlowchartEditorModel(blockText: "sequenceDiagram\n A->>B: hi\n") }
    }

    @Test func tamilLabelsAreKept() throws {
        var e = try editor()
        e.select(.node("A"))
        try e.setLabel("தொடக்கம்")
        #expect(e.doneText().contains("தொடக்கம்"))
        #expect(try editor(e.doneText()).model.nodes.first { $0.id == "A" }?.text == "தொடக்கம்")
    }

    static let badLabels = ["a\u{2028}b", "a\u{2029}b", "a\u{85}b", "a\tb", "a\u{0B}b", "a\u{0C}b", "a\u{0}b", "a\nb", "a\rb", "a\u{7F}b"]

    @Test func labelsWithControlOrLineSeparatorCharactersAreRefusedForNodesAndEdges() throws {
        for bad in Self.badLabels {
            var e = try editor()
            e.select(.node("A"))
            #expect(throws: FlowchartEditError.invalidText) { try e.setLabel(bad) }
            e.select(.edge(0))
            #expect(throws: FlowchartEditError.invalidText) { try e.setLabel(bad) }
            #expect(e.doneText() == block)
        }
    }

    @Test func theEditorRefusesTheSameCharactersWhenAddingNodesAndConnecting() throws {
        for bad in Self.badLabels {
            var m = try FlowchartParser.parse(block)
            #expect(throws: FlowchartEditError.invalidText) { try FlowchartEditor.apply(.addNode(id: "Z", text: bad, shape: .rectangle), to: &m) }
            #expect(throws: FlowchartEditError.invalidText) { try FlowchartEditor.apply(.connect(from: "A", to: "C", link: FlowLink(label: bad)), to: &m) }
        }
    }

    @Test func tamilAndOrdinaryLabelsStillWork() throws {
        var e = try editor()
        e.select(.node("A"))
        try e.setLabel("தமிழ் எழுத்து")
        #expect(e.doneText().contains("தமிழ் எழுத்து"))
    }
}
