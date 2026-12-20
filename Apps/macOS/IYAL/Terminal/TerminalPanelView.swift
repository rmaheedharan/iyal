// CORE-T2 terminal panel (UXC-TERM-01 L01..L05, S01..S07, C02, R02, X02..X05, AI01, AI02).
import AppKit
import SwiftUI
import TerminalEngine

/// The bottom panel: header (tabs, identity strip, New and Close Panel buttons) over the terminal area.
struct TerminalPanelView: View {
    @Bindable var panel: TerminalPanelModel
    @State private var sizeLabel: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
        }
        .background(Color(nsColor: .textBackgroundColor))  // V03: opaque always
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("terminal.panel")
        .onChange(of: panel.announcement) { _, note in
            if let note { postAnnouncement(note.text) }  // X02: only when a session ends
        }
        .confirmationDialog("Close this terminal?", isPresented: Binding(
            get: { panel.pendingClose != nil },
            set: { if !$0 { panel.resolvePendingClose(confirm: false) } }),
            presenting: panel.pendingClose) { _ in
            Button("Close Terminal", role: .destructive) { panel.resolvePendingClose(confirm: true) }
            Button("Cancel", role: .cancel) { panel.resolvePendingClose(confirm: false) }
                .keyboardShortcut(.defaultAction)
        } message: { pending in
            Text("The process \u{201C}\(pending.program)\u{201D} is still running. Closing the terminal will stop it.")
        }
    }

    // MARK: Header (L03..L05)

    private var header: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(panel.sessions.enumerated()), id: \.element.id) { index, session in
                        TerminalTab(session: session, index: index + 1, selected: session.id == panel.selected?.id,
                                    select: { panel.select(session.id) },
                                    close: { panel.requestClose(session.id) })
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("terminal.tabs")
            .accessibilityLabel("Terminals")

            identityStrip
                .layoutPriority(-1)

            Spacer(minLength: 4)
            Button { panel.newSession() } label: { Image(systemName: "plus") }
                .buttonStyle(.borderless)
                .disabled(!panel.canCreateSession)
                .help("New Terminal")
                .accessibilityLabel("New Terminal")
                .accessibilityIdentifier("terminal.new")
            Button { panel.hide() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Hide Terminal")
                .accessibilityLabel("Hide Terminal")
                .accessibilityIdentifier("terminal.close")
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    /// L05 / AC-TERM-017: "Terminal · zsh · ~/notes/project". The word "Terminal" is always there.
    private var identityStrip: some View {
        Text(Self.identityText(for: panel.selected, root: panel.workspaceRoot))
            .font(.callout)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(panel.selected?.folderIsReportedByProgram == true ? Self.reportedFolderHelp : "")
            .accessibilityIdentifier("terminal.identity")
    }

    /// Y-2: the folder shown was reported by the program, so it may not be true.
    static let reportedFolderHelp = "Folder reported by the program in the terminal"

    static func identityText(for session: TerminalSession?, root: URL?) -> String {
        guard let session else { return "Terminal" }
        return "Terminal \u{00B7} \(session.shellName) \u{00B7} \(abbreviate(session.currentFolder))"
    }

    /// "~/notes/project" for a folder in the home folder.
    static func abbreviate(_ path: String) -> String {
        let home = UserAccount.current.homeDirectory ?? NSHomeDirectory()
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }

    /// X01: "Terminal, zsh, running, in notes".
    static func accessibilityLabel(for session: TerminalSession, root: URL?) -> String {
        let folder = (session.currentFolder as NSString).lastPathComponent
        return "Terminal, \(session.shellName), \(TerminalTab.statusText(session.state)), in \(folder)"
    }

    // MARK: Content (S01..S07)

    @ViewBuilder
    private var content: some View {
        if let session = panel.selected {
            ZStack(alignment: .bottom) {
                TerminalHost(panel: panel, session: session, sizeLabel: $sizeLabel)
                    .accessibilityLabel(Self.accessibilityLabel(for: session, root: panel.workspaceRoot))
                overlay(for: session)
            }
        } else {
            // S01
            VStack(spacing: 10) {
                Text("No terminal is open.").foregroundStyle(.secondary)
                Button("New Terminal") { panel.newSession() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!panel.canCreateSession)
                    .accessibilityIdentifier("terminal.empty.new")
                if panel.workspaceMissing {
                    Text("The folder for this terminal is no longer available.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func overlay(for session: TerminalSession) -> some View {
        switch session.state {
        case .starting where session.isSlowToStart:
            Text("Starting shell\u{2026}")  // S02
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        case .exited(let exit):
            // S04, S05: drawn by the app, not by the shell, in secondary text. Never auto-closes.
            Text(exit.finishedText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.bar)
        case .failed(let error):
            failure(error, session: session)
        default:
            VStack {
                if let sizeLabel {
                    // R02: decoration only, VoiceOver does not announce it.
                    Text(sizeLabel)
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 4))
                        .accessibilityHidden(true)
                }
                Spacer()
                if session.hasUnseenOutput {
                    // K08
                    Button("Jump to Bottom") { session.scrollToBottom() }
                        .controlSize(.small)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    /// S06, S07: a message, not a blank screen. No silent install of anything.
    private func failure(_ error: TerminalStartError, session: TerminalSession) -> some View {
        VStack(spacing: 10) {
            Text(error.message)
                .multilineTextAlignment(.center)
            if !error.isFolderProblem {
                HStack {
                    Button("Try Again") { session.start() }
                    Button("Use \(ShellLaunch.fallbackShell)") { session.start(shellPath: ShellLaunch.fallbackShell) }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

/// One session tab (L04, X03): name, status dot, close button on hover and on the selected tab.
struct TerminalTab: View {
    let session: TerminalSession
    let index: Int
    let selected: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Self.dotColor(session.state))
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(session.shellName)
                .font(.callout)
                .lineLimit(1)
            Button(action: close) { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                .buttonStyle(.borderless)
                .opacity(hovering || selected ? 1 : 0)
                .accessibilityLabel("Close Terminal \(session.shellName)")
                .help("Close Terminal")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(selected ? Color.accentColor.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityLabel(session.shellName)
        .accessibilityValue(Self.statusText(session.state))
        .accessibilityIdentifier("terminal.tab.\(index)")
        .accessibilityAction(named: "Close Terminal \(session.shellName)", close)
    }

    /// Status is never colour alone (section 3): the tab also has this accessible value.
    static func statusText(_ state: TerminalSession.State) -> String {
        switch state {
        case .starting: return "starting"
        case .running: return "running"
        case .exited(let exit): return exit.isSuccess ? "exited" : "exited with error"
        case .failed: return "could not start"
        }
    }

    static func dotColor(_ state: TerminalSession.State) -> Color {
        switch state {
        case .starting: return .gray
        case .running: return .green
        case .exited(let exit): return exit.isSuccess ? .gray : .red
        case .failed: return .red
        }
    }
}

/// Hosts the AppKit terminal view and moves keyboard focus into it when the panel asks (K07).
struct TerminalHost: NSViewRepresentable {
    let panel: TerminalPanelModel
    let session: TerminalSession
    @Binding var sizeLabel: String?

    func makeNSView(context: Context) -> TerminalView {
        let view = TerminalView(frame: .zero)
        view.panel = panel
        view.onSizeLabelChange = { label in sizeLabel = label }
        view.attach(session)
        context.coordinator.lastFocusRequest = -1
        return view
    }

    func updateNSView(_ view: TerminalView, context: Context) {
        view.panel = panel
        view.attach(session)
        if context.coordinator.lastFocusRequest != panel.focusRequest {
            context.coordinator.lastFocusRequest = panel.focusRequest
            DispatchQueue.main.async { [weak view] in view?.takeFocus() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastFocusRequest = -1
    }
}

/// The draggable divider above the panel (TERM-L02): drag to resize, double-click to close or reopen at the last
/// height. Heights are clamped between 120 pt and the window height minus 160 pt for the editor.
struct TerminalDivider: View {
    @Binding var height: Double
    let maxHeight: Double
    let panel: TerminalPanelModel
    @State private var start: Double?

    var body: some View {
        Divider()
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if start == nil { start = height; panel.isDraggingDivider = true }
                    height = TerminalLayout.clamp((start ?? height) - value.translation.height, max: maxHeight)
                }
                .onEnded { _ in
                    start = nil
                    panel.isDraggingDivider = false
                })
            .onTapGesture(count: 2) { panel.hide() }
            .accessibilityHidden(true)
    }
}

enum TerminalLayout {
    static let defaultHeight: Double = 240
    static let minHeight: Double = 120
    static let editorMinHeight: Double = 160

    static func clamp(_ h: Double, max windowLimit: Double) -> Double {
        Swift.min(Swift.max(h, minHeight), Swift.max(minHeight, windowLimit))
    }
}

/// Stacks the editor content over the divider and the terminal panel (TERM-L01). The panel height is kept per
/// window in scene storage; the editor always keeps at least 160 pt.
struct TerminalPanelContainer<Content: View>: View {
    @Bindable var panel: TerminalPanelModel
    @ViewBuilder var content: () -> Content
    @SceneStorage("terminal.panelHeight") private var height: Double = TerminalLayout.defaultHeight

    var body: some View {
        GeometryReader { proxy in
            let limit = proxy.size.height - TerminalLayout.editorMinHeight
            VStack(spacing: 0) {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if panel.isVisible {
                    TerminalDivider(height: $height, maxHeight: limit, panel: panel)
                    TerminalPanelView(panel: panel)
                        .frame(height: TerminalLayout.clamp(height, max: limit))
                }
            }
        }
    }
}
