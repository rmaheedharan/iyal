// covers: AC-DIAG-003
// covers: AC-DIAG-005
// Read only readers for sequence diagrams and pie charts (R6-16).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct MermaidSequencePieTests {
    func sequence(_ text: String) -> SequenceDiagram? {
        if case .supported(let d) = MermaidSequence.read(text) { return d }
        return nil
    }

    func pie(_ text: String) -> PieChart? {
        if case .supported(let p) = MermaidPie.read(text) { return p }
        return nil
    }

    @Test func threeParticipantsAndFourMessagesAreCounted() {
        let text = """
        sequenceDiagram
          participant A as Alice
          actor B
          A->>B: Hello
          B-->>A: Hi
          A->>C: Ask
          C-->>A: Answer
          Note right of A: thinking
        """
        let d = sequence(text)
        #expect(d?.participantCount == 3)
        #expect(d?.messageCount == 4)
        #expect(d?.noteCount == 1)
        #expect(d?.participants.first?.label == "Alice")
        #expect(d?.participants[1].isActor == true)
        #expect(d?.messages[1].arrow == .dashed)
        #expect(d?.messages[0].hasHead == true)
    }

    @Test func participantsFromMessagesComeInFirstSeenOrder() {
        let d = sequence("sequenceDiagram\n  X->Y: a\n  Y-->X: b\n")
        #expect(d?.participants.map(\.id) == ["X", "Y"])
        #expect(d?.messages.map(\.hasHead) == [false, false])
    }

    @Test func notesOverTwoParticipantsAndLeftOfAreRead() {
        let d = sequence("sequenceDiagram\n  Note over A,B: shared\n  Note left of A: left\n")
        #expect(d?.notes.map(\.place) == [.over, .leftOf])
        #expect(d?.notes[0].participants == ["A", "B"])
        #expect(d?.participantCount == 2)
    }

    @Test func aLoopMakesTheWholeBlockUnsupported() {
        let result = MermaidSequence.read("sequenceDiagram\n  A->>B: hi\n  loop Every minute\n    A->>B: ping\n  end\n")
        guard case .unsupported(_, let line) = result else { Issue.record("should be unsupported"); return }
        #expect(line == 3)
        for word in ["alt x", "opt y", "par z", "activate A", "autonumber", "rect rgb(0,0,0)", "box Blue"] {
            if case .supported = MermaidSequence.read("sequenceDiagram\n  \(word)\n") { Issue.record("\(word) accepted") }
        }
    }

    @Test func notASequenceDiagramIsUnsupported() {
        if case .supported = MermaidSequence.read("flowchart TD\n A --> B\n") { Issue.record("accepted") }
        if case .supported = MermaidSequence.read("") { Issue.record("accepted empty") }
    }

    @Test func commentsBlankLinesAndTamilTextAreFine() {
        let d = sequence("sequenceDiagram\n  %% a comment\n\n  A->>B: வணக்கம்\n")
        #expect(d?.messages.first?.text == "வணக்கம்")
    }

    @Test func aPieChartIsRead() {
        let p = pie("pie showData\n  title Pets\n  \"Dogs\" : 386\n  \"Cats\" : 85.5\n  \"Rats\" : 15\n")
        #expect(p?.title == "Pets")
        #expect(p?.showsData == true)
        #expect(p?.sliceCount == 3)
        #expect(p?.total == 486.5)
        #expect(p?.slices[1].value == 85.5)
    }

    @Test func aTitleOnTheHeaderLineIsRead() {
        #expect(pie("pie title Key elements\n  \"A\" : 1\n")?.title == "Key elements")
        #expect(pie("pie\n  \"A\" : 1\n")?.title == nil)
    }

    @Test func badPieValuesAndLinesMakeTheBlockUnsupported() {
        for bad in ["pie\n  \"A\" : many\n", "pie\n  \"A\" : -3\n", "pie\n  A : 3\n", "pie\n  \"A\" 3\n", "pie\n  \"A\" : 1e99\n",
                    "pie extra words\n", "pie\n  \"A\" : nan\n", "pie\n  \"A\" : inf\n"] {
            if case .supported = MermaidPie.read(bad) { Issue.record("accepted: \(bad)") }
        }
    }

    @Test func tamilLabelsAndSecondTitleLine() {
        let p = pie("pie\n  title முதல்\n  \"நாய்\" : 2\n  title இரண்டாம்\n")
        #expect(p?.slices.first?.label == "நாய்")
        #expect(p?.title == "இரண்டாம்")
    }

    @Test func theReadersNeverChangeTheirInput() {
        let text = "sequenceDiagram\n  A->>B: hi\n"
        let copy = text
        _ = MermaidSequence.read(text)
        #expect(text == copy)
    }

    @Test func aTamilNameEndingInAPulliIsAnId() {
        // "அக்" ends with the pulli U+0BCD (a combining sign), "கணினி" has vowel signs inside.
        let d = sequence("sequenceDiagram\n  அக்->>கணினி: செய்தி\n")
        #expect(d?.participants.map(\.id) == ["அக்", "கணினி"])
        #expect(MermaidSequence.validID("\u{0B85}\u{0B95}\u{0BCD}"))
    }
}
