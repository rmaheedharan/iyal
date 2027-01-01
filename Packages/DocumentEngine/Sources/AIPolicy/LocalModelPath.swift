// FR-AI-001, FR-AI-006, AC-AI-004, AC-AI-005, AC-AI-011, AC-SEC-004, AI-LOCAL-FIRST-001 (AI-1): the request path of a local
// model, with no key. One provider-neutral interface (`AIModelProvider`); the policy decides first (`RoutingPolicy`); the
// answer comes back as bounded bytes that `AIEdits` reads into typed edit proposals. Model output is untrusted: it has a size
// cap, and nothing here writes a document.
//
// Rules this file keeps (and `LocalModelPathTests` checks):
//   - Only a local provider runs here. A remote provider is refused before it is called. There is no remote provider, no
//     fallback setting and no ticket in this path, so a local request that fails can only end with an error (AI-LOCAL-FIRST-001).
//   - Whether a provider is local follows from its endpoint (`ProviderEndpoint`: on the device, a socket file, a literal loopback
//     address), never from its name.
//   - A request that is stopped, too big, or failed returns an error and no bytes. The caller's document is never touched.

import Foundation

/// What is asked of the model. Only the text; scope and size are decided before this is built.
public struct AIPrompt: Sendable, Equatable {
    public let system: String
    public let user: String
    public init(system: String, user: String) { self.system = system; self.user = user }
    public var byteCount: Int { system.utf8.count + user.utf8.count }
}

/// A model the app can ask, local or remote. The adapter for a real engine (Apple's on-device model, a program on a
/// loopback address) is made against this and is not part of AI-1.
public protocol AIModelProvider: Sendable {
    var provider: AIProvider { get }
    /// The answer as a stream of text pieces. The stream ends when the answer is complete, or throws.
    func send(_ prompt: AIPrompt) -> AsyncThrowingStream<String, Error>
}

public enum AIRunError: Error, Sendable, Equatable {
    /// The provider is not local. It was not called.
    case notLocal(providerName: String)
    /// The policy said stop (for example the local model is not ready). Nothing was sent anywhere.
    case refused(reason: String)
    /// The model failed. What the model or its adapter said is never shown (it can hold anything); see `message`.
    case providerFailed
    /// The model took too long: the whole request, or the time between two pieces.
    case timedOut
    /// The answer grew past the limit and was cut off. No part of it is returned.
    case outputTooLarge(limit: Int)
    /// The prompt is bigger than the scope allows.
    case promptTooLarge(limit: Int)
    /// The person stopped the request. No part of the answer is returned.
    case cancelled
}

extension AIRunError {
    /// Fixed words for the person (AI-1-F4). Nothing from the model or from a provider's error text is in them.
    public var message: String {
        switch self {
        case .notLocal(let name): return "\(DisplayText.safe(name)) is not a local model. Nothing was sent."
        case .refused(let reason): return reason
        case .providerFailed: return "The local model could not answer. Nothing was sent to a remote provider."
        case .timedOut: return "The local model did not answer in time. Nothing was sent to a remote provider."
        case .outputTooLarge: return "The local model's answer was too long and was not used."
        case .promptTooLarge: return "There is too much text to send to the local model."
        case .cancelled: return "The request was stopped."
        }
    }
}

public struct LocalModelRunner: Sendable {
    /// The same limit as `EditProposal.maxOutputBytes` (1 MiB); a longer answer is refused before it is read as edits.
    public static let maxOutputBytes = 1024 * 1024
    public static let maxPromptBytes = 8 * 1024 * 1024

    /// The whole request, the wait for the FIRST piece (a local model may still be loading), and the time between two later pieces
    /// (a model that sends one piece an hour is stopped).
    public static let defaultTotalSeconds: Double = 120
    public static let defaultFirstPieceSeconds: Double = 90
    public static let defaultIdleSeconds: Double = 30

    public let model: any AIModelProvider
    public let maxOutputBytes: Int
    public let totalSeconds: Double
    public let idleSeconds: Double
    public let firstPieceSeconds: Double

