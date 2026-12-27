// Insert Link to File sheet (Edit > Insert Link to File..., Option+Cmd+K): pick a file of the workspace and a Markdown
// link to it, with a relative path that works anywhere (AC-DOC-004), is typed at the caret. If text is selected, it
// becomes the link text. The text goes in like typing, so Undo takes it back (FR-DOC-008).
import MarkdownParser
import SwiftUI

extension EditorTools {
    /// The text now selected in the editor ("" when none, or when there is no editor).
    var selectedText: String {
        guard let textView else { return "" }
        return (textView.string as NSString).substring(with: textView.selectedRange())
    }

    /// Types `text` at the caret, replacing the selection, as if the user had typed it. False when there is no editor.
    @discardableResult
    func insertTyped(_ text: String) -> Bool {
        guard let textView else { return false }
        textView.window?.makeFirstResponder(textView)
        textView.insertText(text, replacementRange: textView.selectedRange())
        return true
    }
}

struct InsertLinkView: View {
    @Bindable var model: WorkspaceModel
    let tools: EditorTools
    @State private var query = ""
    @State private var chosen: WorkspaceFile.ID?
    @FocusState private var fieldFocused: Bool
    /// Fixed when the sheet opens: the selection can change while the sheet is up.
    private let label: String

    init(model: WorkspaceModel, tools: EditorTools) {
        self.model = model
        self.tools = tools
        label = tools.selectedText
    }

    private var matches: [QuickOpenMatcher.Match] { QuickOpenMatcher.rank(model.files, query: query) }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Link to file", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)
                .padding(12)
                .onSubmit { insert(chosen.flatMap { id in matches.first { $0.file.id == id }?.file } ?? matches.first?.file) }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .accessibilityLabel("Link to file")
            Divider()
            if matches.isEmpty {
                Text("No matching files").foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                List(matches, id: \.file.id, selection: $chosen) { m in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.file.url.lastPathComponent)
                        if m.file.relativePath != m.file.url.lastPathComponent {
                            Text(m.file.relativePath).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { insert(m.file) }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(width: 460, height: 360)
        .onAppear { fieldFocused = true; chosen = matches.first?.file.id }
        .onChange(of: query) { _, _ in chosen = matches.first?.file.id }
        .onExitCommand { model.insertLinkShown = false }
    }

    private func move(_ step: Int) {
        let list = matches
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.file.id == chosen } ?? (step > 0 ? -1 : list.count)
        chosen = list[min(max(i + step, 0), list.count - 1)].file.id
    }

    private func insert(_ file: WorkspaceFile?) {
        model.insertLinkShown = false
        guard let file, let document = model.selection?.relativePath else { return }
        let link = LinkBuilder.markdownLink(label: label, document: document, target: file.relativePath)
        tools.insertTyped(link)
    }
}
