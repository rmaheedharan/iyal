// AI-2 (UXC-AI-01, FR-AI-001..006, AC-AI-003..008, AC-AI-011, AC-SEC-004): the state of the Assistant panel. This first slice is the
// shell and its states, run against a provider that is passed in (a fake one until the AI engine is linked into the app).
// Nothing here edits a document, saves a file or sends anything: a provider answers with a count of proposed changes and a summary.
//
// Rules from the contract that this file keeps (and the tests check):
//   - The words "On this Mac" and "local" are always in the identity line (AI-L03). No remote provider, no fallback (AI-P05, AI-E04).
//   - The size shown is in bytes or KB, rounded up, never characters (AI-P04, AI-T04).
//   - Send needs a ready model, a non-blank prompt, a known size inside the limit, and no request already running (AI-P06, AI-P07).
//   - Stop throws the answer away, even a late one (AI-B03). Every failure says "Nothing was changed." (AI-E12).
//   - The conversation is kept in memory only (AI-P09).
// Foundation and Observation only, so the tests run on Linux.
import Foundation
import Observation

/// Whether the local model can run now (UXC-AI-01 section 5).
enum AssistantAvailability: Equatable, Sendable {
    case unknown
    case ready(modelName: String?)
    case unavailable(reason: String)
}

/// What a provider answers: a summary and how many changes it proposes. The real engine's typed proposal replaces this later.
enum AssistantAnswer: Equatable, Sendable {
    case changes(summary: String, count: Int)
}

/// Why a request failed, in the contract's wording classes (AI-E03, AI-E05, AI-E06, AI-E07).
enum AssistantFailureKind: Equatable, Sendable {
    case localModelStopped
    case unusableAnswer
    case didNotFit
    case unsafeCharacters
}

struct AssistantFailure: Error, Equatable, Sendable {
    let kind: AssistantFailureKind
}

/// Where requests go. Only a model on this Mac is allowed (AC-AI-004, AC-SEC-004): there is no remote kind of provider.
protocol AssistantProvider: Sendable {
    func availability() async -> AssistantAvailability
    func ask(prompt: String, scope: AIContextScope, contextBytes: Int) async throws -> AssistantAnswer
}

/// A provider for the shell, tests and previews. It never sends anything anywhere.
struct FakeAssistantProvider: AssistantProvider {
    var state: AssistantAvailability = .ready(modelName: nil)
    var result: Result<AssistantAnswer, AssistantFailure> = .success(.changes(summary: "Fixes two typing mistakes.", count: 2))
    var delay: Duration = .milliseconds(50)

    func availability() async -> AssistantAvailability { state }

    func ask(prompt: String, scope: AIContextScope, contextBytes: Int) async throws -> AssistantAnswer {
        try await Task.sleep(for: delay)
        return try result.get()
    }
}

struct AssistantMessage: Equatable, Identifiable, Sendable {
    enum Role: String, Sendable { case you = "You", assistant = "Assistant" }
    let id: Int
    let role: Role
    let text: String
}

/// The card under the conversation (AI-R01, AI-R06, AI-B03, AI-E01..E07).
enum AssistantCard: Equatable, Sendable {
    case none
    case proposal(summary: String, count: Int)
    case rejected
    case stopped
    case failed(AssistantFailureKind)
    case unavailable(reason: String)

    /// The plain words of the card. Failures always end with "Nothing was changed." and never suggest a remote provider.
    var message: String {
        switch self {
        case .none: return ""
        case .proposal(let summary, let count):
            return "\(summary)\n\(count == 1 ? "1 change" : "\(count) changes") in this document. Nothing has changed yet."
        case .rejected: return "Rejected. Nothing was changed."
        case .stopped: return "Stopped. Nothing was changed."
        case .unavailable(let reason): return "The local model is not available: \(reason). Nothing was sent."
        case .failed(let kind):
            switch kind {
            case .localModelStopped:
                return "The local model stopped with an error. Nothing was sent anywhere else. The document was not changed."
            case .unusableAnswer:
                return "The answer was not in a form IYAL can use, so it was not applied. Nothing was changed."
            case .didNotFit:
                return "Some changes did not fit your text, so the whole answer was rejected. Nothing was changed."
            case .unsafeCharacters:
                return "The answer had characters that are not safe to put in your text. It was rejected. Nothing was changed."
            }
        }
    }

    var isFailure: Bool {
        switch self {
        case .failed, .unavailable: return true
        default: return false
        }
    }
}

/// AI-L02: 320 pt wide at first, at least 260 pt, at most half of the window. The width is kept per window in app-owned state.
enum AssistantLayout {
    static let defaultWidth = 320.0
    static let minWidth = 260.0
    static let step = 20.0

    static func clamp(_ width: Double, window: Double) -> Double {
        guard width.isFinite else { return defaultWidth }
        return min(max(width, minWidth), max(minWidth, window / 2))
    }
}

