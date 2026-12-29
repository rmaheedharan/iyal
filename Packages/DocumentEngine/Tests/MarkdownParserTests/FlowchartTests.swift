// covers: AC-DIAG-003
// covers: AC-DIAG-005
// covers: AC-DIAG-006
// Reading and writing Mermaid flowcharts (MMD-1; FR-DIAG-002, FR-DIAG-003).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FlowchartTests {
    func parse(_ text: String) throws -> FlowchartModel { try FlowchartParser.parse(text) }

    // MARK: The graph

    @Test func nodesEdgesAndDirectionAreRead() throws {
        let m = try parse("flowchart LR\n  A[Start] --> B{Is it ok?}\n  B -->|yes| C((Done))\n  B -- no --> D\n")
        #expect(m.direction == .LR)
        #expect(m.nodes == [
            FlowNode(id: "A", label: "Start", shape: .rectangle), FlowNode(id: "B", label: "Is it ok?", shape: .diamond),
            FlowNode(id: "C", label: "Done", shape: .circle), FlowNode(id: "D"),
        ])
        #expect(m.edges == [
            FlowEdge(from: "A", to: "B", link: FlowLink()), FlowEdge(from: "B", to: "C", link: FlowLink(label: "yes")),
            FlowEdge(from: "B", to: "D", link: FlowLink(label: "no")),
        ])
        #expect(!m.hasUnsupportedLines)
    }

    @Test func everySupportedShapeAndLinkIsRead() throws {
        let shapes: [(String, FlowShape)] = [("A[x]", .rectangle), ("A(x)", .rounded), ("A([x])", .stadium), ("A[[x]]", .subroutine),
                                             ("A[(x)]", .cylinder), ("A((x))", .circle), ("A{x}", .diamond), ("A{{x}}", .hexagon)]
        for (text, shape) in shapes {
            let m = try parse("graph TD\n\(text)\n")
            #expect(m.nodes == [FlowNode(id: "A", label: "x", shape: shape)], "\(text)")
        }
        let links: [(String, FlowLineStyle, FlowArrowHead)] = [("-->", .solid, .arrow), ("---", .solid, .none), ("-.->", .dotted, .arrow),
                                                                 ("-.-", .dotted, .none), ("==>", .thick, .arrow), ("===", .thick, .none)]
        for (token, style, head) in links {
            let m = try parse("graph TD\nA \(token) B\nA\(token)|t|B\n")
            #expect(m.edges.count == 2)
            #expect(m.edges.allSatisfy { $0.link.style == style && $0.link.head == head }, "\(token)")
            #expect(m.edges[1].link.label == "t")
        }
        let m = try parse("graph TD\nA -. maybe .-> B\nA == strong ==> C\nA -- plain --- D\n")
        #expect(m.edges.map(\.link) == [FlowLink(style: .dotted, head: .arrow, label: "maybe"), FlowLink(style: .thick, head: .arrow, label: "strong"),
                                        FlowLink(style: .solid, head: .none, label: "plain")])
    }

    @Test func aChainGivesOneEdgePerLinkAndALaterShapeNamesTheNode() throws {
        let m = try parse("flowchart TD\nA --> B --> C;\nB[Middle]\n")
        #expect(m.edges.map { $0.from + $0.to } == ["AB", "BC"])
        #expect(m.nodes.first { $0.id == "B" }?.label == "Middle")
    }

    @Test func quotedTextCanHoldMarksAndTamilText() throws {
        let m = try parse("flowchart TD\nA[\"தமிழ் (text) [x]\"] --> B(\"a | b\")\n")
        #expect(m.nodes[0].label == "தமிழ் (text) [x]")
        #expect(m.nodes[1].label == "a | b")
        let again = try parse(FlowchartSerializer.canonical(m))
        #expect(again.nodes == m.nodes && again.edges == m.edges)
    }

    // MARK: Nothing is lost (AC-DIAG-006)

    static let corpus: [String] = [
        "flowchart TD\n  A --> B\n",
        "flowchart TD\r\n  A[One] --> B\r\n  B --> C\r\n",
        "graph LR\n\tA --> B",                                           // tab, no final line ending
        "%%{init: {'theme':'dark'}}%%\nflowchart TD\n  %% a comment\n  A --> B\n\n\n  B --> C\n",
        "---\ntitle: x\n---\nflowchart TD\n  A --> B\n",
        "flowchart TD\n  subgraph one\n    A --> B\n  end\n  style A fill:#f9f\n  classDef big font-size:20px\n  class A big\n  click A \"https://x.org\"\n  linkStyle 0 stroke:red\n",
        "flowchart TD\n  A --> B & C\n  A --o B\n  A <--> B\n  A:::big --> B\n  A@{ shape: rect } --> B\n  A>flag] --> B\n  A[/para/] --> B\n  A(((triple))) --> B\n",
        "flowchart TD\n  A --> B; B --> C\n  end\n  é --> B\n",
        "flowchart TD\n   A   -->   B   \n",
        "flowchart TD;\nA-->B\n",
    ]

    @Test func aBlockThatWasOnlyReadIsWrittenBackByteForByte() throws {
        for text in Self.corpus {
            let m = try parse(text)
            #expect(FlowchartSerializer.preserving(m) == text, "\(text.debugDescription)")
        }
    }

    @Test func linesThatAreNotUnderstoodStayWhereTheyWereAndAreNeverApproximated() throws {
        let text = "flowchart TD\n  A --> B & C\n  subgraph s\n    X --> Y\n  end\n  style A fill:#f9f\n  A:::big --> B\n"
        let m = try parse(text)
        #expect(m.hasUnsupportedLines)
        let canon = FlowchartSerializer.canonical(m).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        #expect(canon == ["flowchart TD", "  A --> B & C", "  subgraph s", "  X --> Y", "  end", "  style A fill:#f9f", "  A:::big --> B", ""])
        // The unsupported lines are the same text, in the same order.
        let before = m.statements.filter { if case .unsupported = $0.kind { return true } else { return false } }.map(\.source)
        let after = try parse(FlowchartSerializer.canonical(m)).statements.filter { if case .unsupported = $0.kind { return true } else { return false } }.map(\.source)
        #expect(before == after)
    }

    // MARK: Standard Mermaid, stable (AC-DIAG-003, AC-DIAG-005)

    @Test func canonicalTextIsStableAndKeepsTheGraph() throws {
        for text in Self.corpus {
            let m = try parse(text)
            let once = FlowchartSerializer.canonical(m)
            let again = try parse(once)
            #expect(again.direction == m.direction, "\(text.debugDescription)")
            #expect(again.nodes == m.nodes && again.edges == m.edges, "\(text.debugDescription)")
            #expect(FlowchartSerializer.canonical(again) == once, "second write changes nothing: \(text.debugDescription)")
        }
    }

    @Test func canonicalTextHasOnlyStandardMermaid() throws {
        let m = try parse("graph TD\nA[Start]-- go -->B(( End ))\n")
        #expect(FlowchartSerializer.canonical(m) == "flowchart TD\n  A[Start] -->|go| B((\" End \"))\n")
    }

    @Test func aChangedStatementIsWrittenFromTheModelAndTheRestKeepsItsBytes() throws {
        var m = try parse("flowchart TD\n    A   -->   B\n  %% keep\n  B --> C\n")
        guard let i = m.statements.firstIndex(where: { if case .chain(let f, _) = $0.kind { return f.id == "B" } else { return false } }) else { Issue.record("no statement"); return }
        m.statements[i].kind = .chain(first: FlowNodeRef(id: "B"), steps: [FlowStep(link: FlowLink(label: "x"), node: FlowNodeRef(id: "C", label: "Last", shape: .rounded))])
        m.statements[i].isDirty = true
        m.rebuild()
        #expect(FlowchartSerializer.preserving(m) == "flowchart TD\n    A   -->   B\n  %% keep\n  B -->|x| C(Last)\n")
        #expect(m.nodes.first { $0.id == "C" }?.shape == .rounded)
    }

    @Test func textThatNeedsQuotesGetsThem() {
        #expect(FlowchartSerializer.label("plain text") == "plain text")
        #expect(FlowchartSerializer.label("a (b)") == "\"a (b)\"")
        #expect(FlowchartSerializer.label("say \"hi\"") == "\"say #quot;hi#quot;\"")
        #expect(FlowchartSerializer.label(" x") == "\" x\"")
        #expect(FlowchartSerializer.label("a\u{202E}b") == "\"a\u{202E}b\"")
        #expect(FlowchartSerializer.label("தமிழ்") == "தமிழ்")
    }

    // MARK: Input from a file (limits, errors)

    @Test func textThatIsNotAFlowchartIsRefused() {
        #expect(throws: FlowchartParseError.notAFlowchart) { try FlowchartParser.parse("sequenceDiagram\n  A->>B: hi\n") }
        #expect(throws: FlowchartParseError.notAFlowchart) { try FlowchartParser.parse("") }
        #expect(throws: FlowchartParseError.notAFlowchart) { try FlowchartParser.parse("A --> B\n") }
        #expect(throws: FlowchartParseError.notAFlowchart) { try FlowchartParser.parse("flowchart\nA --> B\n") }
        #expect(throws: FlowchartParseError.notAFlowchart) { try FlowchartParser.parse("flowchart XX\nA --> B\n") }
        #expect(throws: FlowchartParseError.notUTF8) { try FlowchartParser.parse(bytes: [0x66, 0xFF, 0xFE]) }
        #expect(throws: FlowchartParseError.notUTF8) { try FlowchartParser.parse(bytes: Array("flowchart TD\nA\u{0}\n".utf8)) }
    }

    @Test func hugeInputIsRefusedQuicklyAndLimitsAreKept() throws {
        let start = threadCPUTime()
        let big = Array(("flowchart TD\n" + String(repeating: "A --> B\n", count: 400_000)).utf8)
        #expect(throws: FlowchartParseError.tooLarge(bytes: big.count)) { try FlowchartParser.parse(bytes: big) }
        let manyLines = "flowchart TD\n" + String(repeating: "\n", count: FlowchartParser.maxLines + 1)
        #expect(throws: FlowchartParseError.self) { try FlowchartParser.parse(manyLines) }
        let manyNodes = "flowchart TD\n" + (0...FlowchartParser.maxNodes).map { "N\($0)" }.joined(separator: "\n") + "\n"
        #expect(throws: FlowchartParseError.tooManyNodes(FlowchartParser.maxNodes + 1)) { try FlowchartParser.parse(manyNodes) }
        let manyEdges = "flowchart TD\n" + String(repeating: "A --> B\n", count: FlowchartParser.maxEdges + 1)
        #expect(throws: FlowchartParseError.tooManyEdges(FlowchartParser.maxEdges + 1)) { try FlowchartParser.parse(manyEdges) }
        #expect(threadCPUTime() - start < .seconds(10))
    }

    @Test func aVeryLongLineIsKeptAsItIsAndNotRead() throws {
        let long = "A --> " + String(repeating: "B", count: FlowchartParser.maxLineBytes)
        let text = "flowchart TD\n\(long)\nX --> Y\n"
        let m = try parse(text)
        #expect(m.nodes.map(\.id) == ["X", "Y"])
        #expect(FlowchartSerializer.preserving(m) == text)
    }

    @Test func aBigDiagramIsReadInStraightLines() throws {
        func run(_ n: Int) throws -> Duration {
            let text = "flowchart TD\n" + (0..<n).map { "N\($0)[Node \($0)] -->|go| N\($0 + 1)" }.joined(separator: "\n") + "\n"
            let start = threadCPUTime()
            let m = try FlowchartParser.parse(text)
            _ = FlowchartSerializer.canonical(m)
            return threadCPUTime() - start
        }
        _ = try run(500)
        let small = try run(3_000), large = try run(6_000)
        #expect(large < small * 3 + .milliseconds(200), "3,000 lines took \(small), 6,000 took \(large)")
    }

    @Test func theWorkCanBeStopped() throws {
        let text = "flowchart TD\n" + String(repeating: "A --> B\n", count: 5_000)
        #expect(throws: FlowchartParseError.cancelled) { try FlowchartParser.parse(text, isCancelled: { true }) }
    }
}
