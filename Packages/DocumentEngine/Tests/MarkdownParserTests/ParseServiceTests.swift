// covers: AC-NFR-004 (partial: the runtime rules of DR-K8-PARSER-003 condition 3; the parser never runs on the main thread, a slow parse cannot block typing, and a stalled parse falls back to the tiling)
import Foundation
import Synchronization
import Testing
@testable import MarkdownParser

@Suite struct ParseServiceTests {
    func model(_ s: String) -> SourceModel { SourceModel(bytes: Array(s.utf8)) }

    /// A parse that waits until `release` is signalled, and signals `started` when it begins.
    final class Gate: Sendable {
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let ranOnMainThread = Mutex(false)
    }

    func waitUntil(_ cond: @Sendable () -> Bool, seconds: Double = 10) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !cond() {
            guard ContinuousClock.now < end else { Issue.record("condition not reached"); return }
            await pause(milliseconds: 10)
        }
    }

    /// A pause that does not need a free thread of the Swift concurrency pool to start counting (M1-18-F4): a GCD timer
    /// wakes the caller. `Task.sleep` waits for a pool thread, and on a busy runner it came back seconds late.
    func pause(milliseconds: Int) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(milliseconds)) { cont.resume() }
        }
    }

    @Test func theRealParseMatchesTheDirectOne() async throws {
        let m = model("# Title\n\nSome *text*.\n\n- a\n- b\n")
        let service = ParseService()
        let outcome = await service.analyze(m)
        guard case .mapped(let doc, let id) = outcome else { Issue.record("expected mapped, got \(outcome)"); return }
        #expect(id == 1); #expect(service.isNewest(outcome)); #expect(!service.isBusy)
        #expect(doc.totalNodeCount == (try m.mapped()).totalNodeCount)
    }

    @Test func theWorkNeverRunsOnTheMainThread() async throws {
        let seen = Mutex<Bool?>(nil)
        let service = ParseService(timeout: .seconds(5)) { m, i in
            seen.withLock { $0 = Thread.isMainThread }
            return try m.mapped(includeInlines: i)
        }
        _ = await MainActor.run { }                       // make sure the test itself may be on the main actor
        let outcome = await service.analyze(model("text\n"))
        guard case .mapped = outcome else { Issue.record("expected mapped"); return }
        #expect(seen.withLock { $0 } == false)
    }

    @Test func aRequestWhileAParseRunsIsAnsweredBusyAtOnce() async throws {
        let gate = Gate()
        let service = ParseService(timeout: .seconds(30)) { m, i in
            gate.started.signal(); gate.release.wait()
            return try m.mapped(includeInlines: i)
        }
        let first = Task { await service.analyze(self.model("one\n")) }
        try await waitUntil { service.isBusy }
        let second = await service.analyze(model("two\n"))
        guard case .tilingOnly(.busy, let id2) = second else { Issue.record("expected busy, got \(second)"); return }
        #expect(id2 == 2)
        gate.release.signal(); gate.release.signal()      // one for the first parse, one for the third
        let firstOutcome = await first.value
        guard case .mapped = firstOutcome else { Issue.record("expected mapped"); return }
        #expect(!service.isNewest(firstOutcome))          // request 2 was made after request 1: the caller drops it
        #expect(service.isNewest(second))
        let third = await service.analyze(model("three\n"))
        guard case .mapped = third else { Issue.record("expected mapped after the first finished, got \(third)"); return }
    }

    @Test func aStalledParseFallsBackToTilingThenTheServiceRecovers() async throws {
        let gate = Gate()
        let service = ParseService(timeout: .milliseconds(100)) { m, i in
            gate.started.signal(); gate.release.wait()
            return try m.mapped(includeInlines: i)
        }
        let start = ContinuousClock.now
        let stalled = await service.analyze(model("slow\n"))
        guard case .tilingOnly(.stalled, _) = stalled else { Issue.record("expected stalled, got \(stalled)"); return }
        // The time the watchdog fired, not the time this task got a thread again: on a busy runner the awaiting task can
        // wait seconds for a thread of the concurrency pool (that failed a Mac run with 6.09 s, M1-18-F3).
        let firedAt = try #require(service.stalledSince)
        #expect(firedAt - start < .seconds(5))
        #expect(service.isBusy)                            // the worker is still inside the C call
        guard case .tilingOnly(.busy, _) = await service.analyze(model("more\n")) else { Issue.record("expected busy"); return }
        gate.release.signal()
        try await waitUntil { !service.isBusy }
        let after = await service.analyze(model("after\n"))
        if case .tilingOnly(.stalled, _) = after { gate.release.signal() }   // a new slow parse; let it end
        else { guard case .mapped = after else { Issue.record("expected mapped, got \(after)"); return } }
    }

    /// M1-18-F3: the watchdog must not depend on a free thread of the Swift concurrency pool. This blocks every pool thread
    /// for 0.7 s and watches `stalledSince` from a plain thread: the watchdog (100 ms) must mark the stall long before.
    @Test func theWatchdogFiresEvenWhenEveryConcurrencyThreadIsBusy() async throws {
        let gate = Gate()
        let service = ParseService(timeout: .milliseconds(100)) { m, i in
            gate.started.signal(); gate.release.wait()
            return try m.mapped(includeInlines: i)
        }
        let caller = Task { await service.analyze(self.model("slow\n")) }
        try await waitUntil { service.isBusy }
        let blockers = (0..<ProcessInfo.processInfo.activeProcessorCount * 2 + 2).map { _ in Task { _ = usleep(700_000) } }
        let seen = Mutex<Double?>(nil)
        let begin = ContinuousClock.now
        // A plain thread watches, so the watching itself does not need a thread of the concurrency pool.
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Thread.detachNewThread {
                while ContinuousClock.now - begin < .seconds(0.6) {
                    if service.stalledSince != nil {
                        seen.withLock { $0 = (ContinuousClock.now - begin) / .seconds(1) }
                        break
                    }
                    usleep(5_000)
                }
                done.resume()
            }
        }
        gate.release.signal()
        for b in blockers { await b.value }
        _ = await caller.value
        let elapsed = seen.withLock { $0 }
        #expect(elapsed != nil)
        #expect((elapsed ?? 99) < 0.5)
    }

    @Test func waitUntilIdleReturnsAtOnceWhenFreeAndAfterTheParseWhenBusy() async throws {
        let free = ParseService()
        await free.waitUntilIdle()                          // nothing running: returns at once
        let gate = Gate()
        let service = ParseService(timeout: .seconds(30)) { m, i in
            gate.started.signal(); gate.release.wait()
            return try m.mapped(includeInlines: i)
        }
        let first = Task { await service.analyze(self.model("one\n")) }
        try await waitUntil { service.isBusy }
        guard case .tilingOnly(.busy, _) = await service.analyze(model("two\n")) else { Issue.record("expected busy"); return }
        let woke = Mutex(false)
        let waiter = Task { await service.waitUntilIdle(); woke.withLock { $0 = true } }
        await pause(milliseconds: 100)
        #expect(!woke.withLock { $0 })                      // still parsing: the waiter sleeps
        gate.release.signal()
        _ = await first.value
        await waiter.value
        #expect(woke.withLock { $0 })
        #expect(!service.isBusy)
    }

    @Test func aStalledParseIsVisibleUntilItReturns() async throws {
        let gate = Gate()
        let service = ParseService(timeout: .milliseconds(50)) { m, i in
            gate.started.signal(); gate.release.wait()
            return try m.mapped(includeInlines: i)
        }
        #expect(service.stalledSince == nil)
        guard case .tilingOnly(.stalled, _) = await service.analyze(model("slow\n")) else { Issue.record("expected stalled"); return }
        #expect(service.stalledSince != nil)
        gate.release.signal()
        try await waitUntil { !service.isBusy }
        #expect(service.stalledSince == nil)
    }

    @Test func aCancelledCallerReturnsAtOnceWithTilingOnly() async throws {
        let gate = Gate()
        let service = ParseService(timeout: .seconds(60)) { m, i in
            gate.started.signal(); gate.release.wait()
            return try m.mapped(includeInlines: i)
        }
        let caller = Task { await service.analyze(self.model("slow\n")) }
        try await waitUntil { service.isBusy }
        // The property is "the caller does not wait for the worker", not "the awaiting task gets a thread within N seconds":
        // on a busy runner a woken task can wait seconds for a pool thread (that failed a Mac run with 6.08 s, M1-18-F4).
        // So the worker is held until the caller has its outcome. A plain GCD timer frees it after 60 s only so that a
        // real hang ends the test; if that timer ever fires, the caller waited for the worker and the test fails.
        let netFired = Mutex(false)
        let safetyNet = DispatchWorkItem { netFired.withLock { $0 = true }; gate.release.signal() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: safetyNet)
        caller.cancel()
        let outcome = await caller.value
        safetyNet.cancel()
        #expect(!netFired.withLock { $0 })                   // the worker was still blocked when the caller got its outcome
        guard case .tilingOnly = outcome else { Issue.record("expected tilingOnly, got \(outcome)"); return }
        #expect(service.isBusy)                              // the worker is still inside the call
        gate.release.signal()
        try await waitUntil { !service.isBusy }
    }

    @Test func theResidentMemoryPeakIsRecordedForMonitoring() async throws {
        let service = ParseService()
        #expect(service.peakResidentBytes == 0)
        _ = await service.analyze(model("# a\n"))
        #expect(service.peakResidentBytes > 0)               // monitoring only: nothing is limited
    }

    @Test func refusedInputAndReadOnlyDocumentsFallBackToTiling() async throws {
        let service = ParseService()
        let big = SourceModel(bytes: [UInt8](repeating: 0x61, count: 2 * 1024 * 1024 + 10))
        guard case .tilingOnly(.parserRefused, _) = await service.analyze(big) else { Issue.record("expected parserRefused"); return }
        #expect(!service.isBusy)
        let bad = SourceModel(bytes: [0x61, 0xE9, 0x0A])
        guard case .tilingOnly(.readOnlyDocument, _) = await service.analyze(bad) else { Issue.record("expected readOnlyDocument"); return }
        guard case .mapped = await service.analyze(model("fine\n")) else { Issue.record("service should still work"); return }
    }
}
