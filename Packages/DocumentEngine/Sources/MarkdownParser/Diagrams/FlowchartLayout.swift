// DIAG-LAYOUT-1 (FR-DIAG-001, AC-DIAG-001, AC-NFR-003, UXC-DIAG-01 section 8, DIAG-UX-003): a layered automatic layout
// for the flowchart model. Nothing is drawn here: it only answers where each node box goes.
//
// The steps are the usual layered ones, kept simple and fully repeatable (same input, same answer, no randomness):
//  1. Loops are broken: an edge that points back to a node on the current walk is turned around for the layout only.
//  2. Each node gets a layer: the longest path from a start node.
//  3. The order inside each layer is improved by a fixed number of sweeps (average place of the neighbours; ties keep
//     the order the nodes first appear in the source).
//  4. Boxes are put in a row per layer with a gap, the rows are centred on each other, and the layers are spaced so that
//     edge labels have room.
//  5. The direction (TD, TB, BT, LR, RL) turns the picture.
// The work is linear in nodes and edges for each sweep and the number of sweeps is fixed, so 200 nodes stay quick.
import Foundation

public struct FlowchartBox: Sendable, Equatable {
    public let id: String
    /// Top left corner, in points, with the picture starting at (0, 0).
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }

    func overlaps(_ other: FlowchartBox) -> Bool {
        x < other.x + other.width && other.x < x + width && y < other.y + other.height && other.y < y + height
    }
}

public struct FlowchartLayoutResult: Sendable, Equatable {
    /// One box per node, in the order the nodes appear in the model.
    public let boxes: [FlowchartBox]
    /// Where the label of edge `i` (same order as `model.edges`) goes: the middle between its two boxes. nil without a label.
    public let labelPoints: [FlowchartPoint?]
    public let width: Double
    public let height: Double

    public func box(for id: String) -> FlowchartBox? { boxes.first { $0.id == id } }
}

public struct FlowchartPoint: Sendable, Equatable {
    public let x: Double
    public let y: Double
}

public enum FlowchartLayout {
    /// Looks of the layout. The defaults are the ones the editor uses.
    public struct Metrics: Sendable, Equatable {
        public var characterWidth = 8.0
        public var minWidth = 64.0
        public var padding = 24.0
        public var nodeHeight = 40.0
        public var nodeGap = 32.0
        public var layerGap = 56.0
        /// Extra room between two layers when an edge between them has a label.
        public var labelRoom = 24.0
        public var margin = 16.0
        public init() {}
    }

    static let sweeps = 4

    public static func layout(_ model: FlowchartModel, metrics: Metrics = Metrics()) -> FlowchartLayoutResult {
        let nodes = model.nodes
        let count = nodes.count
        guard count > 0 else { return FlowchartLayoutResult(boxes: [], labelPoints: [], width: 0, height: 0) }
        var index: [String: Int] = [:]
        for (i, node) in nodes.enumerated() { index[node.id] = i }

        // Sizes (along the row: `span`, along the flow: `depth`) before the direction is applied.
        let horizontalFlow = model.direction == .LR || model.direction == .RL
        var boxWidth = [Double](repeating: 0, count: count)
        var boxHeight = [Double](repeating: 0, count: count)
        for (i, node) in nodes.enumerated() {
            let chars = Double(node.text.unicodeScalars.count)
            var w = max(metrics.minWidth, chars * metrics.characterWidth + metrics.padding)
            var h = metrics.nodeHeight
            if node.shape == .diamond || node.shape == .hexagon { w *= 1.4; h *= 1.3 }
            if node.shape == .circle { let d = max(w, h); w = d; h = d }
            boxWidth[i] = w
            boxHeight[i] = h
        }

        // Edges as index pairs; edges to unknown nodes cannot happen, but are skipped.
        var pairs: [(from: Int, to: Int, labelled: Bool)] = []
        for edge in model.edges {
            if let a = index[edge.from], let b = index[edge.to] {
                pairs.append((a, b, edge.link.label?.isEmpty == false))
            }
        }

        let forward = breakLoops(count: count, pairs: pairs.map { ($0.from, $0.to) })
        let layerOf = assignLayers(count: count, edges: forward)
        let layerCount = (layerOf.max() ?? 0) + 1
        var rows = [[Int]](repeating: [], count: layerCount)
        for i in 0..<count { rows[layerOf[i]].append(i) }
        order(&rows, edges: forward, layerOf: layerOf)

        // Room between layers: bigger when an edge that ends in the next layer has a label.
        var gap = [Double](repeating: metrics.layerGap, count: max(layerCount - 1, 0))
        for pair in pairs where pair.labelled {
            let a = layerOf[pair.from], b = layerOf[pair.to]
            let low = min(a, b)
            if abs(a - b) >= 1, low < gap.count { gap[low] = metrics.layerGap + metrics.labelRoom }
        }

        // Positions: `along` is the place inside the row, `layerPos` the place along the flow.
        func span(_ i: Int) -> Double { horizontalFlow ? boxHeight[i] : boxWidth[i] }
        func depth(_ i: Int) -> Double { horizontalFlow ? boxWidth[i] : boxHeight[i] }
        var rowSize = [Double](repeating: 0, count: layerCount)
        var rowDepth = [Double](repeating: 0, count: layerCount)
        for (l, row) in rows.enumerated() {
            rowSize[l] = row.reduce(0) { $0 + span($1) } + Double(max(row.count - 1, 0)) * metrics.nodeGap
            rowDepth[l] = row.map(depth).max() ?? 0
        }
        let widest = rowSize.max() ?? 0
        var layerStart = [Double](repeating: 0, count: layerCount)
        var cursor = 0.0
        for l in 0..<layerCount {
            layerStart[l] = cursor
            cursor += rowDepth[l] + (l < gap.count ? gap[l] : 0)
        }
        let totalDepth = cursor

        var x = [Double](repeating: 0, count: count)
        var y = [Double](repeating: 0, count: count)
        for (l, row) in rows.enumerated() {
            var along = (widest - rowSize[l]) / 2
            for i in row {
                let across = layerStart[l] + (rowDepth[l] - depth(i)) / 2
                if horizontalFlow {
                    x[i] = across
                    y[i] = along
                } else {
                    x[i] = along
                    y[i] = across
                }
                along += span(i) + metrics.nodeGap
            }
        }

        let pictureWidth = horizontalFlow ? totalDepth : widest
        let pictureHeight = horizontalFlow ? widest : totalDepth
        // BT and RL turn the picture round.
        for i in 0..<count {
            if model.direction == .BT { y[i] = pictureHeight - y[i] - boxHeight[i] }
            if model.direction == .RL { x[i] = pictureWidth - x[i] - boxWidth[i] }
        }

        let boxes = (0..<count).map {
            FlowchartBox(id: nodes[$0].id, x: x[$0] + metrics.margin, y: y[$0] + metrics.margin,
                         width: boxWidth[$0], height: boxHeight[$0])
        }
        var labels: [FlowchartPoint?] = []
        for edge in model.edges {
            guard edge.link.label?.isEmpty == false, let a = index[edge.from], let b = index[edge.to] else {
                labels.append(nil)
                continue
            }
            labels.append(FlowchartPoint(x: (boxes[a].centerX + boxes[b].centerX) / 2,
                                         y: (boxes[a].centerY + boxes[b].centerY) / 2))
        }
        return FlowchartLayoutResult(boxes: boxes, labelPoints: labels,
                                     width: pictureWidth + 2 * metrics.margin, height: pictureHeight + 2 * metrics.margin)
    }

