// R7-13 (FR-DIAG-003, FR-DIAG-004, AC-DIAG-003): reads the first line of a Mermaid fence and says which kind of diagram it is, with one
// plain sentence for the badge in the preview. Pure and read only: it never rewrites the source.
//
// Rules (checked by `MermaidKindTests`):
//   - Blank lines and `%%` comment lines (and `%%{ ... }%%` directives) before the first word are skipped.
//   - A leading `---` ... `---` config block is skipped too. One that never closes leaves no diagram: the fence reads as empty.
//   - The first word decides: `graph` and `flowchart` are flowcharts, `stateDiagram` and `stateDiagram-v2` are state diagrams, and the
//     words `sequenceDiagram`, `pie`, `mindmap`, `erDiagram`, `classDiagram` and `gantt` are their own kinds. Any other word is `other`.
//   - Words are exact (Mermaid is case sensitive). `;` or `{` right after the word do not count as part of it.
//   - Only flowcharts are drawn today. For every other kind the badge says that the source is shown.

import Foundation

public enum MermaidKind: Sendable, Equatable {
    case flowchart, sequenceDiagram, pie, stateDiagram, mindmap, erDiagram, classDiagram, gantt
    /// A first word that is not a kind above (the word is kept for the badge).
    case other(String)
    /// No diagram text at all (nothing, only comments, or only a config block).
    case empty

    /// The word to show for this kind.
    public var name: String {
        switch self {
        case .flowchart: return "flowchart"
        case .sequenceDiagram: return "sequenceDiagram"
        case .pie: return "pie"
        case .stateDiagram: return "stateDiagram-v2"
        case .mindmap: return "mindmap"
        case .erDiagram: return "erDiagram"
        case .classDiagram: return "classDiagram"
        case .gantt: return "gantt"
        case .other(let word): return word
        case .empty: return "empty"
        }
    }

    /// True for the kinds the preview draws. One place to change when a reader is added.
    public var isDrawn: Bool { self == .flowchart }

    /// The sentence for the preview badge.
    public var badge: String {
        switch self {
        case .empty: return "Empty diagram: there is nothing to draw"
        case .other(let word): return "Shown as source: \(word) is not a diagram type IYAL knows"
        default: return isDrawn ? "Drawn as a \(name)" : "Shown as source: \(name) is not drawn yet"
        }
    }

    /// The kind of a fence body (the text between the fence lines).
    public static func detect(fenceBody: String) -> MermaidKind {
        var lines = MarkdownBlocks.lines(of: fenceBody)
        if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }
        var index = 0
        var sawConfig = false
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { index += 1; continue }
            if trimmed == "---", !sawConfig {
                sawConfig = true
                index += 1
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces) != "---" { index += 1 }
                if index >= lines.count { return .empty }  // the config block never closes
                index += 1
                continue
            }
            return kind(ofWord: firstWord(trimmed))
        }
        return .empty
    }

    private static func firstWord(_ line: String) -> String {
        String(line.prefix { !$0.isWhitespace && $0 != ";" && $0 != "{" })
    }

    private static func kind(ofWord word: String) -> MermaidKind {
        switch word {
        case "graph", "flowchart", "flowchart-elk": return .flowchart
        case "sequenceDiagram": return .sequenceDiagram
        case "pie": return .pie
        case "stateDiagram", "stateDiagram-v2": return .stateDiagram
        case "mindmap": return .mindmap
        case "erDiagram": return .erDiagram
        case "classDiagram", "classDiagram-v2": return .classDiagram
        case "gantt": return .gantt
        default: return .other(word)
        }
    }
}
