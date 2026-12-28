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
//   - Permission to send is a `SendTicket` that is tied to one provider, one scope, a size and one turn of the
//     conversation. A later turn (a tool result adds text), a wider scope, more bytes or another provider needs a new
//     decision and a new ticket. A ticket is spent once.
//   - Whether a provider is local follows from where it is reached (on the device, a socket file, a loopback
//     address), never from a label.
import Foundation

public enum ProviderKind: String, Sendable, Equatable { case local, remote }

/// Where a provider is reached. This, and nothing else, decides whether it is local.
public enum ProviderEndpoint: Sendable, Equatable, Hashable {
    /// In this process or a framework of the system: no network.
    case onDevice
    /// A socket file on this machine.
    case unixSocket(path: String)
    /// A network address. It counts as local only for a literal loopback address (127.x.x.x or ::1). A name such as
    /// "localhost" can be made to point elsewhere, so it counts as remote. Known limit: a program that listens on a
    /// loopback address can itself forward to the internet (a local proxy, an SSH tunnel). The address cannot tell, so
    /// the person who sets up such a provider is the one who decides it is local; the application never does.
    case network(host: String, port: Int)

    var isLocal: Bool {
        switch self {
        case .onDevice: return true
        case .unixSocket(let path): return path.hasPrefix("/")
        case .network(let host, _): return ProviderEndpoint.isLoopback(host)
        }
    }

    static func isLoopback(_ host: String) -> Bool {
        var h = host.lowercased()
        if h.hasPrefix("["), h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        if h == "::1" || h == "0:0:0:0:0:0:0:1" { return true }
        if h.hasPrefix("::ffff:") { h = String(h.dropFirst(7)) }
        let parts = h.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        let numbers = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.count <= 3, part.allSatisfy({ $0 >= "0" && $0 <= "9" }) else { return nil }
            return Int(part)
        }
        guard numbers.count == 4, numbers.allSatisfy({ $0 <= 255 }) else { return false }
        return numbers[0] == 127
    }
}

public struct AIProvider: Sendable, Equatable, Hashable {
    public let id: String
    /// The name shown to the person, with control and direction characters replaced (`DisplayText.safe`).
    public let name: String
    public let endpoint: ProviderEndpoint
    public var kind: ProviderKind { endpoint.isLocal ? .local : .remote }
    public init(id: String, name: String, endpoint: ProviderEndpoint) {
        self.id = id; self.name = DisplayText.safe(name); self.endpoint = endpoint
    }
}

/// Text that is shown to the person and comes from a configuration or a model.
public enum DisplayText {
    /// Control, direction and invisible separator characters become U+FFFD; at most 80 characters. The joiners U+200C and
    /// U+200D stay: Tamil and other scripts need them.
    public static func safe(_ s: String) -> String {
        var out = ""
        var count = 0
        for u in s.unicodeScalars {
            if count >= 80 { break }
            switch u.value {
            case 0x00...0x1F, 0x7F...0x9F, 0x200B, 0x200E, 0x200F, 0x2028...0x202E, 0x2060...0x2069, 0x061C, 0x180E, 0xFEFF, 0xE0000...0xE007F:
                out.unicodeScalars.append("\u{FFFD}")
            default: out.unicodeScalars.append(u)
            }
            count += 1
        }
        return out
    }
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
    /// Counts up with every turn of one conversation (each model answer or tool result that goes back to the model).
    /// A ticket is good for one turn only.
    public let turn: Int
    public init(provider: AIProvider, scope: ContextScope, contentBytes: Int, localAvailability: LocalAvailability = .ready, turn: Int = 0) {
        self.provider = provider; self.scope = scope; self.contentBytes = contentBytes; self.localAvailability = localAvailability; self.turn = turn
    }
}

/// What the person is told before content leaves the device (FR-AI-005, AC-AI-006).
public struct Disclosure: Sendable, Equatable {
    public let provider: AIProvider
    public let scope: ContextScope
    public let contentBytes: Int
    /// True when this send is the fallback after the selected local model could not run.
    public let isFallback: Bool
    public let turn: Int
    public var message: String {
        // Rounded up, so the person never sees less than is sent.
        let size = contentBytes < 1024 ? "\(contentBytes) bytes" : "\((contentBytes + 1023) / 1024) KB"
        return (isFallback ? "The local model is not available. " : "") + "Send \(scope.label) (\(size)) to \(provider.name), a remote provider?"
    }
    /// The permission to send what this disclosure says. Call it only after the person said yes, or when the privacy
    /// setting allows this send without a question.
    /// nil when the confirmation is for another disclosure.
    public func ticket(confirmedBy confirmation: UserConfirmation) -> SendTicket? {
        guard confirmation.disclosure == self else { return nil }
        return makeTicket()
    }

    /// Used by the policy itself when the person's privacy setting allows this send without a question.
    func makeTicket() -> SendTicket {
        SendTicket(id: UUID(), providerID: provider.id, endpoint: provider.endpoint, scope: scope, maxBytes: contentBytes, turn: turn)
    }
}

/// The person said yes to this disclosure. Only the code that handles the person's answer (the Send button) makes
/// one, so a ticket cannot be made by accident anywhere else; every use is easy to find.
public struct UserConfirmation: Sendable, Equatable {
    public let disclosure: Disclosure
    public init(confirming disclosure: Disclosure) { self.disclosure = disclosure }
}

/// Permission for one send: this provider at this address, this scope, up to this many bytes, in this turn.
public struct SendTicket: Sendable, Equatable {
    public let id: UUID
    public let providerID: String
    /// Where the send goes. A provider with the same id but another address (a changed configuration) is refused.
    public let endpoint: ProviderEndpoint
    public let scope: ContextScope
    public let maxBytes: Int
    public let turn: Int
}

/// Spends tickets. The code that sends asks it right before it sends; a ticket that does not match, or was spent, says no.
/// A class with a lock, so that two sends that race for one ticket cannot both win.
public final class TicketBook: @unchecked Sendable {
    private let lock = NSLock()
    private var spent: Set<UUID> = []
    public init() {}
    public func spend(_ ticket: SendTicket, provider: AIProvider, scope: ContextScope, bytes: Int, turn: Int) -> Bool {
        guard ticket.providerID == provider.id, ticket.endpoint == provider.endpoint, provider.kind == .remote, ticket.scope == scope,
              bytes <= ticket.maxBytes, ticket.turn == turn else { return false }
        lock.lock(); defer { lock.unlock() }
        return spent.insert(ticket.id).inserted
    }
}

public enum RoutingDecision: Sendable, Equatable {
    /// Run on the selected local model. Nothing is sent anywhere.
    case runLocal
    /// The setting allows this send without a question. The disclosure is still shown (the remote indicator).
    case runRemote(Disclosure, SendTicket)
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
            case .unavailable(let reason): why = "The local model \(request.provider.name) is not available: \(DisplayText.safe(reason))."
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
                return .askBeforeSending(Disclosure(provider: remote, scope: request.scope, contentBytes: request.contentBytes, isFallback: true, turn: request.turn))
            }
        case .remote:
            let disclosure = Disclosure(provider: request.provider, scope: request.scope, contentBytes: request.contentBytes, isFallback: false, turn: request.turn)
            switch privacy {
            case .never:
                return .stop(reason: "Sending to remote providers is turned off in your privacy setting.")
            case .askEachTime:
                return .askBeforeSending(disclosure)
            case .allow(let providers, let upTo):
                return providers.contains(request.provider.id) && request.scope <= upTo ? .runRemote(disclosure, disclosure.makeTicket()) : .askBeforeSending(disclosure)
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