enum AssistantText {
    static let hint = "Ask for a change to your text. Nothing is sent until you press Send, and it goes only to the model on this Mac."
    static let placeholder = "Ask for a change to your text"
    /// The first release limit for what is sent (AI-P06). The engine's own limit replaces this when it is linked.
    static let maxContextBytes = 5 * 1024 * 1024
    /// AI-E11: the longest prompt the engine takes (its own limit for the instruction).
    static let maxPromptBytes = AIContextBuilder.maxInstructionBytes

    /// Bytes as the user reads them: exact below 1 KB, else KB or MB rounded UP to one decimal, so the user never sees less than is sent.
    static func size(bytes: Int) -> String {
        if bytes < 1024 { return bytes == 1 ? "1 byte" : "\(bytes) bytes" }
        let units = bytes < 1024 * 1024 ? (Double(bytes) / 1024, "KB") : (Double(bytes) / (1024 * 1024), "MB")
        let tenths = (units.0 * 10).rounded(.up) / 10
        return String(format: "%.1f %@", tenths, units.1)
    }

    /// AI-B02: nothing for the first 10 seconds, then the elapsed time in steps of 5 seconds ("10 s", "15 s"), so a screen reader is not flooded.
    static func elapsed(since start: Date, now: Date) -> String? {
        let seconds = Int(now.timeIntervalSince(start))
        guard seconds >= 10 else { return nil }
        return "\(seconds / 5 * 5) s"
    }

    static func scopeWords(_ scope: AIContextScope) -> String {
        switch scope {
        case .selection: return "the selection"
        case .block: return "the block"
        case .document: return "the document"
        case .project: return "the project"
        }
    }

    static func scopeTitle(_ scope: AIContextScope) -> String { scope.rawValue.prefix(1).uppercased() + scope.rawValue.dropFirst() }

    /// AI-P04: what will be sent, one line.
    static func contextLine(scope: AIContextScope, bytes: Int?) -> String {
        guard let bytes else { return "Sends: nothing, there is no text for this choice" }
        return "Sends: \(scopeWords(scope)) \u{00B7} \(size(bytes: bytes)) \u{00B7} to the model on this Mac"
    }
}

@MainActor @Observable
final class AssistantPanelModel {
    var prompt = ""
    var scope: AIContextScope = .document
    /// The panel is open in its window (AI-A01). The title of the menu item says what the shortcut will do.
    var isShown = false
    private(set) var messages: [AssistantMessage] = []
    private(set) var card: AssistantCard = .none
    private(set) var availability: AssistantAvailability = .unknown
    private(set) var isBusy = false
    /// When the running request started (AI-B02).
    private(set) var busySince: Date?
    /// The open file cannot be saved (read only), so a proposal could never be applied: Send is off (AI-S08). Set by the window.
    var documentIsReadOnly = false
    /// The menu asked for a new conversation while changes wait: the view asks once (AI-R09).
    var askToDiscard = false
    /// The last prompt, kept so Try Again and Send Again can send it again (AI-E03, AI-B03).
    private(set) var lastPrompt: String?
    /// What a screen reader should say once (AI-X03); the view posts it and clears it.
    var announcement: String?

    @ObservationIgnored private let provider: any AssistantProvider
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var requestID = 0
    @ObservationIgnored private var nextMessageID = 0

    init(provider: any AssistantProvider) {
        self.provider = provider
    }

    /// AI-L03: always says "On this Mac" and "local".
    var identityLine: String {
        switch availability {
        case .unknown: return "Checking local model\u{2026}"
        case .unavailable: return "No local model"
        case .ready(let name):
            if let name, !name.isEmpty { return "On this Mac \u{00B7} local model \u{00B7} \(name)" }
            return "On this Mac \u{00B7} local model"
        }
    }

    var toggleTitle: String { isShown ? "Hide Assistant" : "Show Assistant" }

    /// AI-A03: a hidden panel with an answer waiting shows a dot on its toolbar button, said in words for VoiceOver.
    var toolbarValue: String { !isShown && hasWaitingProposal ? "1 proposal waiting" : "" }
    var showsToolbarDot: Bool { !isShown && hasWaitingProposal }

    /// Scopes the first release can send (AI-P03): Block and Project are shown but off until they have their own size.
    static func isAvailable(_ scope: AIContextScope) -> Bool { scope == .selection || scope == .document }

    /// Try Again (AI-E03, AI-E05..E07) and Send Again (AI-B03): after a stop or a failure of the request, never for "no model".
    var canRetry: Bool {
        guard lastPrompt != nil, !isBusy else { return false }
        switch card {
        case .stopped, .failed: return true
        default: return false
        }
    }

    /// AI-A05: New Conversation from the menu. Asks first when changes are waiting.
    func requestNewConversation() {
        if hasWaitingProposal { askToDiscard = true } else { newConversation() }
    }

    var hasWaitingProposal: Bool {
        if case .proposal = card { return true }
        return false
    }

