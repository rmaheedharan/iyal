// R7-15 (FR-DIAG-004, FR-DIAG-003; AC-DIAG-003): a read only reader for `mindmap` blocks.
// Indent depth gives the tree. A node may carry a shape mark that is read as plain text: `id(text)`, `id((text))`,
// `id[text]`, `id{{text}}`. Tabs mixed with spaces, a second root, icons and classes make the WHOLE block unsupported.
// The source is never rewritten.
import Foundation

public struct MindmapNode: Sendable, Equatable {
    public let text: String
    public let children: [MindmapNode]

    public var nodeCount: Int { 1 + children.reduce(0) { $0 + $1.nodeCount } }
    public var depth: Int { 1 + (children.map(\.depth).max() ?? 0) }
}

public enum MermaidMindmapResult: Sendable, Equatable {
    case supported(MindmapNode)
    case unsupported(reason: String, line: Int)
}

public enum MermaidMindmap {
    public static let maxNodes = 5_000
    public static let maxDepth = 50

    private final class Builder {
        var text: String
        var children: [Builder] = []
        init(_ text: String) { self.text = text }
        func freeze() -> MindmapNode { MindmapNode(text: text, children: children.map { $0.freeze() }) }
    }

    public static func read(_ text: String) -> MermaidMindmapResult {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        var sawHeader = false
        var root: Builder?
        var stack: [(indent: Int, node: Builder)] = []
        var count = 0

        for (offset, raw) in lines.enumerated() {
            let number = offset + 1
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }
            if !sawHeader {
                guard trimmed == "mindmap" else { return .unsupported(reason: "This is not a mind map.", line: number) }
                sawHeader = true
                continue
            }
            let indentText = raw.prefix(while: { $0 == " " || $0 == "\t" })
            if indentText.contains(" "), indentText.contains("\t") { return .unsupported(reason: "Tabs and spaces are mixed.", line: number) }
            if trimmed.hasPrefix("::") || trimmed.hasPrefix(":::") { return .unsupported(reason: "Icons and classes are not supported yet.", line: number) }
            let indent = indentText.count
            let node = Builder(nodeText(trimmed))
            guard !node.text.isEmpty else { return .unsupported(reason: "A node has no text.", line: number) }
            count += 1
            guard count <= maxNodes else { return .unsupported(reason: "The mind map has too many nodes.", line: number) }
            while let top = stack.last, top.indent >= indent { stack.removeLast() }
            if let parent = stack.last {
                guard stack.count < maxDepth else { return .unsupported(reason: "The mind map is too deep.", line: number) }
                parent.node.children.append(node)
            } else if root == nil {
                root = node
            } else {
                return .unsupported(reason: "A mind map has one root.", line: number)
            }
            stack.append((indent, node))
        }
        guard sawHeader, let root else { return .unsupported(reason: "This is not a mind map.", line: 0) }
        return .supported(root.freeze())
    }

    /// `id((text))` gives `text`; plain text stays as it is.
    static func nodeText(_ line: String) -> String {
        let shapes: [(String, String)] = [("((", "))"), ("{{", "}}"), ("(", ")"), ("[", "]")]
        for (open, close) in shapes {
            guard let range = line.range(of: open), line.hasSuffix(close), range.upperBound <= line.index(line.endIndex, offsetBy: -close.count) else { continue }
            let prefix = String(line[..<range.lowerBound])
            if prefix.contains(" ") { continue }
            return String(line[range.upperBound..<line.index(line.endIndex, offsetBy: -close.count)]).trimmingCharacters(in: .whitespaces)
        }
        return line
    }
}
