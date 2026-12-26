// covers: AC-DOC-010
// covers: AC-NFR-004
// Kill the app (force quit, SIGKILL) and read the file (M1-24c, S19 of implementation/audit/M1-31-AUTOSAVE-SAFETY.md).
// The text is typed one key at a time at the end of a known text, so every file the app could leave is the old text
// plus a prefix of what was typed. After each kill: the file is valid UTF-8, it is one of those states, the folder holds
// only the user's file, and a new launch shows no recovery screen and opens the same text. AC-DOC-010 is not changed.
import XCTest

final class AutosaveKillUITests: AutosaveUITestCase {
    private let base = "Base text\n"

    @MainActor private func start() throws {
        try write(base, "a.md")
        launch()
        openFolder()
        select("a.md")
    }

    /// The file is the old text plus a prefix of `typed`, and nothing else is in the folder.
    @MainActor private func assertAValidState(of typed: String, _ what: String, listing: Bool = true) throws {
        let text = try disk()
        XCTAssertTrue(text.hasPrefix(base), "\(what): the old text is not kept: \(text.debugDescription)")
        let added = String(text.dropFirst(base.count))
        XCTAssertTrue(typed.hasPrefix(added), "\(what): not a prefix of what was typed: \(added.debugDescription)")
        if listing {
            XCTAssertEqual(folderListing, ["a.md"], "\(what): the folder holds more than the user's file")
        } else if folderListing != ["a.md"] {
            XCTContext.runActivity(named: "\(what): extra files after the kill: \(folderListing)") { _ in }
        }
    }

    /// After a kill: a new launch opens the file with the same text and shows no recovery screen (AC-DOC-010).
    @MainActor private func assertNoRecoveryScreen(expecting text: String) throws {
        launch()
        XCTAssertTrue(app.sheets.count == 0, "A sheet appeared after the restart")
        XCTAssertTrue(app.dialogs.count == 0, "A dialog appeared after the restart")
        let words = NSPredicate(format: "label CONTAINS[c] 'recover' OR value CONTAINS[c] 'recover' OR label CONTAINS[c] 'restore'")
        XCTAssertEqual(app.staticTexts.matching(words).count, 0, "A recovery screen appeared")
        openFolder()
        select("a.md")
        XCTAssertEqual(editorText, text, "The reopened file shows other text than the disk")
        XCTAssertFalse(isEdited("a.md"))
    }

    /// S19 (a): killed after the pause: the autosave is on disk, exactly.
    @MainActor func testKillAfterThePauseKeepsTheAutosavedText() throws {
        try start()
        typeAtEnd("abc")
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" }, "The autosave did not finish; title is \(windowTitle)")
        forceQuit()
        XCTAssertEqual(try disk(), base + "abc")
        XCTAssertEqual(folderListing, ["a.md"])
        try assertNoRecoveryScreen(expecting: base + "abc")
    }

    /// S19 (b): killed while typing, before any autosave: the file is the old text or a prefix state, never a mix.
    @MainActor func testKillWhileTypingLeavesAValidFile() throws {
        try start()
        let typed = "0123456789"
        editor.click()
        app.typeKey(.downArrow, modifierFlags: .command)
        for ch in typed {
            app.typeText(String(ch))
            pause(0.2)
        }
        forceQuit()
        try assertAValidState(of: typed, "kill while typing")
        // Less than 2 s since the last key and less than 10 s since the first one: nothing was due yet.
        XCTAssertEqual(try disk(), base, "A write happened before any autosave was due")
        try assertNoRecoveryScreen(expecting: try disk())
    }

    /// S19 (c): killed at the moment of the autosave (several times, a little before to a little after the 2 s pause):
    /// the file is the old text or the new text, never a mix or a cut-off file. Extra files are logged, not failed.
    @MainActor func testKillAroundTheAutosaveLeavesTheOldOrTheNewText() throws {
        let typed = "XYZ"
        var seen = Set<String>()
        for delay in [1.9, 2.0, 2.05] {
            try write(base, "a.md")
            for name in folderListing where name != "a.md" { try? FileManager.default.removeItem(at: dir.appendingPathComponent(name)) }
            launch()
            openFolder()
            select("a.md")
            typeAtEnd(typed)
            pause(delay)
            forceQuit()
            try assertAValidState(of: typed, "kill at \(delay) s", listing: false)
            let text = try disk()
            XCTAssertTrue(text == base || text == base + typed, "kill at \(delay) s: \(text.debugDescription) is neither the old nor the new text")
            seen.insert(text == base ? "old" : "new")
        }
        XCTContext.runActivity(named: "states seen: \(seen.sorted())") { _ in }
        try assertNoRecoveryScreen(expecting: try disk())
    }
}
