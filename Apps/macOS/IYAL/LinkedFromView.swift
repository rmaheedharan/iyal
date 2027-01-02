// Linked From sheet (Edit > Linked From..., Option+Cmd+L): the documents of the workspace that link to the open file
// (FR-DOC-008, cross-references). Choosing one opens it with the caret on the link. Read only.
import MarkdownParser
import SwiftUI

struct LinkedFromView: View {
    @Bindable var model: WorkspaceModel
    /// Moves the editor's caret to a UTF-16 offset of the open document.
    /// `afterLoad`: the file was not the open one, so the editor first loads its text, then the caret moves.
    let reveal: (_ offset: Int, _ afterLoad: Bool) -> Void
    @State private var outcome: BacklinkOutcome?
    @State private var chosen: Backlink.ID?
    @State private var runTask: Task<BacklinkOutcome, Never>?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Linked From \u{201C}\(model.selection?.relativePath ?? "")\u{201D}").font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Done") { model.linkedFromShown = false }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            if let outcome {
                if outcome.links.isEmpty {
                    Text("No document links to this file").foregroundStyle(.secondary).frame(maxHeight: .infinity)
                } else {
                    List(outcome.links, selection: $chosen) { link in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(link.document).lineLimit(1).truncationMode(.middle)
                            Text("line \(link.line) \u{2013} \(link.destination)").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { open(link) }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(link.document), line \(link.line), \(link.destination)")
                    }
                    .onKeyPress(.return) { open(outcome.links.first { $0.id == chosen }); return .handled }
                }
            } else {
                Text("Looking\u{2026}").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            }
            Divider()
            Text(outcome?.status ?? "").font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(width: 560, height: 400)
        .onAppear { start() }
        .onDisappear { runTask?.cancel() }
        .onExitCommand { model.linkedFromShown = false }
    }

    private func start() {
        guard let root = model.root, let target = model.selection?.relativePath else { return }
        let openText = model.text
        let run = Task.detached(priority: .userInitiated) {
            WorkspaceLinkCheck.backlinks(root: root, to: target, live: { $0 == target ? openText : nil })
        }
        runTask = run
        Task {
            let result = await run.value
            if run.isCancelled { return }
            outcome = result
            chosen = result.links.first?.id
        }
    }

    private func open(_ link: Backlink?) {
        guard let link, let file = model.files.first(where: { $0.relativePath == link.document }) else { return }
        model.linkedFromShown = false
        let wasOpen = model.selection == file
        model.select(file)
        guard model.selection == file else { return }
        reveal(WorkspaceLinkCheck.offset(ofLine: link.line, in: model.text), !wasOpen)
    }
}
