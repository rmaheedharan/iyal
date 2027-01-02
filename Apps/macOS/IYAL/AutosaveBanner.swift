// Autosave window parts (M1-24b): the banner for a blocked or failed autosave (UXC-AUTOSAVE-01-B01, B04, B05, B09) and
// the Settings checkbox (O01). The banner looks like ExternalChangeBanner: above the text, not modal, never takes focus.
import SwiftUI

struct AutosaveBanner: View {
    let model: WorkspaceModel
    let problem: AutosaveProblem
    let name: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: problem == .readOnly ? "lock" : "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(problem.message(name: name))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            switch problem {
            case .failed: Button("Try Again") { model.tryAutosaveAgain() }
            case .refused: Button("Close") { model.requestCloseDocument() }
            case .readOnly, .unsaveableText, .savingSlow: EmptyView()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("autosave-banner")
    }
}

struct AutosaveSettingsView: View {
    @Bindable var settings: AutosaveSettings
    /// R4-UI-1: editor text size (9 to 36 pt). Saved as an app setting, never in the workspace.
    @AppStorage(EditorPreferences.fontSizeKey) private var fontSize = EditorPreferences.defaultFontSize

    @AppStorage(EditorPreferences.wrapKey) private var wrapLines = EditorPreferences.defaultWrap

    var body: some View {
        Form {
            Toggle("Save changes automatically", isOn: $settings.isOn)
                .accessibilityIdentifier("save-automatically")
            Stepper(value: $fontSize, in: EditorPreferences.fontSizeRange, step: 1) {
                Text("Editor text size: \(Int(EditorPreferences.clamp(fontSize.isFinite ? fontSize : EditorPreferences.defaultFontSize, to: EditorPreferences.fontSizeRange))) pt")
            }
            .accessibilityIdentifier("editor-font-size")
            Toggle("Wrap long lines", isOn: $wrapLines)
                .accessibilityIdentifier("editor-wrap")
            Button("Reset Text Size") { fontSize = EditorPreferences.defaultFontSize }
                .disabled(fontSize == EditorPreferences.defaultFontSize)
                .accessibilityIdentifier("editor-font-reset")
        }
        .padding(20)
        .frame(width: 360)
    }
}