    /// `maxOutputBytes` can only make the limit smaller, never bigger than 1 MiB (AI-1-F1).
    public init(model: any AIModelProvider, maxOutputBytes: Int = LocalModelRunner.maxOutputBytes,
                totalSeconds: Double = LocalModelRunner.defaultTotalSeconds, idleSeconds: Double = LocalModelRunner.defaultIdleSeconds,
                firstPieceSeconds: Double = LocalModelRunner.defaultFirstPieceSeconds) {
        self.model = model
        self.maxOutputBytes = min(max(1, maxOutputBytes), LocalModelRunner.maxOutputBytes)
        self.totalSeconds = max(0.01, totalSeconds)
        self.idleSeconds = max(0.01, idleSeconds)
        self.firstPieceSeconds = max(0.01, firstPieceSeconds)
    }

    /// Runs one local request and returns the whole answer as UTF-8 bytes, or an error. Never returns a part.
    public func run(_ prompt: AIPrompt, scope: ContextScope, availability: LocalAvailability = .ready, turn: Int = 0) async throws -> [UInt8] {
        let provider = model.provider
        guard provider.kind == .local else { throw AIRunError.notLocal(providerName: provider.name) }
        guard prompt.byteCount <= LocalModelRunner.maxPromptBytes else { throw AIRunError.promptTooLarge(limit: LocalModelRunner.maxPromptBytes) }
        let request = AIRequest(provider: provider, scope: scope, contentBytes: prompt.byteCount, localAvailability: availability, turn: turn)
        // `.never` and `.stop`: whatever the person's settings are, nothing in this path can become a remote send.
        switch RoutingPolicy.decide(request, privacy: .never, fallback: .stop) {
        case .runLocal: break
        case .stop(let reason): throw AIRunError.refused(reason: reason)
        case .runRemote, .askBeforeSending: throw AIRunError.refused(reason: "This request would leave the device. Nothing was sent.")
        }
        return try await withThrowingTaskGroup(of: [UInt8].self) { group in
            let clock = ContinuousClock()
            let started = clock.now
            let lastPiece = Stamp(started)
            let limit = maxOutputBytes
            let stream = model.send(prompt)
            group.addTask {
                var answer: [UInt8] = []
                do {
                    for try await piece in stream {
                        if Task.isCancelled { throw AIRunError.cancelled }
                        // The size of the piece is looked at before it is copied (AI-1-F3).
                        if piece.utf8.count > limit - answer.count { throw AIRunError.outputTooLarge(limit: limit) }
                        answer.append(contentsOf: Array(piece.utf8))
                        lastPiece.piece(at: clock.now)
                    }
                } catch let error as AIRunError {
                    throw error
                } catch is CancellationError {
                    throw AIRunError.cancelled
                } catch {
                    if Task.isCancelled { throw AIRunError.cancelled }
                    throw AIRunError.providerFailed   // the error's own text is not kept (AI-1-F4)
                }
                if Task.isCancelled { throw AIRunError.cancelled }
                return answer
            }
            let total = totalSeconds, idle = idleSeconds, first = firstPieceSeconds
            group.addTask {
                // The watch: the first of the two limits that runs out ends the request.
                while !Task.isCancelled {
                    // Before the first piece the longer first-piece limit counts (a slow model load); after it, the idle limit.
                    let seen = lastPiece.get()
                    let quiet = seen.pieces == 0 ? first : idle
                    let deadline = min(started + .seconds(total), seen.time + .seconds(quiet))
                    if clock.now >= deadline { throw AIRunError.timedOut }
                    do { try await Task.sleep(until: deadline, clock: clock) } catch { throw AIRunError.cancelled }
                }
                throw AIRunError.cancelled
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw AIRunError.cancelled }
            return first
        }
    }
}

/// The time of the last piece and how many came, read by the watch while the reader sets them.
private final class Stamp: @unchecked Sendable {
    private let lock = NSLock()
    private var time: ContinuousClock.Instant
    private var count = 0
    init(_ value: ContinuousClock.Instant) { self.time = value }
    func piece(at v: ContinuousClock.Instant) { lock.lock(); time = v; count += 1; lock.unlock() }
    func get() -> (time: ContinuousClock.Instant, pieces: Int) { lock.lock(); defer { lock.unlock() }; return (time, count) }
}
