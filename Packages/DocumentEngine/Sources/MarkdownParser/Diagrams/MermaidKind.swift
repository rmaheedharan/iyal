// R7-13 (FR-DIAG-003, FR-DIAG-004; AC-DIAG-003): finds the type of a Mermaid fence from its first meaningful line.
// Comment lines (`%%`), blank lines and a leading `---` config block are skipped. Read only: the source is never changed.
import Foundation

public enum MermaidKind: Sendable, Equatable {
    case flowchart, sequence, pie, state, mindmap, er, classDiagram, gantt
    case other(String)
    case empty

    public static func detect(_ text: String) -> MermaidKind {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        var index = 0
        func isSkippable(_ line: Substring) -> Bool {
            let t = line.trimmingCharacters(in: .whitespaces)
            return t.isEmpty || t.hasPrefix("%%")
        }
        while index < lines.count, isSkippable(lines[index]) { index += 1 }
        if index < lines.count, lines[index].trimmingCharacters(in: .whitespaces) == "---" {
            index += 1
            while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces) != "---" { index += 1 }
            if index >= lines.count { return .empty }  // a config block that never closes
            index += 1
        }
        while index < lines.count, isSkippable(lines[index]) { index += 1 }
        guard index < lines.count else { return .empty }
        let word = lines[index].trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        switch word {
        case "flowchart", "flowchart-v2", "graph": return .flowchart
        case "sequenceDiagram": return .sequence
        case "pie": return .pie
        case "stateDiagram", "stateDiagram-v2": return .state
        case "mindmap": return .mindmap
        case "erDiagram": return .er
        case "classDiagram", "classDiagram-v2": return .classDiagram
        case "gantt": return .gantt
        default: return .other(word)
        }
    }

    /// The name as a person writes it in the fence.
    public var name: String {
        switch self {
        case .flowchart: return "flowchart"
        case .sequence: return "sequenceDiagram"
        case .pie: return "pie"
        case .state: return "stateDiagram-v2"
        case .mindmap: return "mindmap"
        case .er: return "erDiagram"
        case .classDiagram: return "classDiagram"
        case .gantt: return "gantt"
        case .other(let word): return word
        case .empty: return "empty"
        }
    }

    /// True when IYAL has a reader for the type (the reader may still call a block unsupported).
    public var hasReader: Bool {
        switch self {
        case .flowchart, .sequence, .pie, .state, .mindmap, .er: return true
        default: return false
        }
    }

    /// The plain sentence for the preview badge.
    public var badge: String {
        switch self {
        case .empty: return "The diagram is empty"
        case .other(let word) where word.isEmpty: return "Shown as source: this diagram type is not known"
        case .other(let word): return "Shown as source: \(Self.safe(word)) is not drawn yet"
        case .classDiagram, .gantt: return "Shown as source: \(name) is not drawn yet"
        default: return "\(name) diagram"
        }
    }

    /// A word from the fence is shortened and stripped of control characters before it is shown.
    private static func safe(_ word: String) -> String {
        let clean = String(word.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }.prefix(40).map(Character.init))
        return clean
    }
}
