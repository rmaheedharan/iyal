// R3-VIS-2 (AC-DIAG-008): the text outline of a flowchart for VoiceOver and for a reader who does not see the picture.
// "Node A, Start, connects to B (Yes), C." The words come from the flowchart model (read only), in a reading order that
// is the same every time: starts first, then each node as it is reached (breadth first), then nodes that are only
// reached through a loop, then nodes that are not connected to anything.
import Foundation

public enum FlowchartDescription {
    /// One line per node. An empty chart gives one line that says so.
    public static func lines(for model: FlowchartModel) -> [String] {
        let nodes = model.nodes
        guard !nodes.isEmpty else { return ["The diagram is empty."] }
        var index: [String: Int] = [:]
        for (i, node) in nodes.enumerated() { index[node.id] = i }
        var outgoing = [[(to: Int, label: String?)]](repeating: [], count: nodes.count)
        var incoming = [Int](repeating: 0, count: nodes.count)
        for edge in model.edges {
            guard let a = index[edge.from], let b = index[edge.to] else { continue }
            outgoing[a].append((b, edge.link.label?.isEmpty == false ? edge.link.label : nil))
            if a != b { incoming[b] += 1 }
        }

        // Reading order.
        var order: [Int] = []
        var seen = [Bool](repeating: false, count: nodes.count)
        func walk(from start: Int) {
            guard !seen[start] else { return }
            var queue = [start]
            seen[start] = true
            var head = 0
            while head < queue.count {
                let node = queue[head]
                head += 1
                order.append(node)
                for next in outgoing[node] where !seen[next.to] {
                    seen[next.to] = true
                    queue.append(next.to)
                }
            }
        }
        // Starts: nodes nothing points to, then nodes with links, then the isolated ones.
        for i in nodes.indices where incoming[i] == 0 && !outgoing[i].isEmpty { walk(from: i) }
        for i in nodes.indices where !seen[i] && !outgoing[i].isEmpty { walk(from: i) }  // only reached through a loop
        for i in nodes.indices where !seen[i] { walk(from: i) }  // not connected to anything

        return order.map { i in
            let node = nodes[i]
            var line = "Node \(node.id)"
            if node.label != nil, node.text != node.id { line += ", \(node.text)" }
            let targets = outgoing[i]
            if targets.isEmpty {
                line += ", has no arrows out"
            } else {
                let parts = targets.map { target -> String in
                    let name = nodes[target.to].id
                    let who = target.to == i ? "itself" : name
                    if let label = target.label { return "\(who) (\(label))" }
                    return who
                }
                line += ", connects to " + parts.joined(separator: ", ")
            }
            return line + "."
        }
    }

    /// The same, as one text with the number of nodes and arrows first.
    public static func text(for model: FlowchartModel) -> String {
        guard !model.nodes.isEmpty else { return "The diagram is empty." }
        let head = "Flowchart with \(model.nodes.count) \(model.nodes.count == 1 ? "node" : "nodes") and \(model.edges.count) \(model.edges.count == 1 ? "arrow" : "arrows"), direction \(directionWords(model.direction))."
        return ([head] + lines(for: model)).joined(separator: "\n")
    }

    static func directionWords(_ direction: FlowDirection) -> String {
        switch direction {
        case .TB, .TD: return "top to bottom"
        case .BT: return "bottom to top"
        case .LR: return "left to right"
        case .RL: return "right to left"
        }
    }
}
