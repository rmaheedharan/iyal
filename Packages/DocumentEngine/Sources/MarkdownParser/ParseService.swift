// M1-18 (DR-K8-PARSER-003 condition 3): the runtime rules for parsing in the product.
//
//   - Serial executor: every parse runs on one private serial queue, one at a time.
//   - Never on the main actor: the parse is not run on the caller's thread. A caller on the main actor only
//     suspends.
//   - Try-lock, not a queue: while a parse is running (or has stalled) a new request is answered at once with
//     `.tilingOnly(.busy)`. The editor asks again when it has something newer to show. Requests never pile up.
//   - Watchdog: if the parse takes longer than `timeout`, the caller gets `.tilingOnly(.stalled)` and goes on
//     with the tiling alone. The C parser cannot be interrupted, so the worker finishes in the background; only
//     then does the service accept a new request.
//   - Newest wins: every outcome carries the id of its request. `isNewest(_:)` tells the caller whether a newer
//     request was made since; a caller drops an outcome that is not the newest.
//   - "Tiling only" is a normal, safe outcome: the tiling layer owns every byte, so nothing is lost and no edit
//     is blocked. The parser only adds structure on top.
// The parse result is a value (`MappedDocument`), so nothing shared crosses threads.

import Foundation
import Synchronization

public enum AnalysisLimit: String, Sendable, Equatable {
    /// Another parse is still running. Ask again later.
    case busy
    /// The parse took longer than the watchdog time. The worker is still running.
    case stalled
    /// The parser refused the input (too large, too deep, internal failure).
    case parserRefused
    /// The document is read only (not UTF-8), so no structure is claimed.
    case readOnlyDocument
}

public enum AnalysisOutcome: Sendable {
    case mapped(MappedDocument, requestID: UInt64)
    case tilingOnly(AnalysisLimit, requestID: UInt64)

    public var requestID: UInt64 {
        switch self {
        case .mapped(_, let id), .tilingOnly(_, let id): return id
        }
    }
}

public final class ParseService: Sendable {
    typealias Work = @Sendable (SourceModel, Bool) throws -> MappedDocument

    private struct State { var lastID: UInt64 = 0; var running = false }
    /// Lets exactly one of the worker and the watchdog resume the caller.
    private final class Once: Sendable {
        private let done = Mutex(false)
        func claim() -> Bool { done.withLock { let first = !$0; $0 = true; return first } }
    }

    private let queue = DispatchQueue(label: "io.github.rmaheedharan.iyal.parse", qos: .userInitiated)
    private let state = Mutex(State())
    private let work: Work
    private let timeout: Duration

    public convenience init(timeout: Duration = .seconds(2)) {
        self.init(timeout: timeout, work: { model, inlines in try model.mapped(includeInlines: inlines) })
    }

    init(timeout: Duration, work: @escaping Work) {
        self.timeout = timeout
        self.work = work
    }

    /// True while a parse is running or stalled.
    public var isBusy: Bool { state.withLock { $0.running } }
    public var latestRequestID: UInt64 { state.withLock { $0.lastID } }
    public func isNewest(_ outcome: AnalysisOutcome) -> Bool { outcome.requestID == latestRequestID }

    public func analyze(_ model: SourceModel, includeInlines: Bool = false) async -> AnalysisOutcome {
        let (id, accepted): (UInt64, Bool) = state.withLock { s in
            s.lastID += 1
            if s.running || model.isReadOnly { return (s.lastID, false) }
            s.running = true
            return (s.lastID, true)
        }
        guard accepted else { return .tilingOnly(model.isReadOnly ? .readOnlyDocument : .busy, requestID: id) }

        let once = Once()
        return await withCheckedContinuation { (cont: CheckedContinuation<AnalysisOutcome, Never>) in
            let timer = Task { [timeout] in
                try? await Task.sleep(for: timeout)
                if !Task.isCancelled, once.claim() { cont.resume(returning: .tilingOnly(.stalled, requestID: id)) }
            }
            queue.async { [self, work] in
                let outcome: AnalysisOutcome
                do { outcome = .mapped(try work(model, includeInlines), requestID: id) }
                catch { outcome = .tilingOnly(.parserRefused, requestID: id) }
                self.state.withLock { $0.running = false }     // free the service before the caller wakes up
                timer.cancel()
                if once.claim() { cont.resume(returning: outcome) }
            }
        }
    }
}
