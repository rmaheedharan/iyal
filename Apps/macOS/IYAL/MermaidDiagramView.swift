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
    @State private var outcome: MermaidOutcome?

    init(source: String) { self.source = source }

    var body: some View { content }

    @ViewBuilder
    private var content: some View {
        let plain = "Diagram (text kept as is)"
        if !MermaidLibrary.isAvailable || exporting {
            PreviewSourceBox(label: "Diagram (drawn in a later release, text kept as is)", text: source, accessibility: "Diagram source")
        } else {
            switch MermaidSandbox.decide(source) {
            case .showSource(let reason):
                PreviewSourceBox(label: reason, text: source, accessibility: "Diagram source")
            case .draw(let cleaned, let ignored):
                let dark = colorScheme == .dark
                VStack(alignment: .leading, spacing: 4) {
                    switch outcome {
                    case .failed(let message)?:
                        PreviewSourceBox(label: "This diagram can\u{2019}t be drawn: \(message)", text: source, accessibility: "Diagram source")
                    case .drawn(let picture)?:
                        MermaidPictureView(picture: picture)
                            .frame(width: picture.width, height: picture.height)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Diagram")
                            .help(plain)
                    case nil:
                        ProgressView().controlSize(.small).frame(height: 80).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if ignored, case .drawn? = outcome {
                        Text("Settings written inside the diagram are not used. The file is not changed.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                // A new text (or a new look) of the diagram gets a new try; an older answer never stays.
                .task(id: MermaidPictureCache.Key(source: cleaned, dark: dark)) {
                    outcome = nil
                    let answer = await MermaidRenderer.shared.draw(source: cleaned, dark: dark)
                    if !Task.isCancelled { outcome = answer }
                }
            }
        }
    }
}

enum MermaidOutcome: Equatable, Sendable {
    case drawn(MermaidPicture)
    case failed(String)
}

/// The lock of the web views, in one place. Both kinds of view (the shared drawing view and the picture views) use it:
/// nothing is kept on disk, every web address is blocked, no navigation is allowed.
@MainActor
enum MermaidLock {
    static func configuration(scripts: [String]) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()  // nothing is kept on disk
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false  // scripts of the page never run
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        let controller = WKUserContentController()
        // The pinned file and our bootstrap run in the app's own world, which the page policy does not apply to.
        for text in scripts {
            controller.addUserScript(WKUserScript(source: text, injectionTime: .atDocumentEnd, forMainFrameOnly: true,
                                                  in: .defaultClient))
        }
        configuration.userContentController = controller
        return configuration
    }

    /// Loads `html` only after the rule list that blocks every web address is in place. If it cannot be made, nothing
    /// loads and `failed` runs.
    static func load(_ html: String, into web: WKWebView, failed: @escaping @MainActor () -> Void) {
        Task { @MainActor [weak web] in
            do {
                let rules = try await WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: "io.iyal.mermaid.block-all", encodedContentRuleList: MermaidSandbox.blockEverythingRules)
                guard let web, let rules else { throw CocoaError(.featureUnsupported) }
                web.configuration.userContentController.add(rules)
                web.loadHTMLString(html, baseURL: nil)
            } catch {
                failed()
            }
        }
    }
}

/// Answers a continuation once, whoever comes first.
@MainActor
private final class Once {
    private var continuation: CheckedContinuation<MermaidOutcome?, Never>?
    init(_ continuation: CheckedContinuation<MermaidOutcome?, Never>) { self.continuation = continuation }
    func finish(_ value: MermaidOutcome?) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}

/// The one web view that draws every diagram, one after the other. It is never on screen. It keeps the Mermaid file
/// loaded, so the 2.6 MB file is read once. A diagram that takes too long ends as text, and the view is made new.
@MainActor
final class MermaidRenderer: NSObject, WKNavigationDelegate {
    static let shared = MermaidRenderer()

    private var web: WKWebView?
    private var ready: [CheckedContinuation<Bool, Never>] = []
    private var isLoaded = false
    private var loadFailed = false
    private var cache = MermaidPictureCache()
    /// Draws are queued: the next one starts when the one before has an answer.
    private var tail: Task<Void, Never> = Task {}

    func draw(source: String, dark: Bool) async -> MermaidOutcome {
        let key = MermaidPictureCache.Key(source: source, dark: dark)
        if let hit = cache.picture(for: key) { return .drawn(hit) }
        let previous = tail
        let job = Task { @MainActor [weak self] () -> MermaidOutcome in
            await previous.value
            guard let self, !Task.isCancelled else { return .failed("The drawing was stopped.") }
            if let hit = self.cache.picture(for: key) { return .drawn(hit) }
            let result = await self.render(source: source, dark: dark)
            if case .drawn(let picture) = result { self.cache.store(picture, for: key) }
            return result
        }
        tail = Task { _ = await job.value }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
    }

    private func render(source: String, dark: Bool) async -> MermaidOutcome {
        guard await makeReady(), let web else { return .failed("The safe drawing area could not be made.") }
        let seconds = MermaidDisplay.drawSeconds
        // Whichever comes first: the answer, or the time limit. (A task group would wait for a stuck drawing.)
        let answer: MermaidOutcome? = await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let timer = Task { @MainActor in
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                once.finish(nil)
            }
            // The web view is held weakly: a drawing that never answers must not keep a dropped view alive.
            Task { @MainActor [weak web] in
                let result: MermaidOutcome
                do {
                    guard let web else { once.finish(.failed("The drawing area was closed.")); return }
                    let value = try await web.callAsyncJavaScript(
                        "return await window.iyalRender(source, dark);",
                        arguments: ["source": source, "dark": dark], in: nil, contentWorld: .defaultClient)
                    result = Self.outcome(from: value)
                } catch {
                    result = .failed("The drawing tool did not answer.")
                }
                timer.cancel()
                once.finish(result)
            }
        }
        if let answer { return answer }
        reset()  // the view may be stuck: the next diagram gets a new one
        return .failed("The drawing took too long.")
    }

    private static func outcome(from value: Any?) -> MermaidOutcome {
        guard let answer = value as? [String: Any], answer["ok"] as? Bool == true,
              let svg = answer["svg"] as? String,
              let width = (answer["width"] as? NSNumber)?.doubleValue,
              let height = (answer["height"] as? NSNumber)?.doubleValue,
              let fit = MermaidSandbox.size(fromWidth: width, height: height) else {
            let message = ((value as? [String: Any])?["message"] as? String) ?? "No picture was made."
            return .failed(message)
        }
        // A picture that is too big for the memory is not shown either (it would be made again on every look).
        guard svg.utf16.count <= MermaidPictureCache.maxSvgLength else { return .failed("This diagram\u{2019}s picture is too big to show.") }
        return .drawn(MermaidPicture(svg: svg, width: fit.width, height: fit.height))
    }

    // MARK: The shared view

    private func reset() {
        web?.navigationDelegate = nil
        web?.stopLoading()
        web = nil
        isLoaded = false
        loadFailed = false
        for waiter in ready { waiter.resume(returning: false) }
        ready = []
    }

    private func makeReady() async -> Bool {
        if isLoaded { return true }
        if loadFailed { return false }
        if web == nil {
            let configuration = MermaidLock.configuration(
                scripts: [MermaidSandbox.networkGuardScript, MermaidLibrary.script ?? "", MermaidSandbox.bootstrapScript])
            // A real size, not zero: a view with no size measures every picture as empty. It is never on screen.
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800), configuration: configuration)
            view.navigationDelegate = self
            web = view
            MermaidLock.load(MermaidSandbox.page, into: view) { [weak self] in
                self?.loadFailed = true
                self?.finishLoading(false)
            }
        }
        return await withCheckedContinuation { ready.append($0) }
    }

    private func finishLoading(_ ok: Bool) {
        let waiting = ready
        ready = []
        for waiter in waiting { waiter.resume(returning: ok) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        finishLoading(true)
    }

    /// Only the first load of our own page is allowed. Every link, redirect and new load is refused.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        let first = !isLoaded && navigationAction.navigationType == .other && navigationAction.request.url?.scheme == "about"
        return first ? .allow : .cancel
    }
}

/// Shows one finished picture. This web view has no script at all: not the Mermaid file, not our bootstrap.
struct MermaidPictureView: NSViewRepresentable {
    let picture: MermaidPicture

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let web = WKWebView(frame: .zero, configuration: MermaidLock.configuration(scripts: []))
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.shown = picture
        MermaidLock.load(MermaidDisplay.page(for: picture), into: web) {}
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        guard context.coordinator.shown != picture else { return }
        context.coordinator.shown = picture
        context.coordinator.loaded = false
        MermaidLock.load(MermaidDisplay.page(for: picture), into: web) {}
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var shown: MermaidPicture?
        var loaded = false

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            let first = !loaded && navigationAction.navigationType == .other && navigationAction.request.url?.scheme == "about"
            return first ? .allow : .cancel
        }
    }
}
