// covers: AC-DIAG-003
// covers: AC-DIAG-005
// The starter snippets for a new flowchart (R4-VIS-1).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct MermaidTemplatesTests {
    @Test func everySnippetParsesAndWritesBackToTheSameText() throws {
        for template in MermaidTemplates.all {
            let model = try FlowchartParser.parse(template.source)
            #expect(!model.hasUnsupportedLines, Comment(rawValue: template.name))
            #expect(FlowchartSerializer.preserving(model) == template.source)
            #expect(model.nodes.count >= 3)
        }
    }

    @Test func theDirectionsAreTheOnesTheNamesSay() throws {
        #expect(try FlowchartParser.parse(MermaidTemplates.topDown.source).direction == .TD)
        #expect(try FlowchartParser.parse(MermaidTemplates.leftRight.source).direction == .LR)
    }

    @Test func aBlockIsFencedWithTheDocumentsOwnLineEnding() {
        let lf = MermaidTemplates.block(MermaidTemplates.topDown)
        #expect(lf.hasPrefix("```mermaid\nflowchart TD\n"))
        #expect(lf.hasSuffix("\n```\n"))
        let crlf = MermaidTemplates.block(MermaidTemplates.topDown, lineEnding: "\r\n")
        #expect(crlf.hasPrefix("```mermaid\r\nflowchart TD\r\n"))
        #expect(!crlf.replacingOccurrences(of: "\r\n", with: "").contains("\n"))
    }
}
