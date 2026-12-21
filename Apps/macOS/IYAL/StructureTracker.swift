// M1-21 (board rows M1-18-F1 and M1-21-N): keeps the document structure up to date while the user types.
//
// `ParseService` answers at once with `.busy` while another parse runs, and it drops an answer that is not the
// newest. Nobody asks again for the service, so the editor must: after every outcome that is `.busy` or not
// newest, ask again with the latest text, a little later, until the newest text has an answer (or the service
// reports a limit it cannot get past: stalled, refused, read only). Typing is never blocked by any of this; the
// tiling layer owns every byte, structure is only extra.
//
// The tiling and the parse run off the main actor. Only the small bookkeeping runs here.
import Foundation
import MarkdownParser

/// What the tracker needs from the parse service. Tests give a scripted one.
struct StructureAnalyzer: Sendable {
    var analyze: @Sendable (SourceModel) async -> AnalysisOutcome
    var isNewest: @Sendable (AnalysisOutcome) -> Bool

    static func live(_ service: ParseService = ParseService()) -> StructureAnalyzer {
        StructureAnalyzer(analyze: { await service.analyze($0) }, isNewest: { service.isNewest($0) })
    }
}

@MainActor
final class StructureTracker {
    /// How long to wait after the last change before the first request.
    static let defaultDebounce: Duration = .milliseconds(400)
    /// How long to wait before asking again after `.busy` or a result that was not the newest.
    static let defaultRetryDelay: Duration = .milliseconds(150)
    /// Stops a service that never becomes free from being asked for ever (a stalled C parse ends in the background).
    static let maxRetries = 200

    /// The latest structure of the text that was current when the parse began.
    private(set) var structure: MappedDocument?
    /// The reason the latest request ended without structure, if it did (tiling only).
    private(set) var limit: AnalysisLimit?
    /// Number of requests sent to the analyzer (tests read it).
    private(set) var requestCount = 0
    /// Called on the main actor when a result is final for the text that was parsed: the structure and that text,
    /// or nil structure when the service reached a limit (the editor then shows plain text). Styling uses it (M1-21).
    var onResult: (@MainActor (MappedDocument?, String) -> Void)?
    /// The loop in progress; tests await it.
    private(set) var task: Task<Void, Never>?

    private let analyzer: StructureAnalyzer
    private let debounce: Duration
    private let retryDelay: Duration
    private var text = ""
    private var revision = 0

    init(analyzer: StructureAnalyzer = .live(), debounce: Duration = defaultDebounce,
         retryDelay: Duration = defaultRetryDelay) {
        self.analyzer = analyzer
        self.debounce = debounce
        self.retryDelay = retryDelay
    }

    /// The text changed (typing, a file opened or reloaded). One loop runs at a time and always uses the latest text.
    func textChanged(_ newText: String) {
        text = newText
        revision += 1
        if task == nil { task = Task { [weak self] in await self?.run() } }
    }

    private func run() async {
        defer { task = nil }
        try? await Task.sleep(for: debounce)
        var retries = 0
        while !Task.isCancelled {
            let asked = revision
            let snapshot = text
            requestCount += 1
            let analyzer = analyzer
            // Building the model scans the whole text, so it happens off the main actor.
            let outcome = await Task.detached(priority: .userInitiated) {
                await analyzer.analyze(SourceModel(bytes: Array(snapshot.utf8)))
            }.value
            let fresh = asked == revision && analyzer.isNewest(outcome)
            switch outcome {
            case .mapped(let document, _):
                if fresh { structure = document; limit = nil; onResult?(document, snapshot); return }
            case .tilingOnly(let why, _):
                if why == .busy {
                    break   // ask again below
                }
                if fresh { structure = nil; limit = why; onResult?(nil, snapshot); return }
            }
            // `.busy`, not the newest, or the text changed meanwhile: ask again with the latest text.
            retries += 1
            if retries > Self.maxRetries { structure = nil; limit = .busy; onResult?(nil, text); return }   // gave up: say so
            // Still typing: wait for a pause. Otherwise the service was busy: a short wait.
            try? await Task.sleep(for: asked != revision ? debounce : retryDelay)
        }
    }
}
