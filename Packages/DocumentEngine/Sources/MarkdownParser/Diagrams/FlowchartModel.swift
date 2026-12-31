// FR-DIAG-002, FR-DIAG-003, AC-DIAG-003, AC-DIAG-005, AC-DIAG-006 (MMD-1): the model of a Mermaid flowchart.
//
// A flowchart block is read into statements, one per source line. A line that the model understands becomes a
// `chain` (a node, or nodes joined by links). Every other line (comments, blank lines, `subgraph`, `style`,
// `classDef`, `click`, shapes and arrows that are not supported, several statements on one line) stays as it is
// written, in its place (`unsupported`). Nothing is approximated: the original text of every line is kept, so a block
// that was not edited is written back byte for byte (AC-DIAG-006, UXC-DIAG-01 DIAG-G03).
//
// Supported: direction (TB, TD, BT, RL, LR); nodes `A`, `A[text]`, `A(text)`, `A([text])`, `A[[text]]`, `A[(text)]`,
// `A((text))`, `A{text}`, `A{{text}}` (text may be in double quotes); links `-->`, `---`, `-.->`, `-.-`, `==>`, `===`,
// with a label (`-->|text|`, `-- text -->`, `-. text .->`, `== text ==>`); chains `A --> B --> C`; a final `;`.
// Ids are letters, digits and `_`, starting with a letter or `_`.

import Foundation

public enum FlowDirection: String, Sendable, Equatable, CaseIterable {
    case TB, TD, BT, RL, LR
}

public enum FlowShape: Sendable, Equatable, CaseIterable {
    case rectangle, rounded, stadium, subroutine, cylinder, circle, diamond, hexagon

    /// The opening and closing marks around the text.
    var marks: (open: String, close: String) {
        switch self {
        case .rectangle: return ("[", "]")
        case .rounded: return ("(", ")")
        case .stadium: return ("([", "])")
        case .subroutine: return ("[[", "]]")
        case .cylinder: return ("[(", ")]")
        case .circle: return ("((", "))")
        case .diamond: return ("{", "}")
        case .hexagon: return ("{{", "}}")
        }
    }
}

public enum FlowLineStyle: Sendable, Equatable { case solid, dotted, thick }
public enum FlowArrowHead: Sendable, Equatable { case arrow, none }

/// A node as the graph sees it. `label == nil` means the text is the id.
public struct FlowNode: Sendable, Equatable {
    public var id: String
    public var label: String?
    public var shape: FlowShape
    public var text: String { label ?? id }
    public init(id: String, label: String? = nil, shape: FlowShape = .rectangle) { self.id = id; self.label = label; self.shape = shape }
}

public struct FlowLink: Sendable, Equatable {
    public var style: FlowLineStyle
    public var head: FlowArrowHead
    public var label: String?
    public init(style: FlowLineStyle = .solid, head: FlowArrowHead = .arrow, label: String? = nil) { self.style = style; self.head = head; self.label = label }
}

public struct FlowEdge: Sendable, Equatable {
    public var from: String
    public var to: String
    public var link: FlowLink
    public init(from: String, to: String, link: FlowLink) { self.from = from; self.to = to; self.link = link }
}

/// A node as written in a statement. `shape == nil`: the id only, no text and no shape (a reference).
public struct FlowNodeRef: Sendable, Equatable {
    public var id: String
    public var label: String?
    public var shape: FlowShape?
    public init(id: String, label: String? = nil, shape: FlowShape? = nil) { self.id = id; self.label = label; self.shape = shape }
}

public struct FlowStep: Sendable, Equatable {
    public var link: FlowLink
    public var node: FlowNodeRef
    public init(link: FlowLink, node: FlowNodeRef) { self.link = link; self.node = node }
}

public struct FlowStatement: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// `flowchart TD` or `graph LR`.
        case header(FlowDirection)
        /// A node, or nodes joined by links.
        case chain(first: FlowNodeRef, steps: [FlowStep])
        /// Kept exactly as written.
        case unsupported
    }
    public var kind: Kind
    /// The line as it was read, without the line ending and without the indent.
    public var source: String
    public var indent: String
    /// `"\n"`, `"\r\n"` or `""` (the last line).
    public var ending: String
    /// True when the model changed this statement: it is written from the model, not from `source`.
    public var isDirty: Bool

    public init(kind: Kind, source: String, indent: String = "", ending: String = "\n", isDirty: Bool = false) {
        self.kind = kind; self.source = source; self.indent = indent; self.ending = ending; self.isDirty = isDirty
    }
}

public struct FlowchartModel: Sendable, Equatable {
    public var direction: FlowDirection
    /// The word the header used: `flowchart` or `graph`. An edit of the direction keeps it.
    public var keyword: String
    public var statements: [FlowStatement]
    /// Nodes in the order they first appear; a later statement with text or shape sets them.
    public private(set) var nodes: [FlowNode] = []
    /// Edges in source order (a chain gives one edge per link).
    public private(set) var edges: [FlowEdge] = []

    public init(direction: FlowDirection, statements: [FlowStatement], keyword: String = "flowchart") {
        self.direction = direction
        self.keyword = keyword == "graph" ? "graph" : "flowchart"
        self.statements = statements
        rebuild()
    }

    /// Reads `nodes` and `edges` again from the statements. Call it after changing `statements`.
    public mutating func rebuild() {
        var order: [String: Int] = [:]
        var nodes: [FlowNode] = []
        var edges: [FlowEdge] = []
        func note(_ ref: FlowNodeRef) {
            if let i = order[ref.id] {
                if let shape = ref.shape { nodes[i].shape = shape; nodes[i].label = ref.label }
            } else {
                order[ref.id] = nodes.count
                nodes.append(FlowNode(id: ref.id, label: ref.shape == nil ? nil : ref.label, shape: ref.shape ?? .rectangle))
            }
        }
        for statement in statements {
            guard case .chain(let first, let steps) = statement.kind else { continue }
            note(first)
            var previous = first.id
            for step in steps {
                note(step.node)
                edges.append(FlowEdge(from: previous, to: step.node.id, link: step.link))
                previous = step.node.id
            }
        }
        self.nodes = nodes
        self.edges = edges
    }

    /// True when every line was understood (nothing is `unsupported` except blank lines and comments).
    public var hasUnsupportedLines: Bool {
        statements.contains { statement in
            guard case .unsupported = statement.kind else { return false }
            let t = statement.source.trimmingCharacters(in: .whitespaces)
            return !(t.isEmpty || t.hasPrefix("%%"))
        }
    }
}
