// FR-DIAG-001, AC-DIAG-002, AC-DIAG-007 (MMD-2): typed edits on a `FlowchartModel`.
//
// Each edit is one value (`FlowchartEdit`). `FlowchartEditor.apply` checks it first and refuses it with a clear
// error when it is not safe (a name that is already used, a node that does not exist, a limit that would be passed).
// A refused edit changes nothing. A good edit changes only the statements it touches (they are marked dirty, so the
// `preserving` writer leaves every other line byte for byte as it was), and returns a report with the words for the
// user and an exact undo (the model as it was before). Ids of nodes that are not renamed never change.
// Lines the model does not understand (`subgraph`, `style`, ...) are never edited.

import Foundation

public enum FlowchartEdit: Sendable, Equatable {
    case addNode(id: String, text: String?, shape: FlowShape)
    case renameNode(id: String, to: String)
    case setNodeText(id: String, text: String?)
    case changeShape(id: String, shape: FlowShape)
    case connect(from: String, to: String, link: FlowLink)
    /// `index` counts edges in source order (`model.edges`).
    case labelEdge(index: Int, label: String?)
    /// DIAG-N05: Arrow, Line, Dotted arrow, Thick arrow. `index` counts edges in source order.
    case styleEdge(index: Int, style: FlowLineStyle, head: FlowArrowHead)
    case deleteNode(id: String)
    /// DIAG-N09: copies the nodes (text and shape) and the edges that run between them, with new ids made by `freshId`.
    case duplicate(ids: [String])
    case setDirection(FlowDirection)
}

public enum FlowchartEditError: Error, Sendable, Equatable {
    case invalidId(String)
    case nameClash(String)
    case noSuchNode(String)
    case noSuchEdge(Int)
    case invalidText
    case tooManyNodes
    case tooManyEdges
}

public struct FlowchartEditReport: Sendable, Equatable {
    /// What the edit did, in plain words.
    public let summary: String
    /// True when nothing changed (for example the shape was the same).
    public let changedNothing: Bool
    /// Lines that were not understood and still mention a deleted or renamed node; the user should look at them.
    public let lineNumbersToCheck: [Int]
    /// The model before the edit. `undo(_:)` puts it back exactly.
    public let before: FlowchartModel
    /// The ids the edit made (`duplicate`), in the order of the nodes that were copied.
    public var createdIds: [String] = []

    public func undo(_ model: inout FlowchartModel) { model = before }
}

public enum FlowchartEditor {
    public static let maxTextCharacters = 1000

    public static func isValidId(_ id: String) -> Bool {
        guard let first = id.utf8.first, !FlowchartParser.reserved.contains(id.lowercased()), id.utf8.count <= 100 else { return false }
        guard (first >= 0x41 && first <= 0x5A) || (first >= 0x61 && first <= 0x7A) || first == 0x5F else { return false }
        return id.utf8.allSatisfy { ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x5F }
    }

