// MMD-DRAW-1 (MMD-RENDER-001, CORE1-MMD-001, DIAG-UX-003, FR-DIAG-004, SEC-005): the rules around drawing a Mermaid
// flowchart in the preview with a pinned, offline Mermaid file inside a locked web view. Plain values only (no UI, no
// files), so the rules are tested on Linux. The web view itself is `MermaidDiagramView`.
//
// Layers of the lock: (1) the page has `script-src 'none'` and `default-src 'none'`, so nothing in the page runs and
// nothing is loaded; (2) the pinned Mermaid file and `bootstrapScript` are added by the app as user scripts, which the
// page policy does not apply to; (3) Mermaid runs with `securityLevel: 'strict'`; (4) the web view refuses every
// navigation and every new window, and keeps no data on disk; (5) settings written inside the diagram (`%%{...}%%`
// and a front matter block) are cut off before drawing, so a diagram can never change the lock. The file is not changed.
import Foundation

enum MermaidSandbox {
    /// Above this many UTF-16 units the diagram is shown as source.
    static let maxUnits = 100_000
    /// DIAG-UX-003: more lines than this (about 200 nodes) shows the source with a note.
    static let maxLines = 400

    enum Decision: Equatable, Sendable {
        /// Draw `source` (settings cut off). `ignoredSettings` is true when something was cut off.
        case draw(source: String, ignoredSettings: Bool)
        /// Keep showing the source, with this reason under it.
        case showSource(reason: String)
    }

    static func decide(_ source: String) -> Decision {
        if source.utf16.count > maxUnits { return .showSource(reason: "This diagram is too big to draw. The text is kept as it is.") }
        let (cleaned, ignored) = removingSettings(source)
        let lines = cleaned.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count > maxLines { return .showSource(reason: "This diagram is too big to draw. The text is kept as it is.") }
        guard let first = lines.first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("%%") }) else {
            return .showSource(reason: "This diagram is empty.")
        }
        let word = first.trimmingCharacters(in: .whitespaces).prefix { !$0.isWhitespace && $0 != ";" }
        guard word == "flowchart" || word == "graph" else {
            return .showSource(reason: "Only flowcharts are drawn for now. The text is kept as it is.")
        }
        return .draw(source: cleaned, ignoredSettings: ignored)
    }

    /// The diagram without its settings: a leading `---` ... `---` block and `%%{ ... }%%` directives (also over several lines).
    static func removingSettings(_ source: String) -> (text: String, removed: Bool) {
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var removed = false
        if let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---",
           let close = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            lines.removeSubrange(0...close)
            removed = true
        }
        var kept: [String] = []
        var inDirective = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if inDirective {
                removed = true
                if trimmed.contains("}%%") { inDirective = false }
                continue
            }
            if trimmed.hasPrefix("%%{") {
                removed = true
                if !trimmed.contains("}%%") { inDirective = true }
                continue
            }
            kept.append(line)
        }
        return (kept.joined(separator: "\n"), removed)
    }

    /// The Content Security Policy of the page: nothing runs, nothing is loaded. Styles written by Mermaid inside the SVG
    /// need `style-src 'unsafe-inline'`; they cannot load anything because `default-src` is 'none'.
    static let contentSecurityPolicy =
        "default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; "
        + "connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"

    /// The page the web view loads (with no base URL). It holds only an empty box; the app adds the scripts.
    static let page: String =
        "<!DOCTYPE html><html><head><meta charset=\"utf-8\">"
        + "<meta http-equiv=\"Content-Security-Policy\" content=\"\(contentSecurityPolicy)\">"
        + "<style>html,body{margin:0;padding:0;background:transparent}#out{display:inline-block}</style>"
        + "</head><body><div id=\"out\"></div></body></html>"

    /// Added by the app as a user script after the pinned Mermaid file. `iyalRender(source, dark)` draws the diagram into
    /// `#out` and answers `{ok, width, height}` or `{ok:false, message}`. The source is passed as an argument, never
    /// put together into script text.
    static let bootstrapScript = """
    window.iyalRender = async function (source, dark) {
      try {
        mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', theme: dark ? 'dark' : 'default',
                             flowchart: { htmlLabels: false }, maxTextSize: \(maxUnits), maxEdges: 600 });
        const drawn = await mermaid.render('iyal-diagram', source);
        const out = document.getElementById('out');
        out.innerHTML = drawn.svg;
        const svg = out.querySelector('svg');
        if (!svg) { return { ok: false, message: 'No picture was made.' }; }
        const box = svg.getBoundingClientRect();
        const markup = svg.outerHTML;
        out.innerHTML = '';
        return { ok: true, width: Math.ceil(box.width), height: Math.ceil(box.height), svg: markup };
      } catch (e) {
        return { ok: false, message: String((e && e.message) || e).slice(0, 300) };
      }
    };
    """

    /// Runs before the Mermaid file in the same world: every way to reach the network or open a window is cut, so even a
    /// fault inside the pinned file cannot send anything out. (User scripts are not held back by the page policy.)
    static let networkGuardScript = """
    (function () {
      const off = function () { throw new Error('The network is off.'); };
      window.fetch = off; window.XMLHttpRequest = off; window.WebSocket = off; window.EventSource = off;
      window.open = off; window.importScripts = off;
      if (navigator.sendBeacon) { navigator.sendBeacon = off; }
    })();
    """

    /// A content rule list for the web view: every web address (http, https, ws, wss) is blocked at the network layer.
    static let blockEverythingRules =
        "[{\"trigger\":{\"url-filter\":\"^(https?|wss?|ftp)://\"},\"action\":{\"type\":\"block\"}}]"

    /// What the picture's size answer means. Anything odd is an error (never a huge view).
    static func size(fromWidth width: Double, height: Double) -> (width: Double, height: Double)? {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        return (min(width, 20_000), min(height, 20_000))
    }
}
