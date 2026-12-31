// covers: AC-DIAG-003
// covers: AC-DIAG-006
// The finder of Mermaid fences (R3-VIS-1).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct MermaidFenceScannerTests {
    @Test func aPlainFenceIsFoundWithItsLinesAndSource() {
        let text = "Intro\n\n```mermaid\nflowchart TD\n  A --> B\n```\n\nEnd\n"
        let fences = MermaidFenceScanner.fences(in: text)
        #expect(fences.count == 1)
        #expect(fences[0].startLine == 3 && fences[0].endLine == 6)
        #expect(fences[0].isClosed)
        #expect(fences[0].source == "flowchart TD\n  A --> B")
    }

    @Test func tildeLongAndIndentedFencesAreFound() {
        let text = "~~~mermaid\nA\n~~~\n\n````mermaid\nB\n````\n\n   ```mermaid\nC\n   ```\n"
        let fences = MermaidFenceScanner.fences(in: text)
        #expect(fences.map(\.source) == ["A", "B", "C"])
    }

    @Test func aLongerFenceIsNotClosedByAShorterOne() {
        let text = "````mermaid\nA\n```\nstill A\n````\n"
        let fences = MermaidFenceScanner.fences(in: text)
        #expect(fences.count == 1)
        #expect(fences[0].source == "A\n```\nstill A")
    }

    @Test func aMermaidFenceInsideAnotherFenceIsCodeAndNotListed() {
        let text = "````markdown\n```mermaid\nA\n```\n````\n\n```mermaid\nB\n```\n"
        let fences = MermaidFenceScanner.fences(in: text)
        #expect(fences.map(\.source) == ["B"])
    }

    @Test func otherLanguagesAreNotListedAndTheNameIgnoresCase() {
        let text = "```swift\nlet a = 1\n```\n```Mermaid\nA\n```\n```mermaid extra words\nB\n```\n"
        #expect(MermaidFenceScanner.fences(in: text).map(\.source) == ["A", "B"])
    }

    @Test func aFenceThatIsNeverClosedRunsToTheEnd() {
        let text = "```mermaid\nA\nB"
        let fences = MermaidFenceScanner.fences(in: text)
        #expect(fences.count == 1)
        #expect(!fences[0].isClosed)
        #expect(fences[0].source == "A\nB")
        #expect(fences[0].endLine == 3)
    }

    @Test func aBacktickFenceWithABacktickInItsInfoIsNotAFence() {
        #expect(MermaidFenceScanner.fences(in: "```mermaid `x`\nA\n```\n").isEmpty)
    }

    @Test func fourSpacesOfIndentIsCodeNotAFence() {
        #expect(MermaidFenceScanner.fences(in: "    ```mermaid\nA\n    ```\n").isEmpty)
    }

    @Test func replacingTheSourceKeepsEveryOtherByte() {
        let text = "Intro  \n\n```mermaid\nflowchart TD\n  A --> B\n```\n\nஇயல் End\n"
        let fence = MermaidFenceScanner.fences(in: text)[0]
        let changed = MermaidFenceScanner.replacingSource(of: fence, with: "flowchart LR\n  X --> Y", in: text)
        #expect(changed == "Intro  \n\n```mermaid\nflowchart LR\n  X --> Y\n```\n\nஇயல் End\n")
        // Putting the old source back gives the old text exactly.
        let again = MermaidFenceScanner.fences(in: changed)[0]
        #expect(MermaidFenceScanner.replacingSource(of: again, with: fence.source, in: changed) == text)
    }

    @Test func crlfTextKeepsItsLineEndings() {
        let text = "A\r\n```mermaid\r\nflowchart TD\r\n  A --> B\r\n```\r\nB\r\n"
        let fence = MermaidFenceScanner.fences(in: text)[0]
        #expect(fence.lineEnding == "\r\n")
        #expect(fence.source == "flowchart TD\r\n  A --> B")
        let changed = MermaidFenceScanner.replacingSource(of: fence, with: "flowchart LR", in: text)
        #expect(changed == "A\r\n```mermaid\r\nflowchart LR\r\n```\r\nB\r\n")
    }

    @Test func anEmptyBlockCanGetASourceAndLoseIt() {
        let text = "```mermaid\n```\nafter\n"
        let fence = MermaidFenceScanner.fences(in: text)[0]
        #expect(fence.source == "")
        let filled = MermaidFenceScanner.replacingSource(of: fence, with: "flowchart TD", in: text)
        #expect(filled == "```mermaid\nflowchart TD\n```\nafter\n")
        let emptied = MermaidFenceScanner.replacingSource(of: MermaidFenceScanner.fences(in: filled)[0], with: "", in: filled)
        #expect(emptied == text)
    }

    @Test func manyFencesInABigDocumentStayFast() {
        var text = ""
        for i in 0..<2000 { text += "Paragraph \(i)\n\n```mermaid\nflowchart TD\n  A\(i) --> B\n```\n\n" }
        let start = Date()
        let fences = MermaidFenceScanner.fences(in: text)
        #expect(fences.count == 2000)
        #expect(Date().timeIntervalSince(start) < 5.0)
    }

    @Test func noFencesGivesAnEmptyList() {
        #expect(MermaidFenceScanner.fences(in: "").isEmpty)
        #expect(MermaidFenceScanner.fences(in: "just text\n").isEmpty)
    }
}
