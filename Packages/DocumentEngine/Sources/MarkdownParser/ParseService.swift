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
//   - Ask again: a request that is refused (`.busy`) or an outcome that is no longer the newest must not be
//     forgotten, or the structure stays old until the next edit (Yazhini, M1-18-F1). `waitUntilIdle()` returns
//     when no parse is running, so the editor can loop: analyze, on `.busy` or not newest wait for idle, analyze.
//   - Stalled is visible: `stalledSince` says when a parse passed the watchdog and has not returned (M1-18-F2).
//   - Monitoring only (condition 4): the resident memory of the process is sampled around each parse; the peak is
//     in `peakResidentBytes`. Nothing is limited or killed because of it.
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

    private struct State {
        var lastID: UInt64 = 0
        var running = false
        var stalledSince: ContinuousClock.Instant?
        var idleWaiters: [CheckedContinuation<Void, Never>] = []
        var peakResident: Int = 0
    }
    /// A one shot GCD timer. A dispatch source may be started and cancelled from any thread.
    private final class Watchdog: @unchecked Sendable {
        private let source: DispatchSourceTimer
        init(queue: DispatchQueue, after interval: DispatchTimeInterval, fire: @escaping @Sendable () -> Void) {
            source = DispatchSource.makeTimerSource(queue: queue)
            source.schedule(deadline: .now() + interval)
            source.setEventHandler(handler: fire)
            source.resume()
        }
        func cancel() { source.cancel() }
    }
    /// Lets exactly one of the worker and the watchdog resume the caller.
    private final class Once: Sendable {
        private struct Slot { var done = false; var cont: CheckedContinuation<AnalysisOutcome, Never>?; var early: AnalysisOutcome? }
        private let slot = Mutex(Slot())
        /// Hands over the continuation. If the caller was cancelled before this point, resume it at once.
        func attach(_ c: CheckedContinuation<AnalysisOutcome, Never>, id: UInt64) {
            let early: AnalysisOutcome? = slot.withLock { s in
                if s.done { return s.early }
                s.cont = c
                return nil
            }
            if let early { c.resume(returning: early) }
        }
        /// The first caller wins: resumes the continuation (or remembers the outcome if it is not attached yet).
        func resumeIfFirst(_ outcome: AnalysisOutcome) {
            let c: CheckedContinuation<AnalysisOutcome, Never>? = slot.withLock { s in
                if s.done { return nil }
                s.done = true
                if let c = s.cont { s.cont = nil; return c }
                s.early = outcome
                return nil
            }
            c?.resume(returning: outcome)
        }
    }

    private let queue = DispatchQueue(label: "io.github.rmaheedharan.iyal.parse", qos: .userInitiated)
    /// Where the watchdog timers fire. Separate from the parse queue (a blocked parse must not block its own watchdog).
    private static let watchdogQueue = DispatchQueue(label: "io.github.rmaheedharan.iyal.parse.watchdog", qos: .userInitiated)

    private static func dispatchInterval(_ d: Duration) -> DispatchTimeInterval {
        let (seconds, attoseconds) = d.components
        let nanoseconds = seconds.multipliedReportingOverflow(by: 1_000_000_000)
        if nanoseconds.overflow || seconds < 0 { return seconds < 0 ? .nanoseconds(0) : .seconds(Int(clamping: seconds)) }
        let total = nanoseconds.partialValue.addingReportingOverflow(attoseconds / 1_000_000_000)
        return total.overflow ? .seconds(Int(clamping: seconds)) : .nanoseconds(Int(clamping: total.partialValue))
    }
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
    /// When the running parse passed the watchdog time; nil when nothing is stalled. A parse that never returns
    /// keeps this set for the rest of the run (process isolation is the only real fix).
    public var stalledSince: ContinuousClock.Instant? { state.withLock { $0.stalledSince } }
    /// Highest resident memory of the process seen around a parse, in bytes (0 when it cannot be read). Monitoring only.
    public var peakResidentBytes: Int { state.withLock { $0.peakResident } }

    /// Returns when no parse is running (at once if none is). Use it after a `.busy` outcome or an outcome that is
    /// not the newest, then call `analyze` again with the newest model.
    public func waitUntilIdle() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let idle: Bool = state.withLock { s in
                if !s.running { return true }
                s.idleWaiters.append(cont)
                return false
            }
            if idle { cont.resume() }
        }
    }

    /// Frees the service and wakes everyone who waits for it. Called by the worker when the parse really ended.
    private func finishRun() {
        let waiters: [CheckedContinuation<Void, Never>] = state.withLock { s in
            s.running = false
            s.stalledSince = nil
            if let r = ProcessMemory.residentBytes(), r > s.peakResident { s.peakResident = r }
            defer { s.idleWaiters.removeAll() }
            return s.idleWaiters
        }
        for w in waiters { w.resume() }
    }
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
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<AnalysisOutcome, Never>) in
                once.attach(cont, id: id)
                // The watchdog is a GCD timer, not `Task.sleep`: it must fire on time even when every thread of the Swift
                // concurrency pool is busy (a Task.sleep timer waits for a free pool thread; a busy runner then answered
                // "stalled" seconds late, M1-18-F3).
                let timer = Watchdog(queue: Self.watchdogQueue, after: Self.dispatchInterval(timeout)) { [self] in
                    self.markStalled()
                    once.resumeIfFirst(.tilingOnly(.stalled, requestID: id))
                }
                queue.async { [self, work] in
                    if let r = ProcessMemory.residentBytes() {
                        self.state.withLock { if r > $0.peakResident { $0.peakResident = r } }
                    }
                    let outcome: AnalysisOutcome
                    do { outcome = .mapped(try work(model, includeInlines), requestID: id) }
                    catch { outcome = .tilingOnly(.parserRefused, requestID: id) }
                    timer.cancel()                         // first: an old timer must not mark the next parse as stalled
                    self.finishRun()                       // free the service before the caller wakes up
                    once.resumeIfFirst(outcome)
                }
            }
        } onCancel: {
            // A cancelled caller goes on with the tiling alone at once. The worker still finishes in the background.
            once.resumeIfFirst(.tilingOnly(.stalled, requestID: id))
        }
    }

    private func markStalled() {
        state.withLock { if $0.running, $0.stalledSince == nil { $0.stalledSince = .now } }
    }
}
