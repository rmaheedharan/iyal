// DIAG-EDITOR-1 (UXC-DIAG-01 CORE-D2): the visual editor of one Mermaid flowchart. The state and every rule are in
// `FlowchartEditorModel` (tested on Linux); this file only shows it. Positions come from `FlowchartLayout` and are
// never saved. The text changes only when the user presses Done, and then only through the typed edits.
import MarkdownParser
import SwiftUI

@MainActor
@Observable
final class FlowchartEditorSession {
    var editor: FlowchartEditorModel
    /// A plain-words message for the last refused action.
    var problem: String?
    var showsSource = false
    /// The text in the label field of the inspector.
    var labelDraft = ""
    var idDraft = ""

    init(editor: FlowchartEditorModel) {
        self.editor = editor
        syncDrafts()
    }

    func syncDrafts() {
        switch editor.selection {
        case .node(let id)?:
            labelDraft = editor.model.nodes.first { $0.id == id }?.text ?? ""
            idDraft = id
        case .edge(let index)?:
            labelDraft = editor.model.edges.indices.contains(index) ? (editor.model.edges[index].link.label ?? "") : ""
            idDraft = ""
        case nil:
            labelDraft = ""
            idDraft = ""
        }
    }

    func perform(_ action: (inout FlowchartEditorModel) throws -> Void) {
        do {
            try action(&editor)
            problem = nil
        } catch let error as FlowchartEditError {
            problem = Self.words(error)
        } catch {
            problem = "That change could not be made."
        }
        syncDrafts()
    }

    static func words(_ error: FlowchartEditError) -> String {
        switch error {
        case .invalidId: return "A name can use letters, digits and _, and it starts with a letter or _."
        case .nameClash(let id): return "There is already a node named \(id)."
        case .noSuchNode: return "Select a node first."
        case .noSuchEdge: return "That arrow is not there any more."
        case .invalidText: return "That text can\u{2019}t be used in a diagram."
        case .tooManyNodes: return "The diagram has too many nodes."
        case .tooManyEdges: return "The diagram has too many arrows."
        }
    }
}

struct FlowchartEditorView: View {
    @State private var session: FlowchartEditorSession
    let onDone: (String) -> Void
    let onCancel: () -> Void

    init(editor: FlowchartEditorModel, onDone: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        _session = State(initialValue: FlowchartEditorSession(editor: editor))
        self.onDone = onDone
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    FlowchartCanvasView(session: session)
                    if let problem = session.problem {
                        Text(problem).font(.callout).foregroundStyle(.red).padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel("Problem: \(problem)")
                    }
                    if session.showsSource {
                        Divider()
                        ScrollView {
                            Text(session.editor.sourceText)
                                .font(.system(.body, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 140)
                        .accessibilityLabel("Mermaid source")
                    }
                }
                Divider()
                FlowchartInspector(session: session).frame(width: 240)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Diagram editor")
    }

    private static let directions: [(title: String, direction: FlowDirection)] = [
        (title: "Top to Bottom", direction: FlowDirection.TD), (title: "Left to Right", direction: FlowDirection.LR),
        (title: "Bottom to Top", direction: FlowDirection.BT), (title: "Right to Left", direction: FlowDirection.RL),
    ]

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button("Add Node") { session.perform { _ = try $0.addNode() } }
                .keyboardShortcut("n", modifiers: [.option, .command])
            Button("Add Connected Node") { session.perform { _ = try $0.addConnectedNode() } }
                .disabled(session.editor.selection == nil)
            Button("Delete") { session.perform { try $0.deleteSelection() } }
                .disabled(!session.editor.canDeleteSelection)
            Menu("Direction") {
                ForEach(Self.directions, id: \.title) { item in
                    Button(item.title) { session.perform { try $0.setDirection(item.direction) } }
                }
            }
            .fixedSize()
            Divider().frame(height: 16)
            Button("Undo") { session.perform { $0.undo() } }.disabled(!session.editor.canUndo)
            Button("Redo") { session.perform { $0.redo() } }.disabled(!session.editor.canRedo)
            Toggle("Show Source", isOn: $session.showsSource)
                .toggleStyle(.button)
                .keyboardShortcut("u", modifiers: [.option, .command])
            Spacer()
            Button("Cancel", role: .cancel) { onCancel() }
            Button("Done") { onDone(session.editor.doneText()) }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
        }
        .padding(8)
    }
}

/// The inspector: the label, the name and the shape of the selected node, or the label of the selected arrow.
struct FlowchartInspector: View {
    @Bindable var session: FlowchartEditorSession

