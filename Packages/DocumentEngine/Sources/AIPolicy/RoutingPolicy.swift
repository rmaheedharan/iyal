// NEXT-02 (FR-AI-005, FR-AI-006; AC-AI-005, AC-AI-006): where an AI request may go. A decision engine only: no
// network, no keys, no document text. It answers one question for each request: run it here, send it to a remote
// provider (and say so), ask the person first, or stop and explain.
//
// Invariants, each one tested:
//   - A request for a local model never becomes a remote send by itself. When the local model is missing, broken or
//     not known to be ready, the answer is `stop` or `askBeforeSending`, never `runRemote`. This holds for every
//     fallback policy and every privacy setting: a person must confirm each send that follows a local failure.
//   - Content goes to a remote provider only after the person's explicit privacy setting allows that provider
//     and that scope, or after the person confirms. The default setting asks every time.
//   - Every remote answer carries a `Disclosure` that names the provider and the scope and says how much is sent.
//     The disclosure never holds document text.
import Foundation

public enum ProviderKind: String, Sendable, Equatable { case local, remote }

public struct AIProvider: Sendable, Equatable, Hashable {
    public let id: String
    public let name: String
    public let kind: ProviderKind
    public init(id: String, name: String, kind: ProviderKind) { self.id = id; self.name = name; self.kind = kind }
}

/// What part of the work is sent as context (AC-AI-003). Ordered from least to most.
public enum ContextScope: Int, Sendable, Equatable, Comparable, CaseIterable {
    case selection = 0, block, document, project
    public static func < (a: ContextScope, b: ContextScope) -> Bool { a.rawValue < b.rawValue }
    public var label: String {
        switch self {
        case .selection: return "the selection"
        case .block: return "the current block"
        case .document: return "the whole document"
        case .project: return "the whole project"
        }
    }
}

public enum LocalAvailability: Sendable, Equatable {
    case ready
    case unavailable(reason: String)
    /// Not checked yet, or the check failed. Treated like unavailable: nothing goes remote on a guess.
    case unknown
}

/// The person's explicit setting for sending content to remote providers (AC-AI-006). The default asks every time.
public enum RemotePrivacy: Sendable, Equatable {
    case never
    case askEachTime
    /// These providers may receive content without a question, up to this scope. Anything else asks.
    case allow(providers: Set<String>, upTo: ContextScope)
    public static let `default`: RemotePrivacy = .askEachTime
}

/// What to do when the selected local model cannot run (AC-AI-005). The default stops and explains.
public enum LocalFallback: Sendable, Equatable {
    case stop
    /// Offer to send to this remote provider, with a question each time.
    case offer(AIProvider)
    public static let `default`: LocalFallback = .stop
}

public struct AIRequest: Sendable, Equatable {
    public let provider: AIProvider
    public let scope: ContextScope
    /// How many bytes of context would be sent. Only the count, never the content.
    public let contentBytes: Int
    public let localAvailability: LocalAvailability
    public init(provider: AIProvider, scope: ContextScope, contentBytes: Int, localAvailability: LocalAvailability = .ready) {
        self.provider = provider; self.scope = scope; self.contentBytes = contentBytes; self.localAvailability = localAvailability
    }
}

/// What the person is told before content leaves the device (FR-AI-005, AC-AI-006).
public struct Disclosure: Sendable, Equatable {
    public let provider: AIProvider
    public let scope: ContextScope
    public let contentBytes: Int
    /// True when this send is the fallback after the selected local model could not run.
    public let isFallback: Bool
    public var message: String {
        let size = contentBytes < 1024 ? "\(contentBytes) bytes" : "\(contentBytes / 1024) KB"
        return (isFallback ? "The local model is not available. " : "") + "Send \(scope.label) (\(size)) to \(provider.name), a remote provider?"
    }
}

public enum RoutingDecision: Sendable, Equatable {
    /// Run on the selected local model. Nothing is sent anywhere.
    case runLocal
    /// The setting allows this send without a question. The disclosure is still shown (the remote indicator).
    case runRemote(Disclosure)
    /// Ask the person first. Nothing is sent until they confirm.
    case askBeforeSending(Disclosure)
    /// Do nothing and say why.
    case stop(reason: String)
}

public enum RoutingPolicy {
    public static func decide(_ request: AIRequest, privacy: RemotePrivacy = .default, fallback: LocalFallback = .default) -> RoutingDecision {
        switch request.provider.kind {
        case .local:
            if request.localAvailability == .ready { return .runLocal }
            let why: String
            switch request.localAvailability {
            case .unavailable(let reason): why = "The local model \(request.provider.name) is not available: \(reason)."
            default: why = "The local model \(request.provider.name) is not ready."
            }
            switch fallback {
            case .stop:
                return .stop(reason: why + " Nothing was sent to a remote provider.")
            case .offer(let remote):
                // A local failure never becomes a send on its own: the person confirms each time, whatever the setting.
                guard remote.kind == .remote, privacy != .never else {
                    return .stop(reason: why + " Nothing was sent to a remote provider.")
                }
                return .askBeforeSending(Disclosure(provider: remote, scope: request.scope, contentBytes: request.contentBytes, isFallback: true))
            }
        case .remote:
            let disclosure = Disclosure(provider: request.provider, scope: request.scope, contentBytes: request.contentBytes, isFallback: false)
            switch privacy {
            case .never:
                return .stop(reason: "Sending to remote providers is turned off in your privacy setting.")
            case .askEachTime:
                return .askBeforeSending(disclosure)
            case .allow(let providers, let upTo):
                return providers.contains(request.provider.id) && request.scope <= upTo ? .runRemote(disclosure) : .askBeforeSending(disclosure)
            }
        }
    }
}

/// One line of the record of remote sends (no document text). The caller adds the time and keeps the list.
public struct DisclosureRecord: Sendable, Equatable {
    public enum Outcome: String, Sendable, Equatable { case sent, declined }
    public let providerID: String
    public let scope: ContextScope
    public let contentBytes: Int
    public let isFallback: Bool
    public let outcome: Outcome
    public init(_ d: Disclosure, outcome: Outcome) {
        providerID = d.provider.id; scope = d.scope; contentBytes = d.contentBytes; isFallback = d.isFallback; self.outcome = outcome
    }
}
