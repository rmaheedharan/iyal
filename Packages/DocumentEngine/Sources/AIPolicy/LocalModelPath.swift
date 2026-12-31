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
    /// The model failed. Text is safe to show.
    case providerFailed(reason: String)
    /// The answer grew past the limit and was cut off. No part of it is returned.
    case outputTooLarge(limit: Int)
    /// The prompt is bigger than the scope allows.
    case promptTooLarge(limit: Int)
    /// The person stopped the request. No part of the answer is returned.
    case cancelled
}

public struct LocalModelRunner: Sendable {
    /// The same limit as `EditProposal.maxOutputBytes` (1 MiB); a longer answer is refused before it is read as edits.
    public static let maxOutputBytes = 1024 * 1024
    public static let maxPromptBytes = 8 * 1024 * 1024

    public let model: any AIModelProvider
    public let maxOutputBytes: Int

    public init(model: any AIModelProvider, maxOutputBytes: Int = LocalModelRunner.maxOutputBytes) {
        self.model = model
        self.maxOutputBytes = max(1, maxOutputBytes)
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
        var answer: [UInt8] = []
        do {
            for try await piece in model.send(prompt) {
                if Task.isCancelled { throw AIRunError.cancelled }
                answer.append(contentsOf: Array(piece.utf8))
                if answer.count > maxOutputBytes { throw AIRunError.outputTooLarge(limit: maxOutputBytes) }
            }
        } catch let error as AIRunError {
            throw error
        } catch is CancellationError {
            throw AIRunError.cancelled
        } catch {
            if Task.isCancelled { throw AIRunError.cancelled }
            throw AIRunError.providerFailed(reason: DisplayText.safe(String(describing: error)))
        }
        if Task.isCancelled { throw AIRunError.cancelled }
        return answer
    }
}