    static func validText(_ t: String?) -> Bool {
        guard let t else { return true }
        // No control character (this includes tab, NUL, vertical tab, form feed and U+0085) and no line or paragraph separator
        // (U+2028, U+2029): a reader could take any of them as a line break and turn one statement into two.
        return t.count <= maxTextCharacters && !t.unicodeScalars.contains {
            switch $0.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }

    @discardableResult
    public static func apply(_ edit: FlowchartEdit, to model: inout FlowchartModel) throws -> FlowchartEditReport {
        let before = model
        var work = model
        var summary = ""
        var check: [Int] = []
        var created: [String] = []
        switch edit {
        case let .addNode(id, text, shape):
            guard isValidId(id) else { throw FlowchartEditError.invalidId(id) }
            guard validText(text) else { throw FlowchartEditError.invalidText }
            guard !work.nodes.contains(where: { $0.id == id }) else { throw FlowchartEditError.nameClash(id) }
            guard work.nodes.count < FlowchartParser.maxNodes else { throw FlowchartEditError.tooManyNodes }
            append(FlowNodeRef(id: id, label: text, shape: shape), steps: [], to: &work)
            summary = "Added the node \(id)."
        case let .renameNode(id, to):
            guard work.nodes.contains(where: { $0.id == id }) else { throw FlowchartEditError.noSuchNode(id) }
            guard isValidId(to) else { throw FlowchartEditError.invalidId(to) }
            if to == id { return FlowchartEditReport(summary: "The node already has the id \(id).", changedNothing: true, lineNumbersToCheck: [], before: before) }
            guard !work.nodes.contains(where: { $0.id == to }) else { throw FlowchartEditError.nameClash(to) }
            mapRefs(&work) { ref in
                guard ref.id == id else { return false }
                ref.id = to
                return true
            }
            check = unsupportedLines(mentioning: id, in: work)
            summary = "Renamed the node \(id) to \(to)."
        case let .setNodeText(id, text):
            guard work.nodes.contains(where: { $0.id == id }) else { throw FlowchartEditError.noSuchNode(id) }
            guard validText(text) else { throw FlowchartEditError.invalidText }
            try changeDefinition(of: id, in: &work) { ref in ref.label = text }
            summary = text == nil ? "Showed the id as the text of \(id)." : "Changed the text of \(id)."
        case let .changeShape(id, shape):
            guard let node = work.nodes.first(where: { $0.id == id }) else { throw FlowchartEditError.noSuchNode(id) }
            if node.shape == shape, work.statements.contains(where: { holds($0, id, shaped: true) }) {
                return FlowchartEditReport(summary: "\(id) already has this shape.", changedNothing: true, lineNumbersToCheck: [], before: before)
            }
            try changeDefinition(of: id, in: &work) { ref in ref.shape = shape }
            summary = "Changed the shape of \(id)."
        case let .connect(from, to, link):
            guard work.nodes.contains(where: { $0.id == from }) else { throw FlowchartEditError.noSuchNode(from) }
            guard work.nodes.contains(where: { $0.id == to }) else { throw FlowchartEditError.noSuchNode(to) }
            guard validText(link.label) else { throw FlowchartEditError.invalidText }
            guard work.edges.count < FlowchartParser.maxEdges else { throw FlowchartEditError.tooManyEdges }
            append(FlowNodeRef(id: from), steps: [FlowStep(link: link, node: FlowNodeRef(id: to))], to: &work)
            summary = "Connected \(from) to \(to)."
        case let .labelEdge(index, label):
            guard validText(label) else { throw FlowchartEditError.invalidText }
            guard index >= 0, index < work.edges.count else { throw FlowchartEditError.noSuchEdge(index) }
            var seen = 0
            outer: for i in work.statements.indices {
                guard case .chain(let first, var steps) = work.statements[i].kind else { continue }
                for j in steps.indices {
                    if seen == index {
                        steps[j].link.label = label
                        work.statements[i].kind = .chain(first: first, steps: steps)
                        work.statements[i].isDirty = true
                        break outer
                    }
                    seen += 1
                }
            }
            summary = label == nil ? "Removed the label of edge \(index + 1)." : "Labelled edge \(index + 1)."
        case let .styleEdge(index, style, head):
            guard index >= 0, index < work.edges.count else { throw FlowchartEditError.noSuchEdge(index) }
            if work.edges[index].link.style == style, work.edges[index].link.head == head {
                return FlowchartEditReport(summary: "Edge \(index + 1) already has this line.", changedNothing: true, lineNumbersToCheck: [], before: before)
            }
            var seen = 0
            outer: for i in work.statements.indices {
                guard case .chain(let first, var steps) = work.statements[i].kind else { continue }
                for j in steps.indices {
                    if seen == index {
                        steps[j].link.style = style
                        steps[j].link.head = head
                        work.statements[i].kind = .chain(first: first, steps: steps)
                        work.statements[i].isDirty = true
                        break outer
                    }
                    seen += 1
                }
            }
            summary = "Changed the line of edge \(index + 1)."
        case let .deleteNode(id):
            guard work.nodes.contains(where: { $0.id == id }) else { throw FlowchartEditError.noSuchNode(id) }
            check = unsupportedLines(mentioning: id, in: work)
            let removedEdges = work.edges.filter { $0.from == id || $0.to == id }.count
            delete(id, from: &work)
            summary = removedEdges == 0 ? "Deleted the node \(id)." : "Deleted the node \(id) and \(removedEdges) edge\(removedEdges == 1 ? "" : "s")."
        case let .duplicate(ids):
            let wanted = Set(ids)
            for id in wanted where !work.nodes.contains(where: { $0.id == id }) { throw FlowchartEditError.noSuchNode(id) }
            let chosen = work.nodes.filter { wanted.contains($0.id) }   // source order, each once
            guard !chosen.isEmpty else { return FlowchartEditReport(summary: "Nothing to copy.", changedNothing: true, lineNumbersToCheck: [], before: before) }
            guard work.nodes.count + chosen.count <= FlowchartParser.maxNodes else { throw FlowchartEditError.tooManyNodes }
            let inner = work.edges.filter { wanted.contains($0.from) && wanted.contains($0.to) }
            guard work.edges.count + inner.count <= FlowchartParser.maxEdges else { throw FlowchartEditError.tooManyEdges }
            var made: [String: String] = [:]
            var staged = work
            for node in chosen {
                guard let id = freshId(in: staged) else { throw FlowchartEditError.tooManyNodes }
                made[node.id] = id
                append(FlowNodeRef(id: id, label: node.label, shape: node.shape), steps: [], to: &staged)
                staged.rebuild()
            }
            for edge in inner {
                append(FlowNodeRef(id: made[edge.from]!), steps: [FlowStep(link: edge.link, node: FlowNodeRef(id: made[edge.to]!))], to: &staged)
            }
            work = staged
            created = chosen.compactMap { made[$0.id] }
            summary = "Copied \(chosen.count) node\(chosen.count == 1 ? "" : "s") and \(inner.count) edge\(inner.count == 1 ? "" : "s")."
        case let .setDirection(direction):
            if work.direction == direction { return FlowchartEditReport(summary: "The direction is already \(direction.rawValue).", changedNothing: true, lineNumbersToCheck: [], before: before) }
            work.direction = direction
            for i in work.statements.indices { if case .header = work.statements[i].kind { work.statements[i].isDirty = true; work.statements[i].kind = .header(direction) } }
            summary = "Changed the direction to \(direction.rawValue)."
        }
        work.rebuild()
        model = work
        var report = FlowchartEditReport(summary: summary, changedNothing: false, lineNumbersToCheck: check, before: before)
        report.createdIds = created
        return report
    }

    /// DIAG-N06: a new id for a new node: A, B, C ... Z, then A1, B1 ... It is never one that is used (in any case), never
    /// a word Mermaid keeps, and never a word that a line the editor does not understand mentions (`style`, `click`).
    /// Nil only when more than a thousand names are taken.
    public static func freshId(in model: FlowchartModel) -> String? {
        let used = Set(model.nodes.map { $0.id.lowercased() })
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for round in 0..<40 {
            for letter in letters {
                let id = round == 0 ? String(letter) : "\(letter)\(round)"
                guard isValidId(id), !used.contains(id.lowercased()) else { continue }
                if unsupportedLines(mentioning: id, in: model).isEmpty { return id }
            }
        }
        return nil
    }

    // MARK: helpers

    private static func holds(_ s: FlowStatement, _ id: String, shaped: Bool) -> Bool {
        guard case .chain(let first, let steps) = s.kind else { return false }
        return ([first] + steps.map(\.node)).contains { $0.id == id && (!shaped || $0.shape != nil) }
    }

    /// Adds a statement at the end. The old last line gets a line ending if it had none.
    private static func append(_ first: FlowNodeRef, steps: [FlowStep], to model: inout FlowchartModel) {
        var ending = "\n"
        if let last = model.statements.indices.last {
            let old = model.statements[last].ending
            if old.isEmpty {
                model.statements[last].ending = model.statements.contains { $0.ending == "\r\n" } && !model.statements.contains { $0.ending == "\n" } ? "\r\n" : "\n"
                ending = ""
            } else { ending = old }
        }
        let indent = model.statements.first(where: { if case .chain = $0.kind { return true } else { return false } })?.indent ?? "    "
        model.statements.append(FlowStatement(kind: .chain(first: first, steps: steps), source: "", indent: indent, ending: ending, isDirty: true))
    }

    /// Applies `change` to every node reference; a changed statement is marked dirty.
    private static func mapRefs(_ model: inout FlowchartModel, _ change: (inout FlowNodeRef) -> Bool) {
        for i in model.statements.indices {
            guard case .chain(var first, var steps) = model.statements[i].kind else { continue }
            var changed = change(&first)
            for j in steps.indices { if change(&steps[j].node) { changed = true } }
            if changed {
                model.statements[i].kind = .chain(first: first, steps: steps)
                model.statements[i].isDirty = true
            }
        }
    }

    /// Changes the place where the node is defined: every reference that has a shape, else its first reference.
    private static func changeDefinition(of id: String, in model: inout FlowchartModel, _ change: (inout FlowNodeRef) -> Void) throws {
        let hasShaped = model.statements.contains { holds($0, id, shaped: true) }
        var done = false
        mapRefs(&model) { ref in
            guard ref.id == id, (hasShaped ? ref.shape != nil : !done) else { return false }
            done = true
            if ref.shape == nil { ref.shape = .rectangle }
            change(&ref)
            return true
        }
    }

    private static func delete(_ id: String, from model: inout FlowchartModel) {
        // Each result entry: the statement, and whether it is a lone reference without a shape (it may be dropped).
        var result: [(statement: FlowStatement, droppable: Bool)] = []
        for s in model.statements {
            guard case .chain(let first, let steps) = s.kind, holds(s, id, shaped: false) else { result.append((s, false)); continue }
            // Split at every use of the node: the parts before and after stay as chains.
            var parts: [(FlowNodeRef, [FlowStep])] = []
            var current: (FlowNodeRef, [FlowStep])? = first.id == id ? nil : (first, [])
            for step in steps {
                if step.node.id == id {
                    if let c = current { parts.append(c) }
                    current = nil
                } else if var c = current {
                    c.1.append(step); current = c
                } else {
                    current = (step.node, [])
                }
            }
            if let c = current { parts.append(c) }
            for (k, part) in parts.enumerated() {
                let st = FlowStatement(kind: .chain(first: part.0, steps: part.1), source: "", indent: s.indent,
                                       ending: k == parts.count - 1 ? s.ending : "\n", isDirty: true)
                result.append((st, part.1.isEmpty && part.0.shape == nil))
            }
        }
        // How often each node is written. A lone reference without a shape goes only while the node is written somewhere
        // else, so a node is never lost; the counts are kept in a dictionary, one pass (no scan per statement).
        var uses: [String: Int] = [:]
        for r in result {
            guard case .chain(let first, let steps) = r.statement.kind else { continue }
            uses[first.id, default: 0] += 1
            for step in steps { uses[step.node.id, default: 0] += 1 }
        }
        var kept: [FlowStatement] = []
        for r in result {
            if r.droppable, case .chain(let first, _) = r.statement.kind, uses[first.id, default: 0] > 1 {
                uses[first.id, default: 0] -= 1
                continue
            }
            kept.append(r.statement)
        }
        // The file keeps its habit about the last line ending: no final newline stays no final newline.
        if let originalLast = model.statements.last, originalLast.ending.isEmpty, !kept.isEmpty { kept[kept.count - 1].ending = "" }
        model.statements = kept
    }

    private static func unsupportedLines(mentioning id: String, in model: FlowchartModel) -> [Int] {
        var lines: [Int] = []
        for (i, s) in model.statements.enumerated() {
            guard case .unsupported = s.kind else { continue }
            if containsWord(s.source, id) { lines.append(i + 1) }
        }
        return lines
    }

    private static func containsWord(_ text: String, _ word: String) -> Bool {
        let t = Array(text.utf8), w = Array(word.utf8)
        guard !w.isEmpty, t.count >= w.count else { return false }
        func idChar(_ b: UInt8) -> Bool { (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) || b == 0x5F }
        var i = 0
        while i + w.count <= t.count {
            if t[i..<i + w.count].elementsEqual(w), i == 0 || !idChar(t[i - 1]), i + w.count == t.count || !idChar(t[i + w.count]) { return true }
            i += 1
        }
        return false
    }
}
