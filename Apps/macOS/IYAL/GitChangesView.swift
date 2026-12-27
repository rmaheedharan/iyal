// Git Changes sheet (Edit > Git Changes..., Option+Shift+Cmd+G): the files of the workspace that Git sees as changed
// (FR-WS-008, status visibility). Read only: it never stages or commits. Choosing a Markdown file opens it.
import SwiftUI

struct GitChangesView: View {
    @Bindable var model: WorkspaceModel
    @State private var outcome: GitStatusOutcome?
    @State private var chosen: GitChange.ID?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Refresh") { start() }.disabled(outcome == nil)
                Button("Done") { model.gitChangesShown = false }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            content
            Divider()
            Text(status).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(width: 560, height: 420)
        .onAppear { start() }
        .onExitCommand { model.gitChangesShown = false }
    }

    private var title: String {
        if case .ok(let branch?, _, _) = outcome { return "Git Changes \u{2013} \(branch)" }
        return "Git Changes"
    }

    @ViewBuilder private var content: some View {
        switch outcome {
        case nil:
            Text("Looking\u{2026}").foregroundStyle(.secondary).frame(maxHeight: .infinity)
        case .notARepository:
            Text("This folder is not in a Git repository.").foregroundStyle(.secondary).frame(maxHeight: .infinity)
        case .gitMissing:
            Text("Git is not installed on this Mac.").foregroundStyle(.secondary).frame(maxHeight: .infinity)
        case .failed(let message):
            Text(message).foregroundStyle(.secondary).frame(maxHeight: .infinity)
        case .ok(_, let changes, _):
            if changes.isEmpty {
                Text("No changes").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                List(changes, selection: $chosen) { change in
                    HStack {
                        Text(change.badge).font(.system(.body, design: .monospaced)).frame(width: 32, alignment: .leading)
                            .foregroundStyle(change.group == .conflicted ? Color.red : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(change.path).lineLimit(1).truncationMode(.middle)
                            if let old = change.originalPath { Text("from \(old)").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { open(change) }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(Self.words(change)), \(change.path)")
                }
                .onKeyPress(.return) { open(changes.first { $0.id == chosen }); return .handled }
            }
        }
    }

    private var status: String {
        guard case .ok(_, let changes, let cut) = outcome else { return "" }
        let n = changes.count
        return n == 0 ? "Clean." : "\(n)\(cut ? "+" : "") changed file\(n == 1 ? "" : "s")."
            + (cut ? " Only the first \(GitStatus.maxEntries) are shown." : "")
    }

    static func words(_ c: GitChange) -> String {
        switch c.group {
        case .untracked: return "new, not tracked"
        case .conflicted: return "conflict"
        case .changed:
            let k = c.workingTree != .none ? c.workingTree : c.index
            switch k {
            case .modified: return "modified"
            case .added: return "added"
            case .deleted: return "deleted"
            case .renamed: return "renamed"
            case .copied: return "copied"
            case .typeChanged: return "type changed"
            default: return "changed"
            }
        }
    }

    private func start() {
        guard let root = model.root else { return }
        outcome = nil
        Task {
            let result = await Task.detached(priority: .userInitiated) { GitStatus.status(of: root) }.value
            outcome = result
            if case .ok(_, let changes, _) = result { chosen = changes.first?.id }
        }
    }

    private func open(_ change: GitChange?) {
        guard let change, let file = model.files.first(where: { $0.relativePath == change.path }) else { return }
        model.gitChangesShown = false
        model.select(file)
    }
}
