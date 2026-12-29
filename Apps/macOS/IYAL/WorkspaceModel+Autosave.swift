// Autosave in the window's model (M1-24a): UXC-AUTOSAVE-01 T01..T07, B01..B08, L01..L03, O02..O04; safety note
// implementation/audit/M1-31-AUTOSAVE-SAFETY.md (G1..G3).
//
// `updateAutosave()` is the one place that sets the timer. It looks at the state as it is now, so anything that may
// change the answer just calls it. The save itself is `WorkspaceModel.save(_:)`, the same path as Cmd+S.
import Foundation

extension WorkspaceModel {
    var autosaveOn: Bool { autosaveSettings?.isOn ?? false }

    /// UXC-AUTOSAVE-01-E01: with autosave on the close button has no dot; only the title says Edited.
    var showsEditedDot: Bool { isEdited && !autosaveOn }

    /// Message of the unsaved-changes sheet. With autosave on the sheet is only reached when autosave could not save (L02).
    var unsavedSheetMessage: String {
        autosaveOn ? "\(Self.unsavedSheetMessage)\nAutosave could not save this document." : Self.unsavedSheetMessage
    }

    /// B07: one banner at a time. The problem to show now, or nil when there is none or `externalChange` is more serious.
    var visibleAutosaveProblem: AutosaveProblem? {
        switch externalChange {
        case nil: return autosaveProblem
        case .unreadable?:
            // The refusal says exactly what is wrong; "can't be read" only guesses at it.
            if case .refused? = autosaveProblem { return autosaveProblem }
            return nil
        case .changed?, .deleted?: return nil
        }
    }

    /// G3: a state that only the user or a change on disk can end.
    var autosaveIsBlocked: Bool {
        externalChange != nil || unreadableDismissed || autosaveProblem?.stopsAutosave == true
    }

    /// There is text to save, and nothing forbids or already does it.
    private var autosaveMayRun: Bool {
        autosaveOn && isEdited && selectionIsMarkdown && !autosaveIsBlocked && !autosave.isHeld
            && !isSaving && !isChangingFiles && pendingAction == nil
    }

    // MARK: Timer

    /// Sets, moves or stops the timer for the state as it is now. Never saves by itself.
    func updateAutosave() {
        autosave.cancelTimer?()
        autosave.cancelTimer = nil
        guard isEdited else {
            // Saved, undone to the disk text (E04), or another document: nothing is waiting.
            autosave.schedule.reset()
            if autosaveProblem != nil { autosaveProblem = nil }
            return
        }
        guard autosaveMayRun else { return }
        let now = autosave.clock.now()
        if autosave.schedule.due == nil { autosave.schedule.edited(at: now) }  // edited by Keep My Version, or unblocked
        startAutosaveTimer(after: max(.zero, (autosave.schedule.due ?? now) - now))
    }

    private func startAutosaveTimer(after delay: Duration) {
        autosave.cancelTimer = autosave.clock.schedule(delay) { [weak self] in self?.autosaveTimerFired() }
    }

    private func autosaveTimerFired() {
        autosave.cancelTimer = nil
        guard autosaveMayRun else { return }  // whatever stopped it calls `updateAutosave` when it ends
        guard isComposing?() != true else {
            // G1, T03: never write during a composition and never end it. A commit changes the text and comes back
            // through `noteEditForAutosave`; a cancelled composition changes nothing, so look again.
            startAutosaveTimer(after: AutosaveSchedule.pause)
            return
        }
        save(.autosave)
    }

    /// Called for every change the user makes to the text.
    func noteEditForAutosave() {
        guard autosaveOn else { return }
        if engineRefusal == nil, case .unsaveableText? = autosaveProblem { autosaveProblem = nil }
        let now = autosave.clock.now()
        autosave.schedule.edited(at: now)
        updateAutosave()
        // Overdue: a long composition was just committed. Save in this turn, because the input method may start the next
        // one at once, and a timer would then never find a free moment.
        if let due = autosave.schedule.due, due <= now { flushAutosave() }
    }

    // MARK: Flush

    /// T02: app in the background, window minimised, Mac going to sleep, Try Again. Saves now if autosave may; never
    /// commits marked text.
    func flushAutosave() {
        guard autosaveMayRun, isComposing?() != true else { return }
        save(.autosave)
    }

    /// Try Again on the "could not be saved" banner (B05). The user asked, so marked text is committed, as for Cmd+S.
    func tryAutosaveAgain() {
        commitPendingEdit?()
        flushAutosave()
    }

    /// L05: starts a save before the app asks about quitting. Returns true when there is a save to wait for.
    func flushForQuit() -> Bool {
        if autosaveOn, isEdited, !autosaveIsBlocked { save(.autosave) }
        return hasSaveInProgress
    }

    /// While the quit questions are up, no timer writes text the user may choose to drop.
    func holdAutosave(_ held: Bool) {
        autosave.isHeld = held
        updateAutosave()
    }

    /// O02..O04: on saves at once; off keeps the edits in the window and stops the timer.
    func autosaveSettingChanged() {
        autosave.schedule.reset()
        if autosaveProblem != nil { autosaveProblem = nil }
        updateAutosave()
        flushAutosave()
    }

    // MARK: Results

    /// A save could not write. Shows the banner, and starts the wait for the next try when trying again can help.
    func noteAutosaveProblem(_ problem: AutosaveProblem, file: WorkspaceFile) {
        guard autosaveOn else { return }
        if !problem.isSameKind(as: autosaveProblem) { announceNow(problem.message(name: displayName(file))) }  // B09
        autosaveProblem = problem
        if !problem.stopsAutosave { autosave.schedule.saveFailed(at: autosave.clock.now()) }
    }

    /// The disk was looked at again, or the app is active again: a file that was read-only may not be any more (G3), and a
    /// file whose save failed may have turned read-only, which stops the tries (B01).
    func recheckAutosaveProblem() {
        updateAutosave()
        guard let file = selection, let problem = autosaveProblem else { return }
        if case .unsaveableText = problem { return }
        // REL-1226-F4c: a new look replaces the old one, so an old answer never arrives after a new one.
        autosaveCheckTask?.cancel()
        let look = autosaveObstacle
        autosaveCheckTask = Task { [weak self] in
            let obstacle = await Task.detached(priority: .utility) { look(file) }.value
            guard !Task.isCancelled, let self, self.selection == file, self.autosaveProblem == problem, obstacle != problem else { return }
            if obstacle == nil, !problem.stopsAutosave { return }  // a failed save keeps its own times
            self.autosaveProblem = obstacle
            self.updateAutosave()
        }
    }
}
