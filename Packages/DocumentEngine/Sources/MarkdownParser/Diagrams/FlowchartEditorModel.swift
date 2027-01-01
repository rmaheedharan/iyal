// DIAG-EDITOR-1 (FR-DIAG-001, FR-DIAG-002, AC-DIAG-001, 002, 005, 006, 007; UXC-DIAG-01 CORE-D2): the state of the
// diagram editor, without any view. The view shows `model` and the selection and calls the actions below.
//
// Rules:
//  - The text of the diagram only changes through `FlowchartEditor.apply` (the reviewed typed edits). Nothing here
//    writes Mermaid text on its own.
//  - Every action is one edit and one undo step. Undo and redo restore the exact earlier model.
//  - Done gives the exact text to write back: the original block, byte for byte, if nothing was changed; otherwise the
//    text written with `FlowchartSerializer.preserving` (lines the user did not touch stay as written, unknown lines too).
//  - Cancel gives nothing: the document is never written.
import Foundation

public struct FlowchartEditorModel: Sendable {
    public enum Selection: Sendable, Equatable {
        case node(String)
        case edge(Int)
    }

    /// The model as edited now.
    public private(set) var model: FlowchartModel
    public private(set) var selection: Selection?
    /// What the last action did, in plain words, for VoiceOver and the status line. nil after undo and redo of nothing.
    public private(set) var lastSummary: String?
    /// Lines that were not understood and still mention a deleted or renamed node (the user should look at them).
    public private(set) var lineNumbersToCheck: [Int] = []

    private let original: String
    private var undoStack: [(model: FlowchartModel, selection: Selection?)] = []
    private var redoStack: [(model: FlowchartModel, selection: Selection?)] = []

    /// Reads a diagram block (the text between the fences). Throws what the parser throws when it is not an editable
    /// flowchart; the view then shows the source instead.
    public init(blockText: String) throws {
        original = blockText
        model = try FlowchartParser.parse(blockText)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    /// True once any edit is in effect (an undone edit does not count).
    public var isChanged: Bool { FlowchartSerializer.preserving(model) != FlowchartSerializer.preserving(startModel) }

    private var startModel: FlowchartModel { undoStack.first?.model ?? model }

    /// The text of the diagram as it would be written now (Show Source).
    public var sourceText: String { isChanged ? FlowchartSerializer.preserving(model) : original }

    /// What Done writes: the same as `sourceText`.
    public func doneText() -> String { sourceText }

    // MARK: Selection

    public mutating func select(_ selection: Selection?) {
        switch selection {
        case .node(let id)?: self.selection = model.nodes.contains { $0.id == id } ? selection : nil
        case .edge(let index)?: self.selection = model.edges.indices.contains(index) ? selection : nil
        case nil: self.selection = nil
        }
    }

    // MARK: Actions (each one edit, one undo step)

    /// A new node. Its id is the first free `N1`, `N2`, ...; its text is "New node". It is selected.
    @discardableResult
    public mutating func addNode(shape: FlowShape = .rectangle) throws -> String {
        let id = freeID()
        try run(.addNode(id: id, text: "New node", shape: shape)) { $0.selection = .node(id) }
        return id
    }

    /// A new node and an arrow from the selected node to it (Tab). Without a selected node it is a plain new node.
    @discardableResult
    public mutating func addConnectedNode() throws -> String {
        guard case .node(let from)? = selection else { return try addNode() }
        let id = freeID()
        var work = model
        let before = (model, selection)
        try FlowchartEditor.apply(.addNode(id: id, text: "New node", shape: .rectangle), to: &work)
        try FlowchartEditor.apply(.connect(from: from, to: id, link: FlowLink()), to: &work)
        commit(work, before: before, summary: "Added the node \(id) after \(from).", check: [])
        selection = .node(id)
        return id
    }

    /// Connects the selected node to `target` (a self loop is allowed; a second edge between the same nodes too).
    public mutating func connectSelected(to target: String, link: FlowLink = FlowLink()) throws {
        guard case .node(let from)? = selection else { throw FlowchartEditError.noSuchNode("") }
        try run(.connect(from: from, to: target, link: link)) { $0.selection = .edge($0.model.edges.count - 1) }
    }

    /// The text of the selected node (or the label of the selected edge). Empty text on an edge removes the label.
    public mutating func setLabel(_ text: String) throws {
        switch selection {
        case .node(let id)?: try run(.setNodeText(id: id, text: text.isEmpty ? nil : text)) { _ in }
        case .edge(let index)?: try run(.labelEdge(index: index, label: text.isEmpty ? nil : text)) { _ in }
        case nil: break
        }
    }

    /// The id of the selected node (rename by typing in the inspector).
    public mutating func renameSelected(to newID: String) throws {
        guard case .node(let id)? = selection else { return }
        try run(.renameNode(id: id, to: newID)) { $0.selection = .node(newID) }
    }

    public mutating func setShape(_ shape: FlowShape) throws {
        guard case .node(let id)? = selection else { return }
        try run(.changeShape(id: id, shape: shape)) { _ in }
    }

    public mutating func setDirection(_ direction: FlowDirection) throws {
        try run(.setDirection(direction)) { _ in }
    }

    /// Deletes the selected node (with its edges). Deleting an edge is not offered by the typed edits yet: the answer
    /// is `canDeleteSelection == false` and the call does nothing.
    public var canDeleteSelection: Bool {
        if case .node? = selection { return true }
        return false
    }

    public mutating func deleteSelection() throws {
        guard case .node(let id)? = selection else { return }
        try run(.deleteNode(id: id)) { $0.selection = nil }
    }

    // MARK: Undo and redo

    public mutating func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append((model, selection))
        model = last.model
        selection = last.selection
        lastSummary = "Undone."
        lineNumbersToCheck = []
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append((model, selection))
        model = next.model
        selection = next.selection
        lastSummary = "Done again."
        lineNumbersToCheck = []
    }

    // MARK: Inside

    private mutating func run(_ edit: FlowchartEdit, then after: (inout FlowchartEditorModel) -> Void) throws {
        var work = model
        let before = (model, selection)
        let report = try FlowchartEditor.apply(edit, to: &work)
        if report.changedNothing { return }
        commit(work, before: before, summary: report.summary, check: report.lineNumbersToCheck)
        after(&self)
    }

    private mutating func commit(_ work: FlowchartModel, before: (FlowchartModel, Selection?), summary: String, check: [Int]) {
        undoStack.append((before.0, before.1))
        redoStack = []
        model = work
        lastSummary = summary
        lineNumbersToCheck = check
        if let selected = selection { select(selected) }  // a selection that no longer exists is dropped
    }

    private func freeID() -> String {
        let used = Set(model.nodes.map(\.id))
        var n = 1
        while used.contains("N\(n)") { n += 1 }
        return "N\(n)"
    }
}
