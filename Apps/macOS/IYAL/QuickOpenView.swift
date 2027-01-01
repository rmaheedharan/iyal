// Quick Open sheet (File > Open Quickly..., Cmd+P): type part of a file name, Return opens the first match.
// Opening goes through `WorkspaceModel.select`, so unsaved-edit questions work as for a click in the sidebar.
import SwiftUI

struct QuickOpenView: View {
    @Bindable var model: WorkspaceModel
    @State private var query = ""
    @State private var chosen: WorkspaceFile.ID?
    @FocusState private var fieldFocused: Bool

    private var matches: [QuickOpenMatcher.Match] { QuickOpenMatcher.rank(model.files, query: query, pinned: model.pinned.paths, recent: recentPaths) }

    /// The recently opened files of this folder, newest first (QOPEN-2). Kept in the app's own storage, not in the folder.
    private var recentPaths: [String] {
        guard let root = model.root, let list = RecentFilesStore.shared?.recent(for: root) else { return [] }
        return list.present(existing: Set(model.files.map(\.relativePath)))
    }

    /// Pins whose file is not there, shown only while nothing is typed.
    private var missing: [String] { query.trimmingCharacters(in: .whitespaces).isEmpty ? model.missingPins : [] }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Open file by name", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .padding(12)
                .onSubmit {
                    if let id = chosen, missingPath(for: id) != nil { return }   // a missing pin opens nothing
                    open(chosen.flatMap { id in matches.first { $0.file.id == id }?.file } ?? matches.first?.file)
                }
                // PIN-F3, QUICKOPEN-KEY-1: Delete (or Command-Delete) removes the chosen missing pin, the keyboard way of the
                // Remove Pin button. Missing pins show only while the field is empty, so Delete has no text to remove.
                .onKeyPress(keys: [.delete, .deleteForward], phases: .down) { press in
                    guard let id = chosen, let path = missingPath(for: id), query.isEmpty || press.modifiers.contains(.command) else { return .ignored }
                    removeMissing(path, id: id)
                    return .handled
                }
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
                        .tag(Self.missingID(path))
                        .accessibilityElement(children: .contain)
                        .help("Remove this pin (select it and press Command-Delete)")
                    }
                }
            }
        }
        .frame(width: 460, height: 360)
        .onAppear {
            fieldFocused = true
            if let root = model.root, let open = model.selection { RecentFilesStore.shared?.noteOpened(open.relativePath, in: root) }
        }
        .onChange(of: query) { _, _ in chosen = matches.first?.file.id }
        .onExitCommand { model.quickOpenShown = false }
    }

    /// The id of a missing-pin row in the list selection: a made-up address that no file can have.
    nonisolated static func missingID(_ path: String) -> URL {
        URL(string: "iyal-missing-pin://pin/" + (path.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "x"))
            ?? URL(fileURLWithPath: "/iyal-missing-pin")
    }

    private func missingPath(for id: URL) -> String? { missing.first { Self.missingID($0) == id } }

    /// Removes a missing pin and moves the choice to the next row, so the keyboard keeps working.
    private func removeMissing(_ path: String, id: URL) {
        let rows = rowIDs()
        let at = rows.firstIndex(of: id) ?? 0
        model.removePin(path)
        let after = rowIDs()
        chosen = QuickOpenMatcher.choiceAfterRemoval(removedAt: at, newCount: after.count).map { after[$0] }
    }

    /// The rows in the order they show: files, then missing pins.
    private func rowIDs() -> [URL] {
        QuickOpenMatcher.rows(matches: matches, missing: missing).map { row in
            switch row {
            case .file(let file): file.id
            case .missingPin(let path): Self.missingID(path)
            }
        }
    }

    private func move(_ step: Int) {
        let list = rowIDs()
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0 == chosen } ?? (step > 0 ? -1 : list.count)
        chosen = list[min(max(i + step, 0), list.count - 1)]
    }

    private func open(_ file: WorkspaceFile?) {
        model.quickOpenShown = false
        if let file {
            model.select(file)
            if let root = model.root, model.selection == file { RecentFilesStore.shared?.noteOpened(file.relativePath, in: root) }
        }
    }
}
