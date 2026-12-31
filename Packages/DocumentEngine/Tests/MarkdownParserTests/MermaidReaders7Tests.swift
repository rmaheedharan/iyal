// covers: AC-DIAG-003
// Read only readers: diagram type, state diagram, mind map, ER diagram (R7-13 to R7-16).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct MermaidReaders7Tests {
    // MARK: R7-13 kind

    @Test func aCommentFirstLineIsSkippedAndGraphIsAFlowchart() {
        #expect(MermaidKind.detect("%% note\ngraph TD\n A-->B") == .flowchart)
        #expect(MermaidKind.detect("flowchart LR\n") == .flowchart)
    }

    @Test func anEmptyFenceIsEmpty() {
        #expect(MermaidKind.detect("") == .empty)
        #expect(MermaidKind.detect("\n  \n%% only a comment\n") == .empty)
        #expect(MermaidKind.empty.badge == "The diagram is empty")
    }

    @Test func aLeadingConfigBlockIsSkipped() {
        #expect(MermaidKind.detect("---\ntitle: T\n---\npie\n \"A\" : 1") == .pie)
        #expect(MermaidKind.detect("---\ntitle: never closed\npie") == .empty)
    }

    @Test func eachKnownTypeIsFound() {
        let cases: [(String, MermaidKind)] = [
            ("sequenceDiagram", .sequence), ("stateDiagram-v2", .state), ("stateDiagram", .state), ("mindmap", .mindmap),
            ("erDiagram", .er), ("classDiagram", .classDiagram), ("gantt", .gantt), ("journey", .other("journey")),
        ]
        for (text, kind) in cases { #expect(MermaidKind.detect(text + "\n") == kind) }
    }

    @Test func theBadgeSentenceIsPlain() {
        #expect(MermaidKind.gantt.badge == "Shown as source: gantt is not drawn yet")
        #expect(MermaidKind.other("journey").badge == "Shown as source: journey is not drawn yet")
        #expect(MermaidKind.pie.badge == "pie diagram")
        #expect(MermaidKind.pie.hasReader && !MermaidKind.gantt.hasReader)
        #expect(MermaidKind.other("a\u{1B}b").badge.contains("\u{1B}") == false)
    }

    // MARK: R7-14 state

    func state(_ text: String) -> StateDiagram? { if case .supported(let d) = MermaidState.read(text) { return d }; return nil }

    @Test func fourStatesAndFiveTransitionsAreCounted() {
        let d = state("stateDiagram-v2\n  [*] --> Still\n  Still --> Moving : push\n  Moving --> Still\n  Moving --> Crash\n  Crash --> [*]\n")
        #expect(d?.stateCount == 3)
        #expect(d?.transitionCount == 5)
        #expect(d?.starts == ["Still"])
        #expect(d?.ends == ["Crash"])
        #expect(d?.transitions[1].label == "push")
        let four = state("stateDiagram-v2\n A --> B\n B --> C\n C --> D\n D --> A\n A --> C\n")
        #expect(four?.stateCount == 4 && four?.transitionCount == 5)
    }

    @Test func compositeStatesForksAndNotesAreUnsupported() {
        for extra in ["state X {", "state fork_state <<fork>>", "note right of A : hi", "direction LR", "A : a description"] {
            if case .supported = MermaidState.read("stateDiagram-v2\n [*] --> A\n \(extra)\n") { Issue.record("accepted \(extra)") }
        }
        if case .supported = MermaidState.read("[*] --> A") { Issue.record("no header accepted") }
        if case .supported = MermaidState.read("stateDiagram-v2\n [*] --> [*]\n") { Issue.record("start to end accepted") }
    }

    // MARK: R7-15 mindmap

    func mind(_ text: String) -> MindmapNode? { if case .supported(let n) = MermaidMindmap.read(text) { return n }; return nil }

    @Test func threeLevelsReadAsATree() {
        let n = mind("mindmap\n  root((Idea))\n    A\n      A1\n      A2\n    B[Box]\n")
        #expect(n?.text == "Idea")
        #expect(n?.nodeCount == 5)
        #expect(n?.depth == 3)
        #expect(n?.children.map(\.text) == ["A", "Box"])
        #expect(n?.children[0].children.map(\.text) == ["A1", "A2"])
    }

    @Test func tabsMixedWithSpacesAreUnsupported() {
        if case .supported = MermaidMindmap.read("mindmap\n  root\n \t child\n") { Issue.record("mixed accepted") }
        #expect(mind("mindmap\n\troot\n\t\tchild\n")?.nodeCount == 2)
    }

    @Test func tamilTextIsKept() {
        #expect(mind("mindmap\n  வேர்\n    கிளை(இலை)\n")?.children.first?.text == "இலை")
        #expect(mind("mindmap\n  வேர்\n    கிளை\n")?.children.first?.text == "கிளை")
    }

    @Test func aSecondRootIconsAndEmptyTextAreUnsupported() {
        for bad in ["mindmap\n  a\n  b\n", "mindmap\n  a\n    ::icon(fa fa-book)\n", "mindmap\n  a\n    b\n      ()\n", "pie\n"] {
            if case .supported = MermaidMindmap.read(bad) { Issue.record("accepted \(bad)") }
        }
    }

    @Test func aVeryDeepMindmapIsRefused() {
        var text = "mindmap\n"
        for level in 0..<60 { text += String(repeating: " ", count: level + 1) + "n\(level)\n" }
        if case .supported = MermaidMindmap.read(text) { Issue.record("deep map accepted") }
    }

    // MARK: R7-16 ER

    func er(_ text: String) -> ERDiagram? { if case .supported(let d) = MermaidER.read(text) { return d }; return nil }

    @Test func twoEntitiesAndOneRelationAreCounted() {
        let d = er("erDiagram\n  CUSTOMER ||--o{ ORDER : places\n")
        #expect(d?.entityCount == 2)
        #expect(d?.relationCount == 1)
        #expect(d?.relations.first?.label == "places")
        #expect(d?.relations.first?.rightMark == "o{")
        #expect(d?.relations.first?.identifying == true)
    }

    @Test func attributesWithKeysAndCommentsAreRead() {
        let d = er("erDiagram\n  CAR {\n    string registration PK\n    string make\n    int owner FK, UK \"who\"\n  }\n  CAR }o..|| PERSON : \"is owned by\"\n")
        let car = d?.entities.first
        #expect(car?.attributes.count == 3)
        #expect(car?.attributes[0].keys == ["PK"])
        #expect(car?.attributes[2].keys == ["FK", "UK"])
        #expect(car?.attributes[2].comment == "who")
        #expect(d?.relations.first?.identifying == false)
        #expect(d?.relations.first?.label == "is owned by")
    }

    @Test func badMarksKeysAndUnclosedBlocksAreUnsupported() {
        for bad in ["erDiagram\n A ||--x{ B : l\n", "erDiagram\n A ||-- B : l\n", "erDiagram\n A ||--o{ B\n",
                    "erDiagram\n A {\n string x XX\n }\n", "erDiagram\n A {\n string x\n", "erDiagram\n A {\n x\n }\n", "graph TD\n"] {
            if case .supported = MermaidER.read(bad) { Issue.record("accepted \(bad)") }
        }
    }

    @Test func aBareEntityNameIsDeclared() {
        #expect(er("erDiagram\n  LONELY\n")?.entityCount == 1)
    }
}
