// AI-2 (UXC-AI-01): the Assistant panel, a right-side panel of the workspace window. This slice is the shell and its states.
// Order from top to bottom (AI-L06): header and identity line, context row, conversation, prompt and Send.
// Model output is shown as plain text only: never Markdown, never an image, never a link (AI-P08, AC-AI-013).
import SwiftUI

extension FocusedValues {
    @Entry var assistantPanel: AssistantPanelModel?
}

/// View > Show Assistant / Hide Assistant (AI-A01). Opt+Cmd+A is a proposal and must be checked on a Mac.
struct AssistantCommands: Commands {
    @FocusedValue(\.assistantPanel) private var panel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button(panel?.toggleTitle ?? "Show Assistant") { panel?.isShown.toggle() }
                .keyboardShortcut("a", modifiers: [.command, .option])
                .disabled(panel == nil)
        }
    }
}

struct AssistantPanelView: View {
    @Bindable var model: AssistantPanelModel
    /// What the chosen scope would send, in bytes; nil when there is no such text.
    let contextBytes: (AIContextScope) -> Int?
    /// Whether the editor has a selection now (the default scope follows it when the panel opens).
    let hasSelection: Bool
    @State private var confirmNew = false
    @FocusState private var promptFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bytes: Int? { contextBytes(model.scope) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            contextRow
            Divider()
            conversation
            Divider()
            promptRow
        }
        .padding(12)
        .frame(minWidth: 260, idealWidth: 320)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Assistant")
        .accessibilityIdentifier("ai.panel")
        .task {
            model.scope = hasSelection ? .selection : .document  // AI-P03: the choice after that stays until the user changes it
            await model.checkAvailability()
            promptFocused = true
        }
        .onChange(of: model.announcement) { _, text in
            if let text { postAnnouncement(text); model.announcement = nil }
        }
        .confirmationDialog("Discard the waiting changes?", isPresented: $confirmNew, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { model.newConversation() }
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Assistant").font(.headline)
                Spacer()
                Button("New Conversation") {
                    if model.hasWaitingProposal { confirmNew = true } else { model.newConversation() }
                }
                .buttonStyle(.link).font(.caption)
                .accessibilityIdentifier("ai.new")
            }
            Text(model.identityLine).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("ai.provider")
        }
    }

    private var contextRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Menu {
                ForEach(AIContextScope.allCases, id: \.self) { scope in
                    Button {
                        model.scope = scope
                    } label: {
                        let title = AssistantText.scopeTitle(scope) + (AssistantPanelModel.isAvailable(scope) ? "" : " (not available yet)")
                        if model.scope == scope { Label(title, systemImage: "checkmark") } else { Text(title) }
                    }
                    .disabled(!AssistantPanelModel.isAvailable(scope))
                }
            } label: {
                Text("Scope: \(AssistantText.scopeTitle(model.scope))")
            }
            .accessibilityLabel("Scope")
            .accessibilityValue(AssistantText.scopeTitle(model.scope))
            .accessibilityIdentifier("ai.scope")
            Text(AssistantText.contextLine(scope: model.scope, bytes: bytes)).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("ai.context")
            if let hint = model.sendHint(contextBytes: bytes) {
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var conversation: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if model.messages.isEmpty, model.card == .none, !model.isBusy {
                    Text(AssistantText.hint).font(.callout).foregroundStyle(.secondary)
                }
                ForEach(model.messages) { message in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.role.rawValue).font(.caption.bold()).foregroundStyle(.secondary)
                        Text(verbatim: message.text).textSelection(.enabled)  // plain text, no Markdown, no links
                    }
                    .accessibilityElement(children: .combine)
                }
                if model.isBusy { busyRow }
                if model.card != .none { cardView }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("ai.conversation")
    }

    private var busyRow: some View {
        HStack(spacing: 6) {
            if reduceMotion { Text("Working\u{2026}") } else { ProgressView().controlSize(.small) }
            Text("Asking the model on this Mac\u{2026}")
        }
        .font(.callout)
        .accessibilityIdentifier("ai.busy")
    }

    private var cardView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: model.card.isFailure ? "exclamationmark.triangle" : "text.bubble")
                    .accessibilityHidden(true)
                Text(verbatim: model.card.message).textSelection(.enabled)
            }
            switch model.card {
            case .proposal:
                Button("Reject") { model.reject() }.accessibilityIdentifier("ai.proposal.reject")
            case .unavailable:
                Button("Check Again") { Task { await model.checkAvailability() } }.accessibilityIdentifier("ai.error.retry")
            default:
                EmptyView()
            }
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(model.card.isFailure ? "ai.error" : "ai.proposal")
    }

    private var promptRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.prompt)
                    .font(.body)
                    .frame(minHeight: 54, maxHeight: 110)
                    .focused($promptFocused)
                    .accessibilityLabel("Prompt")
                    .accessibilityIdentifier("ai.prompt")
                if model.prompt.isEmpty {
                    Text(AssistantText.placeholder).foregroundStyle(.tertiary).padding(.horizontal, 5).padding(.vertical, 8)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            HStack {
                Spacer()
                if model.isBusy {
                    Button("Stop") { model.stop() }
                        .keyboardShortcut(".", modifiers: .command)
                        .accessibilityLabel("Stop request")
                        .accessibilityIdentifier("ai.stop")
                } else {
                    // AI-P02: Cmd+Return sends. Return only adds a new line, so Tamil and other input sources can commit text.
                    Button("Send") { model.send(contextBytes: bytes) }
                        .keyboardShortcut(.return, modifiers: .command)  // shortcut-scope: assistant prompt
                        .disabled(!model.canSend(contextBytes: bytes))
                        .accessibilityIdentifier("ai.send")
                }
            }
        }
    }
}
