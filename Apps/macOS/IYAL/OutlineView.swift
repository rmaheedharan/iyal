// FR-DOC-006: the Outline button in the toolbar. It opens a list of the headings of the open file; choosing one moves
// the caret there and puts the keyboard focus in the editor. Read only: nothing is written to the document.
import SwiftUI

struct OutlineButton: View {
    let model: WorkspaceModel
    let controller: OutlineController
    @State private var isShown = false

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Label("Outline", systemImage: "list.bullet.indent")
        }
        .help("Show the headings of this document (\u{2325}\u{2318}O)")
        .keyboardShortcut("o", modifiers: [.command, .option])
        .disabled(!model.selectionIsMarkdown || model.selection == nil)
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            OutlineList(text: model.text) { item in
                isShown = false
                controller.reveal?(item.location)
            }
        }
    }
}

/// The headings, indented by level. Return or a click on a row goes to it. The headings are read in a background task
/// once per text version (OUTLINE-F2), so typing in a big file does not scan it again on every redraw.
struct OutlineList: View {
    let text: String
    let onChoose: (OutlineItem) -> Void
    @State private var found: [OutlineItem]?

    var body: some View {
        let items = found ?? []
        Group {
            if found == nil {
                Text("Checking\u{2026}")
                    .foregroundStyle(.secondary)
                    .padding(16)
            } else if items.isEmpty {
                Text("No headings in this document.")
                    .foregroundStyle(.secondary)
                    .padding(16)
            } else {
                let top = items.map(\.level).min() ?? 1
                List(items) { item in
                    Button { onChoose(item) } label: {
                        Text(item.displayTitle)
                            .fontWeight(item.level == top ? .semibold : .regular)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.leading, CGFloat(item.level - top) * 14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.displayTitle), heading level \(item.level)")
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 320, height: min(CGFloat(max(items.count, 1)) * 26 + 16, 420))
        .task(id: text) {
            let snapshot = text
            let result = await Task.detached(priority: .userInitiated) { DocumentOutline.items(in: snapshot) }.value
            if !Task.isCancelled { found = result }
        }
    }
}
