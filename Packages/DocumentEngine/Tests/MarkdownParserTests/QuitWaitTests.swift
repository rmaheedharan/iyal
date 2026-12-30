// covers: AC-DOC-006
// covers: AC-DOC-010
// Quit while a save hangs (REL-1226-F1, UXC-QUIT-01): when the alert shows, what each button does, and the words.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct QuitWaitTests {
    let a = QuitStuckDocument(name: "Notes.md", volume: "Backup")
    let b = QuitStuckDocument(name: "Plan.md", volume: "Backup")

    @Test func noAlertWhenTheSavesEndInTime() {
        var w = QuitWait(startedAt: 100)
        #expect(w.update(now: 100, stillSaving: [a]) == .wait(checkAt: 105))
        #expect(w.update(now: 104.9, stillSaving: [a]) == .wait(checkAt: 105))
        #expect(w.update(now: 104.9, stillSaving: []) == .quitNow)
        var none = QuitWait(startedAt: 0)
        #expect(none.update(now: 0, stillSaving: []) == .quitNow)
    }

    @Test func theFirstAlertShowsAfterTheFirstWaitWithTwoButtons() {
        var w = QuitWait(startedAt: 100)
        guard case let .alert(c, next) = w.update(now: 105, stillSaving: [a]) else { Issue.record("no alert"); return }
        #expect(c.stage == .first && c.buttons == [.keepWaiting, .cancelQuit])
        #expect(c.title == "Saving \u{201C}Notes.md\u{201D} is taking a long time")
        #expect(c.message == "The disk \u{201C}Backup\u{201D} is slow or not answering. IYAL is still waiting. Your changes are still in the window.")
        #expect(next == 120)
        #expect(!c.message.contains("kept on this Mac"), "AUTOSAVE-001: there is no recovery copy")
    }

    @Test func aNetworkVolumeWaitsLongerBeforeTheFirstAlert() {
        var w = QuitWait(startedAt: 0, firstWait: QuitWait.networkFirstWait)
        #expect(w.update(now: 14, stillSaving: [a]) == .wait(checkAt: 15))
        if case .alert = w.update(now: 15, stillSaving: [a]) {} else { Issue.record("no alert") }
    }

    @Test func theSecondAlertChangesInPlaceAndIsAnnouncedOnce() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a])
        guard case let .alert(c, _) = w.update(now: 20, stillSaving: [a]) else { Issue.record("no alert"); return }
        #expect(c.stage == .second)
        #expect(c.buttons == [.keepWaiting, .cancelQuit, .saveACopy, .quitAnyway])
        #expect(c.announcement == "Quit Anyway is now available")
        #expect(c.message.hasPrefix("\u{201C}Backup\u{201D} is still not answering. If you quit now, changes to \u{201C}Notes.md\u{201D} that are not saved will be lost."))
        #expect(c.message.hasSuffix("It is never half saved."))
        guard case let .alert(again, _) = w.update(now: 25, stillSaving: [a]) else { Issue.record("no alert"); return }
        #expect(again.announcement == nil)
    }

    @Test func quitAnywayAndSaveACopyAreOnlyInTheSecondAlert() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a])
        #expect(w.press(.quitAnyway, now: 6) == .ignored)
        #expect(w.press(.saveACopy, now: 6) == .ignored)
        _ = w.update(now: 20, stillSaving: [a])
        #expect(w.press(.quitAnyway, now: 20) == .quitAnyway)
        #expect(w.press(.saveACopy, now: 20) == .saveCopies(names: ["Notes.md"]))
    }

    @Test func keepWaitingStartsAnotherWaitAndTheAlertComesBack() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a])
        #expect(w.press(.keepWaiting, now: 6) == .keepWaiting)
        #expect(w.update(now: 8, stillSaving: [a]) == .wait(checkAt: 11))   // the same 5 s again
        if case .alert = w.update(now: 11, stillSaving: [a]) {} else { Issue.record("alert did not come back") }
        // Late in the second stage the wait is 15 s and the alert is the second one.
        _ = w.update(now: 21, stillSaving: [a])
        #expect(w.press(.keepWaiting, now: 21) == .keepWaiting)
        #expect(w.update(now: 30, stillSaving: [a]) == .wait(checkAt: 36))
        guard case let .alert(c, _) = w.update(now: 36, stillSaving: [a]) else { Issue.record("no alert"); return }
        #expect(c.stage == .second)
    }

    @Test func cancelQuitSaysWhatIsStillTrying() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a, b])
        #expect(w.press(.cancelQuit, now: 6) == .cancelQuit(banners: [
            "Couldn\u{2019}t finish saving \u{201C}Notes.md\u{201D} to \u{201C}Backup\u{201D}. Still trying.",
            "Couldn\u{2019}t finish saving \u{201C}Plan.md\u{201D} to \u{201C}Backup\u{201D}. Still trying."]))
    }

    @Test func everySaveEndingWhileTheAlertShowsQuitsAtOnce() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a, b])
        #expect(w.update(now: 7, stillSaving: [b]) != .quitNow)
        #expect(w.update(now: 8, stillSaving: []) == .quitNow)
        #expect(w.press(.quitAnyway, now: 9) == .ignored, "nothing is stuck any more")
    }

    @Test func manyDocumentsShowAListOfFiveAndTheRest() {
        var w = QuitWait(startedAt: 0)
        let docs = (1...8).map { QuitStuckDocument(name: "D\($0).md", volume: "Backup") }
        guard case let .alert(c, _) = w.update(now: 5, stillSaving: docs) else { Issue.record("no alert"); return }
        #expect(c.title == "Saving 8 documents is taking a long time")
        #expect(c.message == "The disk \u{201C}Backup\u{201D} is slow or not answering. IYAL is still waiting for:\nD1.md\nD2.md\nD3.md\nD4.md\nD5.md\nand 3 more\nYour changes are still in the window.")
    }

    @Test func differentVolumesNameTheVolumeOfEachFile() {
        var w = QuitWait(startedAt: 0)
        let docs = [a, QuitStuckDocument(name: "Z.md", volume: "Server")]
        guard case let .alert(c, _) = w.update(now: 5, stillSaving: docs) else { Issue.record("no alert"); return }
        #expect(c.message.hasPrefix("Some disks are slow or not answering. IYAL is still waiting for:\nNotes.md on Backup\nZ.md on Server"))
    }

    @Test func copiesShortenTheListAndMakeQuittingSafe() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a, b])
        _ = w.update(now: 20, stillSaving: [a, b])
        #expect(w.press(.saveACopy, now: 20) == .saveCopies(names: ["Notes.md", "Plan.md"]))
        w.copySaved(name: "Notes.md")
        #expect(w.press(.saveACopy, now: 21) == .saveCopies(names: ["Plan.md"]))
        #expect(w.currentContent?.message.contains("Notes.md") == false || w.currentContent?.message.contains("Plan.md") == true)
        w.copySaved(name: "Plan.md")
        #expect(w.currentContent?.message == "Copies of all 2 documents are saved. If you quit now, nothing is lost.")
        #expect(w.press(.saveACopy, now: 22) == .ignored)
        // A later update keeps the copies that were made.
        guard case let .alert(c, _) = w.update(now: 23, stillSaving: [a, b]) else { Issue.record("no alert"); return }
        #expect(c.message.hasPrefix("Copies of all 2"))
    }

    @Test func oneCopyOfOneDocumentUsesTheContractWords() {
        var w = QuitWait(startedAt: 0)
        _ = w.update(now: 5, stillSaving: [a])
        _ = w.update(now: 20, stillSaving: [a])
        w.copySaved(name: "Notes.md")
        #expect(w.currentContent?.message == "A copy of \u{201C}Notes.md\u{201D} is saved. If you quit now, nothing is lost.")
    }
}
