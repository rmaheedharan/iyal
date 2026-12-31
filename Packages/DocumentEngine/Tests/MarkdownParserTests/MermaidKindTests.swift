// covers: AC-DIAG-003
// Diagram type detector (R7-13, FR-DIAG-003, FR-DIAG-004). Pure; never rewrites the source.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct MermaidKindTests {
    @Test func graphAndFlowchartAreFlowcharts() {
        #expect(MermaidKind.detect(fenceBody: "graph TD\n  A-->B\n") == .flowchart)
        #expect(MermaidKind.detect(fenceBody: "flowchart LR\n  A-->B\n") == .flowchart)
        #expect(MermaidKind.detect(fenceBody: "graph TD;\nA-->B") == .flowchart)
    }

    @Test func aCommentFirstLineIsSkipped() {
        #expect(MermaidKind.detect(fenceBody: "%% a note\n\n%%{init: {}}%%\npie title Pets\n") == .pie)
    }

    @Test func aLeadingConfigBlockIsSkipped() {
        #expect(MermaidKind.detect(fenceBody: "---\ntitle: X\nconfig:\n  theme: dark\n---\nsequenceDiagram\nA->>B: hi\n") == .sequenceDiagram)
        #expect(MermaidKind.detect(fenceBody: "\n---\ntitle: X\n---\n%% c\nmindmap\n  root\n") == .mindmap)
    }

    @Test func aConfigBlockThatNeverClosesLeavesNoDiagram() {
        #expect(MermaidKind.detect(fenceBody: "---\ntitle: X\ngraph TD\n") == .empty)
    }

    @Test func everyKnownKindIsFound() {
        let table: [(String, MermaidKind)] = [
            ("stateDiagram-v2\n", .stateDiagram), ("stateDiagram\n", .stateDiagram), ("erDiagram\n", .erDiagram),
            ("classDiagram\n", .classDiagram), ("gantt\n", .gantt), ("mindmap\n", .mindmap), ("pie showData\n", .pie),
        ]
        for (text, kind) in table { #expect(MermaidKind.detect(fenceBody: text) == kind) }
    }

    @Test func anEmptyFenceGivesEmpty() {
        #expect(MermaidKind.detect(fenceBody: "") == .empty)
        #expect(MermaidKind.detect(fenceBody: "\n  \n") == .empty)
        #expect(MermaidKind.detect(fenceBody: "%% only a comment\n") == .empty)
        #expect(MermaidKind.empty.name == "empty")
    }

    @Test func anUnknownWordIsOtherAndKept() {
        #expect(MermaidKind.detect(fenceBody: "journey\n title X\n") == .other("journey"))
        #expect(MermaidKind.detect(fenceBody: "Graph TD\n") == .other("Graph"))  // words are case sensitive
        #expect(MermaidKind.detect(fenceBody: "xychart-beta\n") == .other("xychart-beta"))
    }

    @Test func theBadgeSaysWhatIsDrawn() {
        #expect(MermaidKind.gantt.badge == "Shown as source: gantt is not drawn yet")
        #expect(MermaidKind.flowchart.badge == "Drawn as a flowchart")
        #expect(MermaidKind.empty.badge == "Empty diagram: there is nothing to draw")
        #expect(MermaidKind.other("journey").badge == "Shown as source: journey is not a diagram type IYAL knows")
        #expect(MermaidKind.flowchart.isDrawn && !MermaidKind.pie.isDrawn && !MermaidKind.empty.isDrawn)
    }

    @Test func crlfAndByteOrderMarkWork() {
        #expect(MermaidKind.detect(fenceBody: "\u{FEFF}%% c\r\ngantt\r\n  title T\r\n") == .gantt)
    }

    @Test func tamilTextAfterTheKindDoesNotMatter() {
        #expect(MermaidKind.detect(fenceBody: "pie title செல்லப்பிராணிகள்\n \"நாய்\" : 3\n") == .pie)
    }
}
