// MMD-DRAW-1 (MMD-RENDER-001): a Mermaid flowchart drawn in the preview, in a locked web view. The rules are in
// `MermaidSandbox` (tested on Linux). The pinned Mermaid file is only used when it is in the app AND its SHA-256
// is the pinned one below; until the owner has approved the dependency (MMD-RENDER-001) there is no file, and the
// preview keeps showing the diagram's text, as before.
import CryptoKit
import SwiftUI
import WebKit

enum MermaidLibrary {
    /// SHA-256 of `Resources/Mermaid/mermaid.min.js`, set when the pinned file is added. nil: no file is trusted.
    static let pinnedSHA256: String? = nil

    /// The text of the pinned file, or nil when it is missing or is not the pinned one.
    static let script: String? = {
        guard let pinned = pinnedSHA256,
              let url = Bundle.main.url(forResource: "mermaid.min", withExtension: "js"),
              let data = try? Data(contentsOf: url),
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == pinned,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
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
        for text in [MermaidLibrary.script ?? "", MermaidSandbox.bootstrapScript] {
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
        web.loadHTMLString(MermaidSandbox.page, baseURL: nil)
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
            drawing = Task { [weak self] in
                do {
                    let value = try await web.callAsyncJavaScript(
                        "return await window.iyalRender(source, dark);",
                        arguments: ["source": request.source, "dark": request.dark],
                        in: nil, contentWorld: .defaultClient)
                    if Task.isCancelled { return }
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
                    if !Task.isCancelled { self?.onResult(.failed("The drawing tool did not answer.")) }
                }
            }
        }
    }
}
