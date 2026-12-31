// FR-WS-005, AC-DOC-006, AC-DOC-010 (REL-1226-F1, UXC-QUIT-01): quit while a save hangs. This is the logic only; the alert
// itself (NSAlert) and the timers are the app's. The app tells this value what time it is and which documents are still
// saving, and it answers with what to show or do. No clock, no UI, no file access here, so it is tested on Linux.
//
// Rule of the contract: the file is never half written (safe save), but edits that are not on disk exist only in the
// window. Only Quit Anyway can lose them, so it is offered only in the second alert and is never the default.

import Foundation

public struct QuitStuckDocument: Sendable, Equatable {
    /// One key per document that is never shown and never shared by two documents, even when their names are the same
    /// (README.md in two folders). The app uses the identity of the window's model.
    public var id: String
    public var name: String
    public var volume: String
    /// A copy was saved with Save a Copy.
    public var hasCopy: Bool
    public init(id: String, name: String, volume: String, hasCopy: Bool = false) {
        self.id = id; self.name = name; self.volume = volume; self.hasCopy = hasCopy
    }
}

public enum QuitButton: Sendable, Equatable { case keepWaiting, cancelQuit, saveACopy, quitAnyway
    public var title: String {
        switch self {
        case .keepWaiting: return "Keep Waiting"
        case .cancelQuit: return "Cancel Quit"
        case .saveACopy: return "Save a Copy\u{2026}"
        case .quitAnyway: return "Quit Anyway"
        }
    }
}

public enum QuitAlertStage: Sendable, Equatable { case first, second }

public struct QuitAlertContent: Sendable, Equatable {
    public var stage: QuitAlertStage
    public var title: String
    public var message: String
    /// In the order the app adds them (the first is the default button, UXC-QUIT-01 section 3).
    public var buttons: [QuitButton]
    /// Said to VoiceOver when this content appears for the first time as the second alert.
    public var announcement: String?

    /// The same alert, apart from the one-time announcement. The app compares this to decide whether the sheet must change,
    /// so the announcement alone never closes and opens the sheet again.
    public var withoutAnnouncement: QuitAlertContent { var c = self; c.announcement = nil; return c }
}

/// What the app does next.
public enum QuitStep: Sendable, Equatable {
    /// Nothing is saving: quit now, with no alert (T01, T04).
    case quitNow
    /// Wait, and ask again at `checkAt` (a time on the same clock as `now`). No alert is up.
    case wait(checkAt: TimeInterval)
    /// Show this alert (or change the alert that is up to this one, in place: T03). Ask again at `checkAt`.
    case alert(QuitAlertContent, checkAt: TimeInterval)
}

/// What a button does.
public enum QuitAction: Sendable, Equatable {
    /// The button is not offered now (the app ignores it).
    case ignored
    /// The alert closes and the quit goes on waiting.
    case keepWaiting
    /// The quit is cancelled; show these banners (one per stuck document) and go on saving in the background.
    case cancelQuit(banners: [String])
    /// End the app now. The documents that are not stuck are already saved (D05).
    case quitAnyway
    /// Open one save panel per document, one after the other. After each copy call `copySaved(id:)`.
    case saveCopies(ids: [String])
}

public struct QuitWait: Sendable, Equatable {
    public static let localFirstWait: TimeInterval = 5
    public static let networkFirstWait: TimeInterval = 15
    public static let secondWait: TimeInterval = 15
    /// The list in the alert shows this many names, then "and N more".
    public static let listLimit = 5

    public let firstWait: TimeInterval
    public private(set) var startedAt: TimeInterval
    /// When the first alert first showed.
    private var firstAlertAt: TimeInterval?
    /// The alert was answered with Keep Waiting; it shows again at this time.
    private var hiddenUntil: TimeInterval?
    private var announcedSecond = false
    private var stuck: [QuitStuckDocument] = []

    /// `firstWait`: 5 s for a document on a local volume, 15 s on a network volume (the longer one if both).
    public init(startedAt: TimeInterval, firstWait: TimeInterval = QuitWait.localFirstWait) {
        self.startedAt = startedAt
        self.firstWait = max(1, firstWait)
    }

    public var stage: QuitAlertStage? {
        guard let firstAlertAt, let last = lastNow else { return nil }
        return last - firstAlertAt >= QuitWait.secondWait ? .second : .first
    }
    private var lastNow: TimeInterval?

