// Quick Open sheet (File > Open Quickly..., Cmd+P): type part of a file name, Return opens the first match.
// Opening goes through `WorkspaceModel.select`, so unsaved-edit questions work as for a click in the sidebar.
import SwiftUI

struct QuickOpenView: View {
    @Bindable var model: WorkspaceModel
    @State private var query = ""
    @State private var chosen: WorkspaceFile.ID?
    @FocusState private var fieldFocused: Bool

    private var matches: [QuickOpenMatcher.Match] { QuickOpenMatcher.rank(model.files, query: query, pinned: model.pinned.paths) }

    /// Pins whose file is not there, shown only while nothing is typed.
    private var missing: [String] { query.trimmingCharacters(in: .whitespaces).isEmpty ? model.missingPins : [] }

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
            if matches.isEmpty && missing.isEmpty {
                Text("No matching files").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                List(selection: $chosen) {
                    ForEach(matches, id: \.file.id) { m in
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.file.url.lastPathComponent)
                                if m.file.relativePath != m.file.url.lastPathComponent {
                                    Text(m.file.relativePath).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if model.pinned.contains(m.file.relativePath) {
                                Image(systemName: "pin.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                        }
                        .tag(m.file.id)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(m.file) }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(model.pinned.contains(m.file.relativePath) ? "\(m.file.url.lastPathComponent), pinned" : m.file.url.lastPathComponent)
                    }
                    // AC-WORK-017: a pin whose file is gone is shown as missing and can be removed; it changes no file.
                    ForEach(missing, id: \.self) { path in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text((path as NSString).lastPathComponent).foregroundStyle(.secondary)
                                Text("Missing: \(path)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Button("Remove Pin") { model.removePin(path) }
                                .accessibilityLabel("Remove pin for \((path as NSString).lastPathComponent)")
                        }
                        .accessibilityElement(children: .contain)
                    }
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