    // MARK: Steps

    /// The edges without loops: an edge to a node that is on the walk now is turned around. Walks start at the nodes in
    /// source order, so the answer does not change between runs. Written without recursion (a long chain must not
    /// use up the stack).
    static func breakLoops(count: Int, pairs: [(Int, Int)]) -> [(Int, Int)] {
        var out = [[Int]](repeating: [], count: count)
        for (k, pair) in pairs.enumerated() { out[pair.0].append(k) }
        var state = [UInt8](repeating: 0, count: count)  // 0 new, 1 on the walk, 2 done
        var result = pairs
        for start in 0..<count where state[start] == 0 {
            var stack: [(node: Int, next: Int)] = [(start, 0)]
            state[start] = 1
            while let top = stack.last {
                if top.next < out[top.node].count {
                    stack[stack.count - 1].next += 1
                    let k = out[top.node][top.next]
                    let target = pairs[k].1
                    if state[target] == 1 {
                        result[k] = (pairs[k].1, pairs[k].0)  // a back edge: turned around
                    } else if state[target] == 0 {
                        state[target] = 1
                        stack.append((target, 0))
                    }
                } else {
                    state[top.node] = 2
                    stack.removeLast()
                }
            }
        }
        // A self loop (A --> A) has no direction to turn: it adds nothing to the layering.
        return result.filter { $0.0 != $0.1 }
    }

    /// Longest path from a start node, on edges without loops.
    static func assignLayers(count: Int, edges: [(Int, Int)]) -> [Int] {
        var incoming = [Int](repeating: 0, count: count)
        var out = [[Int]](repeating: [], count: count)
        for (a, b) in edges {
            out[a].append(b)
            incoming[b] += 1
        }
        var layer = [Int](repeating: 0, count: count)
        var ready = (0..<count).filter { incoming[$0] == 0 }
        var head = 0
        while head < ready.count {
            let node = ready[head]
            head += 1
            for next in out[node] {
                layer[next] = max(layer[next], layer[node] + 1)
                incoming[next] -= 1
                if incoming[next] == 0 { ready.append(next) }
            }
        }
        return layer
    }

    /// A fixed number of sweeps down and up; each puts a node at the average place of its neighbours in the layer
    /// before (down) or after (up). Equal averages keep the order from the source.
    static func order(_ rows: inout [[Int]], edges: [(Int, Int)], layerOf: [Int]) {
        let count = layerOf.count
        var above = [[Int]](repeating: [], count: count)
        var below = [[Int]](repeating: [], count: count)
        for (a, b) in edges {
            below[a].append(b)
            above[b].append(a)
        }
        var place = [Double](repeating: 0, count: count)
        func refresh(_ l: Int) { for (p, node) in rows[l].enumerated() { place[node] = Double(p) } }
        for l in rows.indices { refresh(l) }
        func sort(_ l: Int, using neighbours: [[Int]]) {
            let keys: [Int: Double] = Dictionary(uniqueKeysWithValues: rows[l].map { node in
                let list = neighbours[node]
                return (node, list.isEmpty ? place[node] : list.reduce(0) { $0 + place[$1] } / Double(list.count))
            })
            rows[l].sort { a, b in
                let ka = keys[a] ?? 0, kb = keys[b] ?? 0
                return ka != kb ? ka < kb : a < b
            }
            refresh(l)
        }
        for _ in 0..<sweeps {
            if rows.count > 1 { for l in 1..<rows.count { sort(l, using: above) } }
            if rows.count > 1 { for l in stride(from: rows.count - 2, through: 0, by: -1) { sort(l, using: below) } }
        }
    }
}
