// FR-WS-007: the Search button in the toolbar (Shift+Cmd+F). A popover with a text field; the matching lines of the
// Markdown files in the folder are listed under their file. Choosing one opens the file and puts the caret there.
// Opening goes through `WorkspaceModel.select`, so the unsaved-edit question works as for a click in the sidebar.
import SwiftUI

struct SearchButton: View {
    let model: WorkspaceModel
    let controller: OutlineController
    @State private var isShown = false

    var body: some View {
        Button {
            isShown.toggle()
        } label: {
            Label("Search", systemImage: "magnifyingglass")
        }
        .help("Search the text of the files in this folder (\u{21E7}\u{2318}F)")
        .keyboardShortcut("f", modifiers: [.command, .shift])
        .disabled(model.root == nil || model.files.isEmpty)
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            WorkspaceSearchPanel(files: model.files, liveText: liveText) { hit in
                isShown = false
                go(to: hit)
            }
        }
    }

    private var liveText: (file: WorkspaceFile, text: String)? {
        guard model.selectionIsMarkdown, let file = model.selection else { return nil }
        return (file: file, text: model.text)
    }

    private func go(to hit: SearchHit) {
        model.select(hit.file)
        // The question for unsaved changes may be showing instead; then the file did not change and we stay put.
        guard model.selection == hit.file else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))   // the editor shows the new text first
            controller.reveal?(hit.location)
        }
    }
}

struct WorkspaceSearchPanel: View {
    let files: [WorkspaceFile]
    let liveText: (file: WorkspaceFile, text: String)?
    let onChoose: (SearchHit) -> Void

    @State private var query = ""
    @State private var result = WorkspaceSearchResult()
    @State private var searching = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search text in this folder", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .padding(12)
                .onSubmit { if let first = result.hits.first { onChoose(first) } }
                .accessibilityLabel("Search text in this folder")
            Divider()
            content
            Divider()
            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(width: 520, height: 400)
        .onAppear { fieldFocused = true }
        .task(id: query) { await run() }
    }

    @ViewBuilder private var content: some View {
        if query.isEmpty {
            Text("Type to search.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if result.hits.isEmpty {
            Text(searching ? "Searching\u{2026}" : "No matches").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                ForEach(groups, id: \.file.id) { group in
                    Section(group.file.relativePath) {
                        ForEach(group.hits) { hit in
                            Button { onChoose(hit) } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text("\(hit.line)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                        .frame(width: 40, alignment: .trailing)
                                    Text(highlighted(hit.snippet)).lineLimit(1).truncationMode(.tail)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(hit.file.relativePath), line \(hit.line): \(hit.snippet)")
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    private var groups: [(file: WorkspaceFile, hits: [SearchHit])] {
        var order: [WorkspaceFile] = []
        var byFile: [WorkspaceFile: [SearchHit]] = [:]
        for hit in result.hits {
            if byFile[hit.file] == nil { order.append(hit.file) }
            byFile[hit.file, default: []].append(hit)
        }
        return order.map { (file: $0, hits: byFile[$0] ?? []) }
    }

    private var summary: String {
        if query.isEmpty { return " " }
        var text = result.truncated
            ? "First \(result.hits.count) matches shown. Type more to narrow."
            : "\(result.hits.count) \(result.hits.count == 1 ? "match" : "matches") in \(result.filesWithHits) \(result.filesWithHits == 1 ? "file" : "files")"
        if result.skippedFiles > 0 {
            text += ". \(result.skippedFiles) \(result.skippedFiles == 1 ? "file was" : "files were") not searched (not UTF-8 text, or too large)."
        }
        return text
    }

    private func highlighted(_ snippet: String) -> AttributedString {
        var text = AttributedString(snippet)
        if let r = snippet.range(of: query, options: .caseInsensitive),
           let lo = AttributedString.Index(r.lowerBound, within: text),
           let hi = AttributedString.Index(r.upperBound, within: text) {
            text[lo..<hi].font = .body.bold()
        }
        return text
    }

    /// Waits a moment after the last key, then searches off the main thread. A newer query cancels this one.
    private func run() async {
        let q = query
        guard !q.isEmpty else { result = WorkspaceSearchResult(); searching = false; return }
        searching = true
        try? await Task.sleep(for: .milliseconds(250))
        if Task.isCancelled { return }
        let files = files, live = liveText
        let found = await Task.detached(priority: .userInitiated) {
            WorkspaceSearch.search(files: files, query: q, liveText: live)
        }.value
        if Task.isCancelled { return }
        result = found
        searching = false
    }
}
