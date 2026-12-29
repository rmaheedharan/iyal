// FR-EXP-005 (diagnostics, P1): the Compatibility button in the toolbar. A popover lists what GitHub will not show the
// same way; choosing a row moves the caret to that line. Read only: nothing is written to the document.
import SwiftUI

struct CompatibilityButton: View {
    let model: WorkspaceModel
    let reveal: (Int) -> Void
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Label("GitHub Compatibility", systemImage: "checkmark.seal")
        }
        .help("Show what GitHub will display differently in this document (\u{2325}\u{2318}G)")
        .keyboardShortcut("g", modifiers: [.command, .option])
        .disabled(!model.selectionIsMarkdown || model.selection == nil)
        .accessibilityIdentifier("compat.button")
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            CompatibilityList(text: model.text) { issue in
                isShown = false
                reveal(issue.location)
            }
        }
    }
}

struct CompatibilityList: View {
    let text: String
    let onChoose: (CompatibilityIssue) -> Void
    /// nil while the text is being read (COMPAT-1-F1: the scan runs off the main thread, once per text, not on every redraw).
    @State private var issues: [CompatibilityIssue]?

    var body: some View {
        Group {
            if let issues {
                content(issues)
            } else {
                ProgressView("Checking\u{2026}")
                    .padding(16)
                    .frame(width: 380, height: 56)
            }
        }
        .task(id: text) {
            let source = text
            let found = await Task.detached(priority: .userInitiated) { CompatibilityScanner.issues(in: source) }.value
            if Task.isCancelled { return }
            issues = found
        }
    }

    @ViewBuilder
    private func content(_ issues: [CompatibilityIssue]) -> some View {
        Group {
            if issues.isEmpty {
                Label("Nothing here will look different on GitHub.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
                    .padding(16)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your text is kept exactly as written. On GitHub these parts look different:")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(12)
                    Divider()
                    List(issues) { issue in
                        Button { onChoose(issue) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Line \(issue.line): \(issue.excerpt)")
                                    .font(.system(.body, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Text(issue.message).font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Line \(issue.line). \(issue.message)")
                    }
                    .listStyle(.plain)
                }
            }
        }
        .frame(width: 380, height: issues.isEmpty ? 56 : min(CGFloat(issues.count) * 46 + 64, 420))
    }
}
