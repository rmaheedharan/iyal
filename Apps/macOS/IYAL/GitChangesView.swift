// Git Changes sheet (Edit > Git Changes..., Option+Shift+Cmd+G): the files of the workspace that Git sees as changed
// (FR-WS-008, status visibility). Read only: it never stages or commits. Choosing a Markdown file opens it.
import MarkdownParser
import SwiftUI

private struct DiffKey: Equatable {
    var chosen: String?
    var generation: Int
}

struct GitChangesView: View {
    @Bindable var model: WorkspaceModel
    @State private var outcome: GitStatusOutcome?
    @State private var chosen: GitChange.ID?
    /// GIT-1: what changed in the chosen file. nil while it is being read.
    @State private var diff: GitDiffOutcome?
    /// Goes up with every Refresh, so the diff of the chosen file is read again too (review of PR 188).
    @State private var generation = 0
    /// True while git is being asked for the diff of the chosen file (GIT-1-F1).
    @State private var diffLoading = false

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
            HStack(spacing: 0) {
                content.frame(width: 340)
                Divider()
                GitDiffPane(outcome: diff, loading: diffLoading).frame(maxWidth: .infinity)
            }
            Divider()
            Text(status).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 6)
        }
        .frame(width: 860, height: 480)
        .onAppear { start() }
        .task(id: DiffKey(chosen: chosen, generation: generation)) { await loadDiff() }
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
            generation += 1
        }
    }

    /// GIT-1: reads the diff of the chosen file off the main actor. A newer choice cancels this task, but the git run that
    /// was started still ends by itself (its time limit is 10 s); only its answer is dropped.
    private func loadDiff() async {
        guard let root = model.root, case .ok(_, let changes, _)? = outcome, let change = changes.first(where: { $0.id == chosen }) else {
            diff = nil
            diffLoading = false
            return
        }
        diff = nil
        diffLoading = true
        let result = await Task.detached(priority: .userInitiated) { GitDiff.diff(of: change, in: root) }.value
        if !Task.isCancelled { diff = result; diffLoading = false }
    }

    private func open(_ change: GitChange?) {
        guard let change, let file = model.files.first(where: { $0.relativePath == change.path }) else { return }
        model.gitChangesShown = false
        model.select(file)
    }
}

/// The right side of the Git Changes sheet: the lines of one file's diff, read only. A mark in front of each line
/// (`+`, `-`) says what happened, so the colours are not the only sign.
struct GitDiffPane: View {
    let outcome: GitDiffOutcome?
    var loading = false

    var body: some View {
        switch outcome {
        case nil where loading:
            Text("Reading the changes\u{2026}").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        case nil:
            Text("Choose a file to see what changed.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .note(let text), .failed(let text):
            Text(text).foregroundStyle(.secondary).padding().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .notARepository:
            Text("This folder is not in a Git repository.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .gitMissing:
            Text("Git is not installed on this Mac.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ok(let diff):
            VStack(alignment: .leading, spacing: 0) {
                Text("\(diff.added) added, \(diff.removed) removed\(diff.truncated ? ". Only the first part is shown." : "")")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10).padding(.vertical, 4)
                Divider()
                ScrollView([.vertical, .horizontal]) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(diff.lines.enumerated()), id: \.offset) { _, line in row(line) }
                    }
                    .textSelection(.enabled)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func row(_ line: UnifiedDiffLine) -> some View {
        let (mark, color, words): (String, Color, String) = switch line.kind {
        case .added: ("+", .green, "added")
        case .removed: ("-", .red, "removed")
        case .context: (" ", .clear, "unchanged")
        case .hunk: ("", .blue, "section")
        case .noNewline: ("", .clear, "note")
        case .note: ("", .clear, "note")
        }
        return HStack(alignment: .top, spacing: 6) {
            Text(line.oldNumber.map(String.init) ?? "").frame(width: 38, alignment: .trailing).foregroundStyle(.tertiary)
            Text(line.newNumber.map(String.init) ?? "").frame(width: 38, alignment: .trailing).foregroundStyle(.tertiary)
            Text(mark).frame(width: 10)
            Text(line.text.isEmpty ? " " : line.text).foregroundStyle(line.kind == .hunk || line.kind == .note || line.kind == .noNewline ? Color.secondary : Color.primary)
        }
        .font(.system(.caption, design: .monospaced))
        .padding(.horizontal, 6)
        .background(color.opacity(line.kind == .hunk ? 0.08 : 0.15))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(words) \(line.text)")
    }
}