    var body: some View {
        Form {
            switch session.editor.selection {
            case .node(let id)?:
                TextField("Label", text: $session.labelDraft)
                    .onSubmit { session.perform { try $0.setLabel(session.labelDraft) } }
                TextField("Name", text: $session.idDraft)
                    .onSubmit { session.perform { try $0.renameSelected(to: session.idDraft) } }
                Picker("Shape", selection: Binding(
                    get: { session.editor.model.nodes.first { $0.id == id }?.shape ?? .rectangle },
                    set: { shape in session.perform { try $0.setShape(shape) } })) {
                    Text("Rectangle").tag(FlowShape.rectangle)
                    Text("Rounded").tag(FlowShape.rounded)
                    Text("Stadium").tag(FlowShape.stadium)
                    Text("Diamond").tag(FlowShape.diamond)
                    Text("Circle").tag(FlowShape.circle)
                }
            case .edge?:
                TextField("Arrow label", text: $session.labelDraft)
                    .onSubmit { session.perform { try $0.setLabel(session.labelDraft) } }
            case nil:
                Text("Select a node or an arrow to change it.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// The picture: nodes at the places `FlowchartLayout` gives, arrows between their centres.
struct FlowchartCanvasView: View {
    let session: FlowchartEditorSession

    var body: some View {
        let layout = FlowchartLayout.layout(session.editor.model)
        // The lines are worked out here, so the drawing closure holds only plain values.
        let lines: [(start: CGPoint, end: CGPoint, selected: Bool, dotted: Bool)] = session.editor.model.edges.enumerated().compactMap { index, edge in
            guard let a = layout.box(for: edge.from), let b = layout.box(for: edge.to) else { return nil }
            return (CGPoint(x: a.centerX, y: a.centerY), CGPoint(x: b.centerX, y: b.centerY),
                    session.editor.selection == .edge(index), edge.link.style == .dotted)
        }
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for line in lines {
                        var path = Path()
                        path.move(to: line.start)
                        path.addLine(to: line.end)
                        context.stroke(path, with: .color(line.selected ? .accentColor : .secondary),
                                       style: StrokeStyle(lineWidth: line.selected ? 3 : 1.5, dash: line.dotted ? [4, 4] : []))
                    }
                }
                .frame(width: layout.width, height: layout.height)
                .allowsHitTesting(false)
                ForEach(Array(session.editor.model.edges.enumerated()), id: \.offset) { index, edge in
                    if let point = layout.labelPoints[index] {
                        Text(edge.link.label ?? "")
                            .font(.caption)
                            .padding(2)
                            .background(.background)
                            .position(x: point.x, y: point.y)
                            .onTapGesture { select(.edge(index)) }
                    } else if let a = layout.box(for: edge.from), let b = layout.box(for: edge.to) {
                        // An arrow with no label gets a small round handle in the middle so it can be selected.
                        Circle().fill(session.editor.selection == .edge(index) ? Color.accentColor : Color.secondary.opacity(0.4))
                            .frame(width: 10, height: 10)
                            .position(x: (a.centerX + b.centerX) / 2, y: (a.centerY + b.centerY) / 2)
                            .onTapGesture { select(.edge(index)) }
                            .accessibilityLabel("Arrow from \(edge.from) to \(edge.to)")
                            .accessibilityAddTraits(.isButton)
                    }
                }
                ForEach(session.editor.model.nodes, id: \.id) { node in
                    if let box = layout.box(for: node.id) {
                        let selected = session.editor.selection == .node(node.id)
                        Text(node.text)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(4)
                            .frame(width: box.width, height: box.height)
                            .background(FlowchartNodeShape(shape: node.shape).fill(Color(nsColor: .controlBackgroundColor)))
                            .overlay(FlowchartNodeShape(shape: node.shape)
                                .stroke(selected ? Color.accentColor : Color.secondary, lineWidth: selected ? 3 : 1))
                            .position(x: box.centerX, y: box.centerY)
                            .onTapGesture { select(.node(node.id)) }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(node.text), node")
                            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
            .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func select(_ selection: FlowchartEditorModel.Selection) {
        session.editor.select(selection)
        session.syncDrafts()
    }
}

/// The outline of a node. The shapes of the supported list (UXC-DIAG-01 N02) and a plain box for the rest.
struct FlowchartNodeShape: Shape {
    let shape: FlowShape

    func path(in rect: CGRect) -> Path {
        switch shape {
        case .rounded: return RoundedRectangle(cornerRadius: 10).path(in: rect)
        case .stadium: return Capsule().path(in: rect)
        case .circle: return Ellipse().path(in: rect)
        case .diamond:
            var path = Path()
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.closeSubpath()
            return path
        case .hexagon:
            var path = Path()
            let inset = rect.width * 0.15
            path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            path.closeSubpath()
            return path
        case .rectangle, .subroutine, .cylinder:
            return Rectangle().path(in: rect)
        }
    }
}
