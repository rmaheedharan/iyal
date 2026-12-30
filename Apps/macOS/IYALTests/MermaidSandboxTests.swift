// covers: AC-DIAG-003
// covers: AC-SVG-002
import XCTest
@testable import IYAL

final class MermaidSandboxTests: XCTestCase {
    func testFlowchartsAreDrawn() {
        XCTAssertEqual(MermaidSandbox.decide("flowchart TD\n  A --> B"), .draw(source: "flowchart TD\n  A --> B", ignoredSettings: false))
        XCTAssertEqual(MermaidSandbox.decide("graph LR\nA-->B"), .draw(source: "graph LR\nA-->B", ignoredSettings: false))
        XCTAssertEqual(MermaidSandbox.decide("%% a comment\n\nflowchart TD\nA-->B"), .draw(source: "%% a comment\n\nflowchart TD\nA-->B", ignoredSettings: false))
    }

    func testOtherDiagramsAndEmptyTextStayAsSource() {
        for text in ["sequenceDiagram\nA->>B: hi", "pie title x\n\"a\": 1", "", "   \n%% only a comment"] {
            guard case .showSource = MermaidSandbox.decide(text) else { return XCTFail(text) }
        }
    }

    func testSettingsInsideTheDiagramAreCutOff() {
        let text = "---\nconfig:\n  securityLevel: loose\n---\n%%{init: {\"securityLevel\":\"loose\"}}%%\nflowchart TD\n%%{init:\n {\"theme\":\"x\"}\n}%%\nA-->B"
        XCTAssertEqual(MermaidSandbox.decide(text), .draw(source: "flowchart TD\nA-->B", ignoredSettings: true))
    }

    func testBigDiagramsStayAsSourceWithANote() {
        let many = "flowchart TD\n" + (0..<450).map { "N\($0) --> N\($0 + 1)" }.joined(separator: "\n")
        guard case .showSource(let reason) = MermaidSandbox.decide(many) else { return XCTFail() }
        XCTAssertTrue(reason.contains("too big"))
        guard case .showSource = MermaidSandbox.decide("flowchart TD\n" + String(repeating: "A", count: 100_001)) else { return XCTFail() }
    }

    func testPageAllowsNoScriptsAndLoadsNothing() {
        let csp = MermaidSandbox.contentSecurityPolicy
        XCTAssertTrue(csp.contains("default-src 'none'"))
        XCTAssertTrue(csp.contains("script-src 'none'"))
        XCTAssertTrue(csp.contains("connect-src 'none'"))
        XCTAssertFalse(MermaidSandbox.page.contains("<script"))
        XCTAssertFalse(MermaidSandbox.page.contains("http://") || MermaidSandbox.page.contains("https://"))
        XCTAssertTrue(MermaidSandbox.page.contains(csp))
    }

    func testBootstrapKeepsTheStrictLevelAndTakesTheSourceAsArgument() {
        let script = MermaidSandbox.bootstrapScript
        XCTAssertTrue(script.contains("securityLevel: 'strict'"))
        XCTAssertTrue(script.contains("startOnLoad: false"))
        XCTAssertTrue(script.contains("iyalRender = async function (source, dark)"))
        XCTAssertFalse(script.contains("http"))
    }

    func testSizeAnswerIsCheckedAndCapped() {
        XCTAssertNil(MermaidSandbox.size(fromWidth: 0, height: 10))
        XCTAssertNil(MermaidSandbox.size(fromWidth: .nan, height: 10))
        XCTAssertNil(MermaidSandbox.size(fromWidth: 10, height: .infinity))
        XCTAssertEqual(MermaidSandbox.size(fromWidth: 30_000, height: 50)?.width, 20_000)
        XCTAssertEqual(MermaidSandbox.size(fromWidth: 300, height: 200)?.height, 200)
    }

    func testTheNetworkIsCutTwice() throws {
        XCTAssertTrue(MermaidSandbox.networkGuardScript.contains("window.fetch = off"))
        XCTAssertTrue(MermaidSandbox.networkGuardScript.contains("XMLHttpRequest"))
        XCTAssertTrue(MermaidSandbox.networkGuardScript.contains("WebSocket"))
        let rules = try JSONSerialization.jsonObject(with: Data(MermaidSandbox.blockEverythingRules.utf8)) as? [[String: Any]]
        XCTAssertEqual(rules?.count, 1)
        let action = rules?.first?["action"] as? [String: Any]
        XCTAssertEqual(action?["type"] as? String, "block")
    }
}
