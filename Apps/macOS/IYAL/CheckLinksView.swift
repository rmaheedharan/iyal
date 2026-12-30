// Check Links sheet (Edit > Check Links..., Shift+Cmd+L): shows the links of the workspace that point nowhere.
// Choosing one opens the file with the caret on that line. Read only; opening goes through `WorkspaceModel.select`.
import MarkdownParser
import SwiftUI

struct CheckLinksView: View {
    @Bindable var model: WorkspaceModel
    /// Moves the editor's caret to a UTF-16 offset of the open document.
    /// `afterLoad`: the file was not the open one, so the editor first loads its text, then the caret moves.
    let reveal: (_ offset: Int, _ afterLoad: Bool) -> Void
    @State private var outcome = LinkCheckOutcome()
    @State private var running = true
    @State private var chosen: LinkDiagnostic.ID?
    @State private var runTask: Task<LinkCheckOutcome, Never>?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Check Links").font(.headline)
                Spacer()
                Button("Check Again") { start() }.disabled(running)
                Button("Done") { model.checkLinksShown = false }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            if running {
                Text("Checking\u{2026}").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else if outcome.result.diagnostics.isEmpty {
                Text("No broken links").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                List(outcome.result.diagnostics, selection: $chosen) { d in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.destination).lineLimit(1).truncationMode(.middle)
                        Text("\(WorkspaceLinkCheck.message(d.problem)) \u{2013} \(d.document):\(d.line)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { open(d) }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(d.destination), \(WorkspaceLinkCheck.message(d.problem)), \(d.document), line \(d.line)")
                }
                .onKeyPress(.return) { open(outcome.result.diagnostics.first { $0.id == chosen }); return .handled }
            }
            Divider()
            Text(running ? "" : WorkspaceLinkCheck.status(outcome))
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(width: 620, height: 440)
        .onAppear { start() }
        .onDisappear { runTask?.cancel() }  // closing the sheet stops the run
        .onExitCommand { model.checkLinksShown = false }
    }

    private func start() {
        guard let root = model.root else { return }
        running = true
        let openPath = model.selection?.relativePath, openText = model.text
        runTask?.cancel()
        let run = Task.detached(priority: .userInitiated) {
            WorkspaceLinkCheck.run(root: root, live: { $0 == openPath ? openText : nil })
        }
        runTask = run
        Task {
            let result = await run.value
            if run.isCancelled { return }
            outcome = result
            chosen = result.result.diagnostics.first?.id
            running = false
        }
    }

    private func open(_ d: LinkDiagnostic?) {
        guard let d, let file = model.files.first(where: { $0.relativePath == d.document }) else { return }
        model.checkLinksShown = false
        let wasOpen = model.selection == file
        model.select(file)
        guard model.selection == file else { return }  // a question was asked instead: stay put
        reveal(WorkspaceLinkCheck.offset(ofLine: d.line, in: model.text), !wasOpen)
    }
}
