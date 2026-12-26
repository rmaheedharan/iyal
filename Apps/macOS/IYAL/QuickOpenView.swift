// Quick Open sheet (File > Open Quickly..., Cmd+P): type part of a file name, Return opens the first match.
// Opening goes through `WorkspaceModel.select`, so unsaved-edit questions work as for a click in the sidebar.
import SwiftUI

struct QuickOpenView: View {
    @Bindable var model: WorkspaceModel
    @State private var query = ""
    @State private var chosen: WorkspaceFile.ID?
    @FocusState private var fieldFocused: Bool

    private var matches: [QuickOpenMatcher.Match] { QuickOpenMatcher.rank(model.files, query: query) }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Open file by name", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .padding(12)
                .onSubmit { open(chosen.flatMap { id in matches.first { $0.file.id == id }?.file } ?? matches.first?.file) }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .accessibilityLabel("Open file by name")
            Divider()
            if matches.isEmpty {
                Text("No matching files").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                List(matches, id: \.file.id, selection: $chosen) { m in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.file.url.lastPathComponent)
                        if m.file.relativePath != m.file.url.lastPathComponent {
                            Text(m.file.relativePath).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { open(m.file) }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(width: 460, height: 360)
        .onAppear { fieldFocused = true }
        .onChange(of: query) { _, _ in chosen = matches.first?.file.id }
        .onExitCommand { model.quickOpenShown = false }
    }

    private func move(_ step: Int) {
        let list = matches
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.file.id == chosen } ?? (step > 0 ? -1 : list.count)
        chosen = list[min(max(i + step, 0), list.count - 1)].file.id
    }

    private func open(_ file: WorkspaceFile?) {
        model.quickOpenShown = false
        if let file { model.select(file) }
    }
}