    /// Send is allowed (AI-P03, AI-P06, AI-P07). `bytes` is the size of what the chosen scope would send, nil when there is none.
    func canSend(contextBytes bytes: Int?) -> Bool {
        guard case .ready = availability, !isBusy, Self.isAvailable(scope), !documentIsReadOnly else { return false }
        guard let bytes, bytes > 0, bytes <= AssistantText.maxContextBytes else { return false }
        guard !isPromptTooLong else { return false }
        return !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// AI-E11: the text field holds more than the engine takes.
    var isPromptTooLong: Bool { prompt.utf8.count > AssistantText.maxPromptBytes }

    /// The reason Send is off when the user can fix it (AI-P06, AI-S07).
    func sendHint(contextBytes bytes: Int?) -> String? {
        guard case .ready = availability else { return nil }
        if documentIsReadOnly { return "This file is read only." }
        guard let bytes, bytes > 0 else { return scope == .selection ? "Nothing is selected." : "Open a file to ask for changes." }
        if bytes > AssistantText.maxContextBytes {
            return "This is too large to send (\(AssistantText.size(bytes: bytes)), limit \(AssistantText.size(bytes: AssistantText.maxContextBytes))). Choose Selection or Block."
        }
        if isPromptTooLong {
            return "The prompt is too long (\(AssistantText.size(bytes: prompt.utf8.count)), limit \(AssistantText.size(bytes: AssistantText.maxPromptBytes)))."
        }
        return nil
    }

    /// AI-E01, AI-E02: asks the provider and shows the answer in the identity line and the card.
    func checkAvailability() async {
        availability = .unknown
        let now = await provider.availability()
        availability = now
        if case .unavailable(let reason) = now { card = .unavailable(reason: reason) } else if case .unavailable = card { card = .none }
    }

    /// Starts a request. Does nothing when `canSend` is false. The prompt text moves into the conversation (AI-B01).
    func send(contextBytes bytes: Int?) {
        guard canSend(contextBytes: bytes), let bytes else { return }
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        prompt = ""
        start(text, contextBytes: bytes)
    }

    /// Sends the last prompt again, without typing it (AI-E03, AI-B03). The same rules as `send` apply.
    func retry(contextBytes bytes: Int?) {
        guard canRetry, let text = lastPrompt, let bytes, bytes > 0, bytes <= AssistantText.maxContextBytes,
              case .ready = availability, AssistantPanelModel.isAvailable(scope) else { return }
        start(text, contextBytes: bytes)
    }

    private func start(_ text: String, contextBytes bytes: Int) {
        lastPrompt = text
        append(.you, text)
        card = .none
        isBusy = true
        busySince = Date()
        announcement = "Assistant is working"
        requestID += 1
        let mine = requestID
        let scope = scope
        let provider = provider
        task = Task { [weak self] in
            let outcome: Result<AssistantAnswer, AssistantFailure>
            do {
                outcome = .success(try await provider.ask(prompt: text, scope: scope, contextBytes: bytes))
            } catch is CancellationError {
                return
            } catch let failure as AssistantFailure {
                outcome = .failure(failure)
            } catch {
                outcome = .failure(AssistantFailure(kind: .localModelStopped))
            }
            guard let self, mine == self.requestID, !Task.isCancelled else { return }  // a stopped request is thrown away
            self.finish(outcome)
        }
    }

    /// AI-B03: the answer, even a late or partial one, is thrown away.
    func stop() {
        guard isBusy else { return }
        requestID += 1
        task?.cancel()
        task = nil
        isBusy = false
        busySince = nil
        card = .stopped
        announcement = "Stopped. Nothing was changed."
    }

    /// AI-R06: leaves the document as it is.
    func reject() {
        guard hasWaitingProposal else { return }
        card = .rejected
        announcement = "Rejected. Nothing was changed."
    }

    /// AI-P09: clears the conversation and any waiting proposal. The view asks first when `hasWaitingProposal` (AI-R09).
    func newConversation() {
        requestID += 1
        task?.cancel()
        task = nil
        isBusy = false
        busySince = nil
        messages = []
        card = .none
        prompt = ""
        lastPrompt = nil
    }

    /// For tests and for closing a window: waits until the running request has ended.
    func waitUntilIdle() async { await task?.value }

    private func finish(_ outcome: Result<AssistantAnswer, AssistantFailure>) {
        isBusy = false
        busySince = nil
        task = nil
        switch outcome {
        case .success(.changes(let summary, let count)):
            guard count > 0 else { card = .failed(.unusableAnswer); announcement = "Nothing was changed. The answer was not usable"; return }
            append(.assistant, summary)
            card = .proposal(summary: summary, count: count)
            announcement = "\(count) \(count == 1 ? "change" : "changes") proposed. Review Changes is available"
        case .failure(let failure):
            card = .failed(failure.kind)
            announcement = "Nothing was changed. The answer was not usable"
        }
    }

    private func append(_ role: AssistantMessage.Role, _ text: String) {
        nextMessageID += 1
        messages.append(AssistantMessage(id: nextMessageID, role: role, text: text))
    }
}
