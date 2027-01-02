// Find in Workspace sheet (Edit > Find in Workspace..., Shift+Cmd+F): type text, see every place it occurs in the
// workspace's Markdown files, choose one to open the file with the caret on the match. Read only (AC-IO-001).
// Opening goes through `WorkspaceModel.select`, so unsaved-edit questions work as for a click in the sidebar.
import SwiftUI

/// Hands the folder chosen in the sidebar ("Find in Folder...") to the sheet. The sheet takes it once when it opens, so
/// Edit > Find in Workspace always searches everything (FINDWS-3). Nothing is saved.
@MainActor enum FindScope {
    private static var pendingFolder: String?

    static func open(folder: String, in model: WorkspaceModel) {
        pendingFolder = folder
        model.findInWorkspaceShown = true
    }

    static func take() -> String? {
        defer { pendingFolder = nil }
        return pendingFolder
    }

    /// "Notes/Ideas" for the sheet's prompt.
    static func title(_ folder: String) -> String { folder.split(separator: "/").joined(separator: "/") }
}

struct FindInWorkspaceView: View {
    @Bindable var model: WorkspaceModel
    /// Moves the editor's caret to a UTF-16 offset of the open document.
    /// `afterLoad`: the file was not the open one, so the editor first loads its text, then the caret moves (FINDWS-F4).
    let reveal: (_ offset: Int, _ afterLoad: Bool) -> Void
    @State private var query = ""
    @State private var outcome = SearchOutcome()
    @State private var searching = false
    @State private var options = SearchOptions()
    /// The folder to search in, relative to the workspace root; nil searches the whole workspace.
    @State private var scope: String? = FindScope.take()
    @State private var chosen: SearchHit.ID?
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField(scope.map { "Find in \(FindScope.title($0))" } ?? "Find in workspace", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .padding(12)
                .onSubmit { open(chosen.flatMap { id in outcome.hits.first { $0.id == id } } ?? outcome.hits.first) }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .accessibilityLabel("Find in workspace")
            HStack(spacing: 16) {
                Toggle("Match Case", isOn: $options.matchCase)
                Toggle("Whole Word", isOn: $options.wholeWord)
                Spacer()
                if scope != nil {
                    Button("Search Whole Workspace") { scope = nil }.buttonStyle(.link).controlSize(.small)
                }
            }
            .toggleStyle(.checkbox).controlSize(.small)
            .padding(.horizontal, 12).padding(.bottom, 8)
            Divider()
            content
            Divider()
            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .accessibilityLabel(status)
        }
        .frame(width: 600, height: 440)
        .onAppear { fieldFocused = true }
        .onChange(of: query) { _, _ in restartSearch() }
        .onChange(of: options) { _, _ in restartSearch() }
        .onChange(of: scope) { _, _ in restartSearch() }
        .onDisappear { searchTask?.cancel() }
        .onExitCommand { model.findInWorkspaceShown = false }
    }

    @ViewBuilder private var content: some View {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("Type to search the Markdown files of this workspace").foregroundStyle(.secondary).frame(maxHeight: .infinity)
        } else if outcome.hits.isEmpty {
            Text(searching ? "Searching\u{2026}" : "No matches").foregroundStyle(.secondary).frame(maxHeight: .infinity)
        } else {
            List(selection: $chosen) {
                ForEach(outcome.groups, id: \.file) { group in
                    Section("\(group.file.relativePath), \(group.hits.count)") {
                        ForEach(group.hits) { hit in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Self.highlighted(hit)).lineLimit(1).truncationMode(.tail)
                                Text("Line \(hit.line)").font(.caption).foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { open(hit) }
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(hit.snippet), \(hit.file.relativePath), line \(hit.line)")
                        }
                    }
                }
            }
        }
    }

    private var status: String {
        if searching { return "Searching\u{2026}" }
        guard !outcome.hits.isEmpty else { return outcome.skippedFiles > 0 ? skipped : "" }
        let n = outcome.hits.count, f = outcome.fileCount
        var s = "\(n)\(outcome.truncated ? "+" : "") match\(n == 1 ? "" : "es") in \(f) file\(f == 1 ? "" : "s")"
        if outcome.truncated { s += ". Type more to narrow the search." }
        if outcome.skippedFiles > 0 { s += " " + skipped }
        return s
    }

    private var skipped: String {
        "\(outcome.skippedFiles) file\(outcome.skippedFiles == 1 ? "" : "s") could not be searched."
    }

    static func highlighted(_ hit: SearchHit) -> AttributedString {
        var s = AttributedString(hit.snippet)
        let ns = hit.snippet as NSString
        if hit.snippetMatch.location >= 0, NSMaxRange(hit.snippetMatch) <= ns.length,
           let r = Range(hit.snippetMatch, in: hit.snippet), let a = Range(r, in: s) {
            s[a].font = .body.bold()
            s[a].backgroundColor = Color.yellow.opacity(0.35)
        }
        return s
    }

    /// Searches after a short pause in typing; the newest query wins and the older search is cancelled.
    private func restartSearch() {
        searchTask?.cancel()
        let needle = query
        let options = options
        let files = WorkspaceSearch.scoped(model.files, toFolder: scope)
        let openFile = model.selection, openText = model.text  // unsaved typing counts
        guard !needle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            outcome = SearchOutcome(); searching = false; chosen = nil
            return
        }
        searching = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            // A detached task does not inherit cancellation: pass it on, so an old search stops reading files (FINDWS-F1).
            let work = Task.detached(priority: .userInitiated) {
                WorkspaceSearch.search(files, query: needle, options: options, live: { $0 == openFile ? openText : nil })
            }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            outcome = result
            chosen = result.hits.first?.id
            searching = false
        }
    }

    private func move(_ step: Int) {
        let list = outcome.hits
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == chosen } ?? (step > 0 ? -1 : list.count)
        chosen = list[min(max(i + step, 0), list.count - 1)].id
    }

    private func open(_ hit: SearchHit?) {
        guard let hit else { return }
        model.findInWorkspaceShown = false
        let wasOpen = model.selection == hit.file
        model.select(hit.file)
        // If the file did not open (a question was asked), stay put. A newly opened file: the caret moves when the editor
        // has loaded its text, not after a guessed delay (FINDWS-F4).
        guard model.selection == hit.file else { return }
        reveal(hit.location, !wasOpen)
    }
}
