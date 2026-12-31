// LINKS-UI (UXC-FILEOPS-01 L05 to L12, L14, L19, L20): the "Update links?" sheet of a rename or move, and the small
// "Checking links..." sheet (L03). The words come from `LinkUpdateSheetContent`; the model decides what each answer does.
import SwiftUI

enum LinkUpdateAnswer: Sendable { case update, dontUpdate, cancel }

/// The sheet that is on screen (`WorkspaceModel.linkUpdateSheet`).
struct LinkUpdateSheetState: Identifiable, Equatable {
    let id: Int
    let content: LinkUpdateSheetContent
    /// L14: the name of a document with unsaved edits that the update would hit; the sheet then offers OK and Don't Update.
    var busyDocument: String?
}

struct LinkUpdateSheetView: View {
    let state: LinkUpdateSheetState
    let answer: (LinkUpdateAnswer) -> Void
    @State private var expanded: Set<String>
    @State private var leftAloneOpen = false
    @State private var problemsOpen = false

    init(state: LinkUpdateSheetState, answer: @escaping (LinkUpdateAnswer) -> Void) {
        self.state = state
        self.answer = answer
        _expanded = State(initialValue: Set(state.content.groups.filter(\.startsOpen).map(\.document)))
    }

    var body: some View {
        let content = state.content
        VStack(alignment: .leading, spacing: 12) {
            Text(content.title).font(.headline)
            if !content.message.isEmpty { Text(content.message) }
            if let busy = state.busyDocument {
                Text("\u{201C}\(busy)\u{201D} has unsaved changes. Save it first, then try again.")
                    .foregroundStyle(.red)
            }
            if let warning = content.warning { warningBlock(warning, content.problems) }
            if !content.groups.isEmpty { changeList(content) }
            if let title = content.leftAloneTitle { leftAloneBlock(title, content.leftAlone) }
            if let line = content.unseenLine {
                Text(line).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                if state.busyDocument != nil {
                    Button("Don\u{2019}t Update") { answer(.dontUpdate) }
                    Button("OK") { answer(.cancel) }.keyboardShortcut(.defaultAction)
                } else if content.changeCount == 0 {
                    // L02: nothing to update, but something was not checked: Continue does the plain rename or move.
                    Button("Cancel") { answer(.cancel) }.keyboardShortcut(.cancelAction)
                    Button("Continue") { answer(.dontUpdate) }.keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel") { answer(.cancel) }.keyboardShortcut(.cancelAction)
                    Button("Don\u{2019}t Update") { answer(.dontUpdate) }
                    Button("Update Links") { answer(.update) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 560)
        .accessibilityElement(children: .contain)
    }

    /// L11: yellow block with the warning symbol, then a disclosure with every path and its reason.
    private func warningBlock(_ warning: String, _ problems: [LinkUpdateSheetContent.Problem]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            DisclosureGroup("Show items", isExpanded: $problemsOpen) {
                ForEach(problems) { problem in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(problem.path).font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        Text(problem.reason).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(8)
        .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
    }

    /// L07 and L08: read only list, grouped by document.
    private func changeList(_ content: LinkUpdateSheetContent) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(content.groups) { group in
                    DisclosureGroup(isExpanded: binding(for: group.document)) {
                        ForEach(group.rows) { row in
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Line \(row.line)").font(.caption).foregroundStyle(.secondary)
                                HStack(alignment: .firstTextBaseline, spacing: 0) {
                                    Text("was ").foregroundStyle(.secondary)
                                    Text(row.shownOld)
                                }
                                .font(.system(.callout, design: .monospaced)).help(row.oldLink)
                                HStack(alignment: .firstTextBaseline, spacing: 0) {
                                    Text("now ").foregroundStyle(.secondary)
                                    Text(row.shownNew)
                                }
                                .font(.system(.callout, design: .monospaced)).help(row.newLink)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(row.spoken)
                        }
                    } label: {
                        HStack(spacing: 0) {
                            Text(group.folder).foregroundStyle(.secondary)
                            Text(group.name)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(group.document)
                    }
                }
                if let more = content.moreLine { Text(more).font(.callout).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 260)
    }

    /// L09: links that stay as they are, with the reason in plain words.
    private func leftAloneBlock(_ title: String, _ items: [LinkUpdateSheetContent.LeftAlone]) -> some View {
        DisclosureGroup(title, isExpanded: $leftAloneOpen) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(item.document):\(item.line)").font(.caption).foregroundStyle(.secondary)
                    Text(LinkUpdateSheetContent.shortened(item.link)).font(.system(.callout, design: .monospaced)).help(item.link)
                    Text(item.reason).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func binding(for document: String) -> Binding<Bool> {
        Binding(get: { expanded.contains(document) },
                set: { if $0 { expanded.insert(document) } else { expanded.remove(document) } })
    }
}

/// L03: shown when `prepare` takes longer than half a second. Cancel stops the check and does nothing else.
struct LinkCheckProgressView: View {
    /// nil for "Updating links..." (L16): it has no Cancel, because the write must finish.
    var cancel: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(cancel == nil ? "Updating links\u{2026}" : "Checking links\u{2026}")
            if let cancel { Button("Cancel") { cancel() }.keyboardShortcut(.cancelAction) }
        }
        .padding(24)
        .frame(width: 260)
    }
}
