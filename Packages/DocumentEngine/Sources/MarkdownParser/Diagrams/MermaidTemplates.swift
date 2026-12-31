// R4-VIS-1 (AC-DIAG-003, AC-DIAG-005; FR-DIAG-001, FR-DIAG-002): starter text for a new Mermaid flowchart, for the
// later "Insert Diagram" menu. Every snippet is standard Mermaid that GitHub draws, is read by `FlowchartParser`, and is
// written back by `FlowchartSerializer.preserving` as exactly the same text.
import Foundation

public enum MermaidTemplates {
    public struct Template: Sendable, Equatable {
        public let name: String
        /// The text between the fences, ending with a line ending.
        public let source: String
    }

    public static let topDown = Template(
        name: "Flowchart, top to bottom",
        source: "flowchart TD\n  A[Start] --> B{Decision}\n  B -->|Yes| C[Do this]\n  B -->|No| D[Do that]\n")

    public static let leftRight = Template(
        name: "Flowchart, left to right",
        source: "flowchart LR\n  A[Start] --> B[Step]\n  B --> C[Finish]\n")

    public static let all: [Template] = [topDown, leftRight]

    /// The whole fenced block for a template, ready to put in a document. `fence` is the mark to use (backticks by
    /// default); the line ending is the document's own.
    public static func block(_ template: Template, lineEnding: String = "\n") -> String {
        let body = template.source.replacingOccurrences(of: "\n", with: lineEnding)
        return "```mermaid" + lineEnding + body + "```" + lineEnding
    }
}
