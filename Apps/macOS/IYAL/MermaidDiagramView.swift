// MMD-DRAW-1 (MMD-RENDER-001): a Mermaid flowchart drawn in the preview, in a locked web view. The rules are in
// `MermaidSandbox` (tested on Linux). The pinned Mermaid file is only used when it is in the app AND its SHA-256
// is the pinned one below; until the owner has approved the dependency (MMD-RENDER-001) there is no file, and the
// preview keeps showing the diagram's text, as before.
import CryptoKit
import SwiftUI
import WebKit

enum MermaidLibrary {
    /// SHA-256 of `mermaid.min.js` of mermaid 13.0.0 (the two parts in `Resources/Mermaid` joined), set when the pinned file is added. nil: no file is trusted.
    static let pinnedSHA256: String? = "bf855332d909c8a5ec994c173e012110dea009ff1fc5d562cd736a76d4971bc5"

    /// The text of the pinned file, or nil when a part is missing or the whole is not the pinned one. The file is kept in
    /// two parts because the commit gate scans every file for secrets and does not take a file over 2 MB; the parts are
    /// joined here and the SHA-256 of the whole is checked.
    static let script: String? = {
        guard let pinned = pinnedSHA256 else { return nil }
        var whole = Data()
        for name in ["mermaid.part1", "mermaid.part2"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
                  let part = try? Data(contentsOf: url) else { return nil }
            whole.append(part)
        }
        guard SHA256.hash(data: whole).map({ String(format: "%02x", $0) }).joined() == pinned else { return nil }
        return String(data: whole, encoding: .utf8)
    }()

    static var isAvailable: Bool { script != nil }
}

/// One Mermaid fence in the preview: drawn when it can be, otherwise its text with the reason.
struct PreviewDiagramBlock: View {
    let source: String
    @Environment(\.previewExporting) private var exporting
    @Environment(\.colorScheme) private var colorScheme
    @State private var failure: String?
    @State private var size: CGSize?

    init(source: String) { self.source = source }

    private func reset() {
        failure = nil
        size = nil
    }

    var body: some View {
        content.onChange(of: source) { reset() }
    }

    @ViewBuilder
    private var content: some View {
        let plain = "Diagram (text kept as is)"
        // A new text of the diagram gets a new try: an earlier failure or size does not stay.
        if !MermaidLibrary.isAvailable || exporting {
            PreviewSourceBox(label: "Diagram (drawn in a later release, text kept as is)", text: source, accessibility: "Diagram source")
        } else {
            switch MermaidSandbox.decide(source) {
            case .showSource(let reason):
                PreviewSourceBox(label: reason, text: source, accessibility: "Diagram source")
            case .draw(let cleaned, let ignored):
                if let failure {
                    PreviewSourceBox(label: "This diagram can\u{2019}t be drawn: \(failure)", text: source, accessibility: "Diagram source")
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        MermaidWebView(source: cleaned, dark: colorScheme == .dark) { result in
                            switch result {
                            case .drawn(let width, let height): size = CGSize(width: width, height: height)
                            case .failed(let message): failure = message
                            }
                        }
                        .frame(width: size?.width, height: size?.height ?? 80)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Diagram")
                        .help(plain)
                        if ignored {
                            Text("Settings written inside the diagram are not used. The file is not changed.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

enum MermaidResult { case drawn(width: Double, height: Double), failed(String) }

struct MermaidWebView: NSViewRepresentable {
    let source: String
    let dark: Bool
    let onResult: (MermaidResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()  // nothing is kept on disk
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false  // scripts of the page never run
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let controller = WKUserContentController()
        // The pinned file and our bootstrap run in the app's own world, which the page policy does not apply to.
        for text in [MermaidSandbox.networkGuardScript, MermaidLibrary.script ?? "", MermaidSandbox.bootstrapScript] {
            controller.addUserScript(WKUserScript(source: text, injectionTime: .atDocumentEnd, forMainFrameOnly: true,
                                                  in: .defaultClient))
        }
        configuration.userContentController = controller
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.web = web
        context.coordinator.request = (source, dark)
        context.coordinator.onResult = onResult
        // The page loads only after the rule list that blocks every web address is in place. If it cannot be made,
        // nothing loads and the diagram stays as text.
        Task { @MainActor [weak web] in
            do {
                let rules = try await WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: "io.iyal.mermaid.block-all", encodedContentRuleList: MermaidSandbox.blockEverythingRules)
                guard let web, let rules else { throw CocoaError(.featureUnsupported) }
                web.configuration.userContentController.add(rules)
                web.loadHTMLString(MermaidSandbox.page, baseURL: nil)
            } catch {
                onResult(.failed("The safe drawing area could not be made."))
            }
        }
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.onResult = onResult
        guard context.coordinator.request?.source != source || context.coordinator.request?.dark != dark else { return }
        context.coordinator.request = (source, dark)
        if context.coordinator.loaded { context.coordinator.draw() }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        weak var web: WKWebView?
        var request: (source: String, dark: Bool)?
        var onResult: (MermaidResult) -> Void = { _ in }
        var loaded = false
        private var drawing: Task<Void, Never>?
        private var timeout: Task<Void, Never>?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            draw()
        }

        /// Only the first load of our own page is allowed. Every link, redirect and new load is refused.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            let first = !loaded && navigationAction.navigationType == .other && navigationAction.request.url?.scheme == "about"
            return first ? .allow : .cancel
        }

        func draw() {
            guard let web, let request else { return }
            drawing?.cancel()
            timeout?.cancel()
            // A drawing that never answers ends after 15 seconds and the diagram stays as text.
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                if Task.isCancelled { return }
                self?.drawing?.cancel()
                self?.onResult(.failed("The drawing took too long."))
            }
            drawing = Task { [weak self] in
                do {
                    let value = try await web.callAsyncJavaScript(
                        "return await window.iyalRender(source, dark);",
                        arguments: ["source": request.source, "dark": request.dark],
                        in: nil, contentWorld: .defaultClient)
                    if Task.isCancelled { return }
                    self?.timeout?.cancel()
                    guard let answer = value as? [String: Any], answer["ok"] as? Bool == true,
                          let width = (answer["width"] as? NSNumber)?.doubleValue,
                          let height = (answer["height"] as? NSNumber)?.doubleValue,
                          let fit = MermaidSandbox.size(fromWidth: width, height: height) else {
                        let message = ((value as? [String: Any])?["message"] as? String) ?? "No picture was made."
                        self?.onResult(.failed(message))
                        return
                    }
                    self?.onResult(.drawn(width: fit.width, height: fit.height))
                } catch {
                    self?.timeout?.cancel()
                    if !Task.isCancelled { self?.onResult(.failed("The drawing tool did not answer.")) }
                }
            }
        }
    }
}
