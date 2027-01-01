// covers: AC-DIAG-001
// covers: AC-NFR-003
// The automatic layout of a flowchart (DIAG-LAYOUT-1).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FlowchartLayoutTests {
    func layout(_ text: String) throws -> (FlowchartModel, FlowchartLayoutResult) {
        let model = try FlowchartParser.parse(text)
        return (model, FlowchartLayout.layout(model))
    }

    func noOverlap(_ result: FlowchartLayoutResult) -> Bool {
        for (i, a) in result.boxes.enumerated() {
            for b in result.boxes[(i + 1)...] where a.overlaps(b) { return false }
        }
        return true
    }

    @Test func theSameInputGivesTheSamePositions() throws {
        let text = "flowchart TD\n A[Start] --> B{Ok?}\n B -->|yes| C\n B -->|no| D\n C --> E\n D --> E\n"
        let first = try layout(text).1
        for _ in 0..<5 { #expect(try layout(text).1 == first) }
    }

    @Test func topDownPutsLaterNodesLower() throws {
        let (_, r) = try layout("flowchart TD\n A --> B\n B --> C\n")
        let a = try #require(r.box(for: "A")), b = try #require(r.box(for: "B")), c = try #require(r.box(for: "C"))
        #expect(a.y < b.y && b.y < c.y)
        #expect(!(a.overlaps(b)) && !(b.overlaps(c)))
    }

    @Test func leftRightPutsLaterNodesToTheRight() throws {
        let (_, r) = try layout("flowchart LR\n A --> B\n B --> C\n")
        let a = try #require(r.box(for: "A")), c = try #require(r.box(for: "C"))
        #expect(a.x < c.x)
    }

    @Test func bottomUpAndRightLeftTurnThePicture() throws {
        let up = try layout("flowchart BT\n A --> B\n").1
        #expect(try #require(up.box(for: "A")).y > (try #require(up.box(for: "B")).y))
        let left = try layout("flowchart RL\n A --> B\n").1
        #expect(try #require(left.box(for: "A")).x > (try #require(left.box(for: "B")).x))
    }

    @Test func brothersShareALayerAndDoNotOverlap() throws {
        let (_, r) = try layout("flowchart TD\n A --> B\n A --> C\n A --> D\n")
        let ys = Set(["B", "C", "D"].compactMap { r.box(for: $0)?.y })
        #expect(ys.count == 1)
        #expect(noOverlap(r))
    }

    @Test func aLoopIsLaidOutAndKeepsEveryNode() throws {
        let (m, r) = try layout("flowchart TD\n A --> B\n B --> C\n C --> A\n C --> C\n")
        #expect(r.boxes.count == m.nodes.count)
        #expect(noOverlap(r))
        let a = try #require(r.box(for: "A")), c = try #require(r.box(for: "C"))
        #expect(a.y < c.y)  // the loop is broken at the edge that goes back
    }

    @Test func anEdgeLabelGetsRoom() throws {
        let plain = try layout("flowchart TD\n A --> B\n").1
        let labelled = try layout("flowchart TD\n A -->|a longer label| B\n").1
        let p = try #require(plain.box(for: "B")).y - (try #require(plain.box(for: "A")).y)
        let l = try #require(labelled.box(for: "B")).y - (try #require(labelled.box(for: "A")).y)
        #expect(l > p)
        #expect(labelled.labelPoints.first != nil)
        #expect(plain.labelPoints.first == .some(nil))
    }

    @Test func tamilTextGetsABoxThatFitsItsLength() throws {
        let (_, r) = try layout("flowchart TD\n A[இயல் என்பது ஒரு எழுத்து இடம்] --> B[x]\n")
        let a = try #require(r.box(for: "A")), b = try #require(r.box(for: "B"))
        #expect(a.width > b.width)
    }

    @Test func emptyInputHasNoBoxes() throws {
        let r = FlowchartLayout.layout(try FlowchartParser.parse("flowchart TD\n"))
        #expect(r.boxes.isEmpty)
    }

    @Test func twoHundredNodesStayQuickAndDoNotOverlap() throws {
        var text = "flowchart TD\n"
        for i in 0..<199 { text += " N\(i) --> N\(i + 1)\n" }
        for i in stride(from: 0, to: 190, by: 7) { text += " N\(i) --> N\(i + 9)\n" }
        text += " N199 --> N0\n"
        let model = try FlowchartParser.parse(text)
        #expect(model.nodes.count == 200)
        let start = Date()
        let r = FlowchartLayout.layout(model)
        #expect(Date().timeIntervalSince(start) < 2.0)
        #expect(r.boxes.count == 200)
        #expect(noOverlap(r))
    }

    @Test func aWideFanOutOf200NodesDoesNotOverlap() throws {
        var text = "flowchart LR\n"
        for i in 0..<200 { text += " Root --> K\(i)\n" }
        let (_, r) = try layout(text)
        #expect(r.boxes.count == 201)
        #expect(noOverlap(r))
    }
}