    /// Asked now and then (and when a save ends). `stillSaving` are the edited documents whose save has not ended.
    /// A copy that was saved before is kept for a document that is still in the list.
    public mutating func update(now: TimeInterval, stillSaving: [QuitStuckDocument]) -> QuitStep {
        lastNow = now
        let copied = Set(stuck.filter(\.hasCopy).map(\.id))
        stuck = stillSaving.map { var d = $0; if copied.contains(d.id) { d.hasCopy = true }; return d }
        guard !stuck.isEmpty else { return .quitNow }
        if firstAlertAt == nil {
            let first = startedAt + firstWait
            if now < first { return .wait(checkAt: first) }
            firstAlertAt = first
        }
        let firstAt = firstAlertAt!
        let secondAt = firstAt + QuitWait.secondWait
        let stage: QuitAlertStage = now >= secondAt ? .second : .first
        if let hiddenUntil, now < hiddenUntil { return .wait(checkAt: hiddenUntil) }
        hiddenUntil = nil
        let next = stage == .first ? secondAt : now + QuitWait.secondWait
        var content = Self.content(stage: stage, stuck: stuck)
        if stage == .second, !announcedSecond { announcedSecond = true; content.announcement = "Quit Anyway is now available" }
        return .alert(content, checkAt: next)
    }

    /// The user pressed a button of the alert that `update` last returned.
    public mutating func press(_ button: QuitButton, now: TimeInterval) -> QuitAction {
        lastNow = now
        guard let stage = self.stage, !stuck.isEmpty else { return .ignored }
        switch button {
        case .keepWaiting:
            // Another wait of the same length as the one that ended (D01).
            hiddenUntil = now + (stage == .first ? firstWait : QuitWait.secondWait)
            return .keepWaiting
        case .cancelQuit:
            return .cancelQuit(banners: stuck.map { Self.banner($0) })
        case .quitAnyway:
            return stage == .second ? .quitAnyway : .ignored
        case .saveACopy:
            guard stage == .second else { return .ignored }
            let ids = stuck.filter { !$0.hasCopy }.map(\.id)
            return ids.isEmpty ? .ignored : .saveCopies(ids: ids)
        }
    }

    /// A copy of this document was saved (D07). Found by its key, not by its name.
    public mutating func copySaved(id: String) {
        for i in stuck.indices where stuck[i].id == id { stuck[i].hasCopy = true }
    }

    /// The alert as it stands now (for a copy that was just saved: the list gets shorter).
    public var currentContent: QuitAlertContent? {
        guard let stage, !stuck.isEmpty else { return nil }
        return Self.content(stage: stage, stuck: stuck)
    }

    // MARK: words

    public static func banner(_ d: QuitStuckDocument) -> String {
        "Couldn\u{2019}t finish saving \u{201C}\(d.name)\u{201D} to \u{201C}\(d.volume)\u{201D}. Still trying."
    }

    static func content(stage: QuitAlertStage, stuck: [QuitStuckDocument]) -> QuitAlertContent {
        let q = { (s: String) in "\u{201C}\(s)\u{201D}" }
        let many = stuck.count > 1
        let title = many ? "Saving \(stuck.count) documents is taking a long time" : "Saving \(q(stuck[0].name)) is taking a long time"
        let volumes = Set(stuck.map(\.volume))
        let oneVolume = volumes.count == 1 ? stuck[0].volume : nil
        func list(_ docs: [QuitStuckDocument]) -> String {
            var lines = docs.prefix(listLimit).map { oneVolume != nil ? $0.name : "\($0.name) on \($0.volume)" }
            if docs.count > listLimit { lines.append("and \(docs.count - listLimit) more") }
            return lines.joined(separator: "\n")
        }
        switch stage {
        case .first:
            let head = oneVolume.map { "The disk \(q($0)) is slow or not answering." } ?? "Some disks are slow or not answering."
            let message = many
                ? "\(head) IYAL is still waiting for:\n\(list(stuck))\nYour changes are still in the window."
                : "\(head) IYAL is still waiting. Your changes are still in the window."
            return QuitAlertContent(stage: .first, title: title, message: message, buttons: [.keepWaiting, .cancelQuit], announcement: nil)
        case .second:
            let open = stuck.filter { !$0.hasCopy }
            let message: String
            if open.isEmpty {
                message = many ? "Copies of all \(stuck.count) documents are saved. If you quit now, nothing is lost."
                               : "A copy of \(q(stuck[0].name)) is saved. If you quit now, nothing is lost."
            } else if open.count == 1, !many {
                let d = open[0]
                message = "\(q(d.volume)) is still not answering. If you quit now, changes to \(q(d.name)) that are not saved will be lost. The file on \(q(d.volume)) stays as it was, or is fully saved. It is never half saved."
            } else {
                let head = oneVolume.map { "\(q($0)) is still not answering." } ?? "Some disks are still not answering."
                message = "\(head) If you quit now, changes that are not saved will be lost in:\n\(list(open))\nEach file stays as it was, or is fully saved. It is never half saved."
            }
            return QuitAlertContent(stage: .second, title: title, message: message,
                                    buttons: [.keepWaiting, .cancelQuit, .saveACopy, .quitAnyway], announcement: nil)
        }
    }
}
