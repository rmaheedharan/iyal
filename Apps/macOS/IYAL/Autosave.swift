// Autosave into the file (M1-24a): FR-WS-005, AC-DOC-010, AC-NFR-004, AUTOSAVE-001; UXC-AUTOSAVE-01.
// This file holds the parts with no window and no file in them: the setting, the clock, the timing rules and the
// states that stop an autosave. `WorkspaceModel+Autosave` uses them. There is no recovery copy: nothing is written but
// the user's own file, always through `SafeSave`.
import Foundation
import Observation

/// The checkbox "Save changes automatically" (UXC-AUTOSAVE-01-O01..O04): one choice for the app, ON until the user
/// turns it off. It is kept in the app's own preferences, never in the workspace.
@MainActor
@Observable
final class AutosaveSettings {
    static let shared = AutosaveSettings()
    static let key = "IYAL.saveAutomatically"

    var isOn: Bool {
        didSet {
            guard isOn != oldValue else { return }
            defaults.set(isOn, forKey: Self.key)
            for listener in listeners { listener.model?.autosaveSettingChanged() }  // O02: every open window, at once
        }
    }
    @ObservationIgnored private let defaults: UserDefaults
    private struct Listener { weak var model: WorkspaceModel? }
    @ObservationIgnored private var listeners: [Listener] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.object(forKey: Self.key) as? Bool ?? true
    }

    func add(_ model: WorkspaceModel) {
        listeners.removeAll { $0.model == nil }
        listeners.append(Listener(model: model))
    }
}

/// Time for the autosave timer. Tests give one they move by hand.
@MainActor
struct AutosaveClock {
    /// Time since some fixed moment. It never goes back.
    var now: @MainActor () -> Duration
    /// Runs the action once after the delay. The returned closure cancels it.
    var schedule: @MainActor (_ delay: Duration, _ action: @escaping @MainActor () -> Void) -> @MainActor () -> Void

    static func live() -> AutosaveClock {
        let start = ContinuousClock.now
        return AutosaveClock(
            now: { start.duration(to: .now) },
            schedule: { delay, action in
                let task = Task { @MainActor in
                    try? await Task.sleep(for: delay, clock: .continuous)
                    if !Task.isCancelled { action() }
                }
                return { task.cancel() }
            })
    }
}

/// When the next autosave is due (UXC-AUTOSAVE-01-T01, B05). Plain values; the caller gives the time.
struct AutosaveSchedule: Equatable {
    static let pause: Duration = .seconds(2)
    static let longestWait: Duration = .seconds(10)
    static let firstRetry: Duration = .seconds(10)
    static let nextRetry: Duration = .seconds(30)

    /// The first and the last edit that no save has picked up yet.
    private(set) var firstEdit: Duration?
    private(set) var lastEdit: Duration?
    /// Set after a failed save: edits do not bring the next try forward.
    private(set) var retryAt: Duration?
    private var failures = 0

    mutating func edited(at now: Duration) {
        firstEdit = firstEdit ?? now
        lastEdit = now
    }

    /// A save took the text as it is now. Edits from here on belong to the next save.
    mutating func saveStarted() {
        firstEdit = nil
        lastEdit = nil
        retryAt = nil
    }

    mutating func saveFailed(at now: Duration) {
        failures += 1
        retryAt = now + (failures == 1 ? Self.firstRetry : Self.nextRetry)
    }

    /// Failures count from the start again. Edits typed during the save stay.
    mutating func saveSucceeded() {
        failures = 0
        retryAt = nil
    }

    /// Nothing is waiting any more: undone, another document, or autosave turned off.
    mutating func reset() { self = AutosaveSchedule() }

    /// Nil when there is nothing to wait for.
    var due: Duration? {
        if let retryAt { return retryAt }
        guard let firstEdit, let lastEdit else { return nil }
        return min(lastEdit + Self.pause, firstEdit + Self.longestWait)
    }
}

