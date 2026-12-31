// A provider for tests and previews: it says what it is told to say, and counts its calls. It is a real
// `AIModelProvider`, so the code under test cannot tell it from an adapter.

import Foundation

public final class FakeAIProvider: AIModelProvider, @unchecked Sendable {
    public enum Script: Sendable, Equatable {
        /// These pieces, then the end.
        case pieces([String])
        /// These pieces, then an error with this text.
        case failAfter([String], message: String)
        /// These pieces, then no end until the request is stopped.
        case hangAfter([String])
        /// This piece again and again, with this wait between them, until the request is stopped.
        case dripForever(every: Duration, piece: String)
        /// Nothing for this long (a model that is still loading), then these pieces, then the end.
        case waitThenPieces(Duration, [String])
    }

    public let provider: AIProvider
    private let script: Script
    private let lock = NSLock()
    private var calls = 0
    private var seen: [AIPrompt] = []

    public init(provider: AIProvider, script: Script) { self.provider = provider; self.script = script }

    public var callCount: Int { lock.lock(); defer { lock.unlock() }; return calls }
    public var prompts: [AIPrompt] { lock.lock(); defer { lock.unlock() }; return seen }

    struct Failure: Error, CustomStringConvertible { let description: String }

    public func send(_ prompt: AIPrompt) -> AsyncThrowingStream<String, Error> {
        lock.lock(); calls += 1; seen.append(prompt); lock.unlock()
        let script = self.script
        return AsyncThrowingStream { continuation in
            let task = Task {
                switch script {
                case .pieces(let pieces):
                    for p in pieces { continuation.yield(p) }
                    continuation.finish()
                case .waitThenPieces(let delay, let pieces):
                    try? await Task.sleep(for: delay)
                    if Task.isCancelled { continuation.finish(throwing: CancellationError()); return }
                    for p in pieces { continuation.yield(p) }
                    continuation.finish()
                case .failAfter(let pieces, let message):
                    for p in pieces { continuation.yield(p) }
                    continuation.finish(throwing: Failure(description: message))
                case .dripForever(let every, let piece):
                    while !Task.isCancelled { continuation.yield(piece); try? await Task.sleep(for: every) }
                    continuation.finish(throwing: CancellationError())
                case .hangAfter(let pieces):
                    for p in pieces { continuation.yield(p) }
                    while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
                    continuation.finish(throwing: CancellationError())
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