/// Why autosave could not write (UXC-AUTOSAVE-01 section 5). A file that changed on disk, was deleted or cannot be read
/// is an `ExternalChange` instead, with its own banner.
enum AutosaveProblem: Equatable, Sendable {
    /// B01, READONLY-SAVE-001.
    case readOnly
    /// B04, SYMLINK-001: a link that leads outside the folder, or something that is not an ordinary file.
    case refused(reason: String)
    /// The engine does not take the text (for example a NUL character). The next edit it takes clears this.
    case unsaveableText(reason: String)
    /// B05: the write failed. The only one that is tried again on a timer.
    case failed(reason: String)
    /// UXC-QUIT-01 D02: the user cancelled a quit while a save hung. Autosave goes on by its normal rules.
    case savingSlow(text: String)

    /// G3: autosave waits for the user or for a change on disk, not for a timer.
    var stopsAutosave: Bool {
        switch self {
        case .failed, .savingSlow: return false
        default: return true
        }
    }

    /// Two failures with different reasons are the same kind: VoiceOver hears about it once.
    func isSameKind(as other: AutosaveProblem?) -> Bool {
        switch (self, other) {
        case (.readOnly, .readOnly?), (.refused, .refused?), (.unsaveableText, .unsaveableText?), (.failed, .failed?), (.savingSlow, .savingSlow?):
            return true
        default:
            return false
        }
    }

    /// Banner text, in one place.
    func message(name: String) -> String {
        switch self {
        case .readOnly: return "The file is read-only. The file on disk was not changed."
        case .refused(let reason): return reason
        case .savingSlow(let text): return text
        case .unsaveableText(let reason), .failed(let reason):
            return "The document \u{201C}\(name)\u{201D} could not be saved. Your changes are still in the window. \(reason)"
        }
    }

    /// What stops a save to `file` before anything is written, or nil. Reads only; call it off the main thread.
    static func obstacle(for file: WorkspaceFile) -> AutosaveProblem? {
        let target: URL
        do {
            target = try WorkspacePath.resolve(file.url, inside: file.root)
        } catch WorkspaceFileError.linkOutsideWorkspace {
            let refusal = FileOperationError.linkOutsideWorkspace(item: file.url.lastPathComponent)
            return .refused(reason: "\(refusal.title) \(refusal.message)")  // B04: the words of UXC-FILEOPS-01-E05
        } catch WorkspaceFileError.danglingLink {
            return .refused(reason: WorkspaceFileError.danglingLink.localizedDescription)
        } catch {
            return nil  // gone: that is the "moved or deleted" banner
        }
        guard let values = try? target.resourceValues(forKeys: [.isRegularFileKey]) else { return nil }
        if values.isRegularFile != true { return .refused(reason: WorkspaceFileError.notAFile.localizedDescription) }
        return FileManager.default.isWritableFile(atPath: target.path) ? nil : .readOnly
    }
}

/// Who asked for a save. It decides what the save may do and where a failure shows.
enum SaveKind: Int, Comparable, Sendable {
    /// The timer or a flush. Never commits marked text (G1), never puts a missing file back (G2). Failure: banner.
    case autosave
    /// Save on the unsaved-changes sheet while autosave is on (L03). Failure: banner.
    case sheet
    /// Cmd+S, and every save while autosave is off. Failure: alert (UXC-EDIT-01-F01).
    case manual

    static func < (a: SaveKind, b: SaveKind) -> Bool { a.rawValue < b.rawValue }
}

/// The model's autosave bookkeeping. Nothing here is shown in the window.
@MainActor
struct AutosaveState {
    var clock: AutosaveClock
    var schedule = AutosaveSchedule()
    var cancelTimer: (@MainActor () -> Void)?
    /// True while the app asks about quitting: "Don't Save" must not be followed by an autosave of the same text.
    var isHeld = false

    init() { clock = .live() }
}
