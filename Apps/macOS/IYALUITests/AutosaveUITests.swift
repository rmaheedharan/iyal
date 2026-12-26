// covers: AC-DOC-010
// covers: AC-DOC-006
// covers: AC-WORK-006
// UI checks for UXC-AUTOSAVE-01 (M1-24c): the Edited title (E01..E03, E06), when autosave runs (T01, T05, T06), closing
// and switching without a sheet (L01, L06), blocked and failed banners (B01, B02, B05), and the Settings checkbox
// (O01..O04). Safety items S04, S06, S08, S16, S17, S18 of implementation/audit/M1-31-AUTOSAVE-SAFETY.md. Every test
// uses a fresh temp folder outside any repository and the real Open Folder panel. Time is real, so waits are generous.
import XCTest

final class AutosaveUITests: AutosaveUITestCase {
    @MainActor private func open(_ files: [String: String] = ["a.md": "Hello"], select name: String = "a.md",
                      autosave: Bool? = true) throws {
        for (file, text) in files { try write(text, file) }
        launch(autosave: autosave)
        openFolder()
        select(name)
    }

    // MARK: E and T

    /// E01, E02, T01: typing shows `— Edited` (no other mark), the pause writes the file, the mark goes away.
    @MainActor func testTheTitleSaysEditedThenTheAutosaveClearsIt() throws {
        try open()
        typeAtEnd(" world")
        XCTAssertTrue(isEdited("a.md"), "Title after typing: \(windowTitle)")
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" }, "The mark did not clear; title is \(windowTitle)")
        XCTAssertEqual(try disk(), "Hello world")
        XCTAssertTrue(app.sheets.count == 0, "A sheet appeared for a normal autosave (L06)")
        XCTAssertFalse(banner.exists)
    }

    /// T01: typing without a 2 second pause is still written at the latest after 10 seconds.
    @MainActor func testTypingWithoutAPauseIsWrittenWithinTenSeconds() throws {
        try open()
        editor.click()
        app.typeKey(.downArrow, modifierFlags: .command)
        let start = Date()
        var written: TimeInterval?
        var n = 0
        while Date().timeIntervalSince(start) < 15 {
            app.typeText("x")
            n += 1
            pause(0.5)  // never a 2 second pause
            if written == nil, let text = try? disk(), text != "Hello" { written = Date().timeIntervalSince(start) }
        }
        let seen = try XCTUnwrap(written, "Nothing was written in 15 seconds of typing")
        XCTAssertLessThanOrEqual(seen, 12.5, "First write came after \(seen) s (limit 10 s plus one save and our poll)")
        XCTAssertGreaterThan(n, 10)
    }

    /// E03: a save that ends while the user keeps typing clears the mark, and the next key sets it again.
    @MainActor func testTheMarkComesBackWithTheNextKeyAfterASave() throws {
        try open()
        typeAtEnd("1")
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" })
        app.typeText("2")
        XCTAssertTrue(isEdited("a.md"), "Title after the next key: \(windowTitle)")
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" })
        XCTAssertEqual(try disk(), "Hello12")
    }

    /// T05: Cmd+S writes at once, without waiting for the pause.
    @MainActor func testCommandSWritesAtOnce() throws {
        try open()
        typeAtEnd("!")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(wait(1.5) { self.windowTitle == "a.md" }, "Cmd+S did not save at once; title is \(windowTitle)")
        XCTAssertEqual(try disk(), "Hello!")
    }

    /// T06, S16: an autosave does not move the cursor and does not take focus: the next key lands where it should.
    @MainActor func testAnAutosaveDoesNotMoveTheCursor() throws {
        try open()
        typeAtEnd("ab")
        app.typeKey(.leftArrow, modifierFlags: [])  // between a and b
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" })
        app.typeText("Z")  // no click: focus must still be in the editor
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" })
        XCTAssertEqual(try disk(), "HelloaZb")
        XCTAssertEqual(editorText, "HelloaZb")
    }

    /// T04, S16: undo still works across an autosave, and the undone text is written by the next autosave.
    @MainActor func testUndoWorksAcrossAnAutosave() throws {
        try open()
        typeAtEnd(" more")
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" })
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(isEdited("a.md"), "Undo after an autosave should make the document edited; title is \(windowTitle)")
        XCTAssertTrue(wait(8) { self.windowTitle == "a.md" })
        XCTAssertEqual(try disk(), "Hello")
    }

    // MARK: L

    /// L01, S17: picking another file flushes first and shows no sheet.
    @MainActor func testSwitchingFilesSavesWithoutASheet() throws {
        try open(["a.md": "Hello", "b.md": "Other"])
        typeAtEnd("!")
        app.staticTexts["b.md"].firstMatch.click()
        pause(0.3)
        XCTAssertTrue(app.sheets.count == 0, "A sheet appeared when switching files")
        XCTAssertTrue(wait(5) { self.windowTitle.hasPrefix("b.md") })
        XCTAssertEqual(try disk(), "Hello!")
        XCTAssertEqual(try disk("b.md"), "Other")
    }

    /// L01, S17: closing the window flushes first and shows no sheet.
    @MainActor func testClosingTheWindowSavesWithoutASheet() throws {
        try open()
        typeAtEnd("!")
        app.typeKey("w", modifierFlags: .command)
        pause(0.3)
        XCTAssertTrue(app.sheets.count == 0, "A sheet appeared when closing")
        XCTAssertTrue(wait(8) { (try? self.disk()) == "Hello!" }, "Closing did not save the edit")
        if !wait(15, { !self.documentWindow.exists }) { attachScreen("window after Cmd+W") }
        XCTAssertFalse(documentWindow.exists, "The window did not close after the flush (windows: \(app.windows.count))")
    }

    /// L01, S17: quitting flushes first, shows no alert, and the app ends.
    @MainActor func testQuittingSavesWithoutAsking() throws {
        try open()
        typeAtEnd("!")
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(wait(10) { self.app.state == .notRunning }, "The app did not quit; it may be asking")
        XCTAssertEqual(try disk(), "Hello!")
    }

    // MARK: B

    /// B01, S08: a read-only file is never written and never retried; the banner says so and the mark stays on.
    @MainActor func testAReadOnlyFileShowsTheBannerAndIsNotWritten() throws {
        try write("Locked", "ro.md")
        chmod(dir.appendingPathComponent("ro.md").path, 0o444)
        try open(["a.md": "Hello"], select: "ro.md")
        typeAtEnd("!")
        XCTAssertTrue(banner.waitForExistence(timeout: 8), "No banner for a read-only file")
        XCTAssertTrue(app.staticTexts["The file is read-only. The file on disk was not changed."].exists)
        XCTAssertTrue(isEdited("ro.md"), "The mark must stay on; title is \(windowTitle)")
        pause(12)  // longer than the 10 s retry of a failed save: a read-only file has no retry
        XCTAssertEqual(try disk("ro.md"), "Locked")
        XCTAssertTrue(isEdited("ro.md"))
        XCTAssertFalse(app.buttons["Try Again"].exists, "A read-only file has no Try Again")
    }

    /// B02, S06, AC-WORK-006: a file changed on disk is never overwritten by an autosave.
    @MainActor func testAFileChangedOnDiskIsNotOverwritten() throws {
        try open()
        typeAtEnd(" mine")
        try write("Theirs", "a.md")  // before the 2 second pause is over
        let change = app.descendants(matching: .any).matching(identifier: "external-change-banner").firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 10), "No changed-on-disk banner")
        pause(12)
        XCTAssertEqual(try disk(), "Theirs", "Autosave overwrote a file that changed on disk")
        XCTAssertTrue(isEdited("a.md"), "The mark must stay on; title is \(windowTitle)")
    }

    /// B05, E06: a failed save keeps the mark and shows the banner with Try Again; the retry works when the cause is gone.
    @MainActor func testAFailedSaveShowsTryAgainAndWorksAfterTheFix() throws {
        try open()
        typeAtEnd("!")
        chmod(dir.path, 0o555)  // the safe save writes a staged copy next to the file: it cannot
        XCTAssertTrue(banner.waitForExistence(timeout: 10), "No banner for a failed save")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@",
                                                           "could not be saved", "could not be saved")).count > 0)
        XCTAssertTrue(isEdited("a.md"), "Title: \(windowTitle)")
        XCTAssertEqual(try disk(), "Hello")
        chmod(dir.path, 0o755)
        let again = app.buttons["Try Again"]
        XCTAssertTrue(again.waitForExistence(timeout: 2))
        again.click()
        XCTAssertTrue(wait(5) { self.windowTitle == "a.md" }, "Try Again did not save; title is \(windowTitle)")
        XCTAssertFalse(banner.exists)
        XCTAssertEqual(try disk(), "Hello!")
    }

    // MARK: O

    /// O01, O02: the checkbox exists, is on by default, and its state is kept between launches.
    @MainActor func testTheSettingsCheckboxIsOnByDefaultAndKept() throws {
        try write("Hello", "a.md")
        launch(autosave: nil)
        app.typeKey(",", modifierFlags: .command)
        var box = settingsCheckbox()
        XCTAssertTrue(box.waitForExistence(timeout: 10), "No Settings checkbox")
        XCTAssertEqual(box.label, "Save changes automatically")
        XCTAssertTrue(isOn(box), "Autosave must be on by default")
        box.click()
        XCTAssertTrue(wait(3) { !self.isOn(self.settingsCheckbox()) })
        app.terminate()
        launch(autosave: nil)
        app.typeKey(",", modifierFlags: .command)
        box = settingsCheckbox()
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        XCTAssertFalse(isOn(box), "The choice was not kept between launches")
        box.click()  // leave it on
        XCTAssertTrue(wait(3) { self.isOn(self.settingsCheckbox()) })
        closeSettings()
        XCTAssertEqual(folderListing, ["a.md"], "Settings must write nothing into the folder")
    }

    /// O03, S18: with the checkbox off there is no timer: the dot logic and the sheet of UXC-EDIT-01 apply; Cmd+S saves.
    @MainActor func testWithAutosaveOffNothingIsWrittenAndTheSheetAsks() throws {
        try open(autosave: false)
        typeAtEnd("!")
        pause(13)  // more than the 10 s longest wait
        XCTAssertEqual(try disk(), "Hello", "Autosave wrote while it is off")
        XCTAssertTrue(isEdited("a.md"))
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(documentWindow.sheets.firstMatch.waitForExistence(timeout: 5), "No unsaved-changes sheet")
        app.typeKey(.escape, modifierFlags: [])  // Cancel: nothing changes
        XCTAssertTrue(wait(3) { self.documentWindow.sheets.count == 0 })
        XCTAssertEqual(try disk(), "Hello")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(wait(3) { self.windowTitle == "a.md" })
        XCTAssertEqual(try disk(), "Hello!")
    }

    /// O04, S18: turning it on with an edit pending writes at once; turning it off keeps a pending edit.
    @MainActor func testTurningTheSettingOnWritesAPendingEditAtOnce() throws {
        try open(autosave: nil)
        app.typeKey(",", modifierFlags: .command)
        var box = settingsCheckbox()
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        if isOn(box) { box.click() }  // off
        XCTAssertTrue(wait(3) { !self.isOn(self.settingsCheckbox()) })
        closeSettings()
        typeAtEnd("!")
        XCTAssertTrue(isEdited("a.md"), "The key did not reach the editor; title is \(windowTitle)")
        pause(3)
        XCTAssertEqual(try disk(), "Hello", "Autosave wrote while it is off")
        app.typeKey(",", modifierFlags: .command)
        box = settingsCheckbox()
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        box.click()  // on: flush at once
        XCTAssertTrue(wait(3) { self.isOn(self.settingsCheckbox()) }, "The checkbox did not turn on")
        let turnedOn = Date()
        if !wait(6, { (try? self.disk()) == "Hello!" }) { attachScreen("after turning autosave on") }
        XCTAssertEqual(try disk(), "Hello!", "Turning autosave on did not write (the checkbox shows on)")
        let took = Date().timeIntervalSince(turnedOn)
        XCTContext.runActivity(named: "write after turning autosave on: \(took) s") { _ in }
        XCTAssertLessThan(took, 1.9, "Turning autosave on must write at once (O04), not wait for the 2 s pause")
        XCTAssertTrue(wait(3) { self.windowTitle == "a.md" })
        // Off again with an edit pending: the edit stays and the document stays edited.
        closeSettings()
        typeAtEnd("?")
        app.typeKey(",", modifierFlags: .command)
        settingsCheckbox().click()  // off
        XCTAssertTrue(wait(3) { !self.isOn(self.settingsCheckbox()) })
        closeSettings()
        XCTAssertTrue(isEdited("a.md"), "The pending edit must stay; title is \(windowTitle)")
        XCTAssertEqual(editorText, "Hello!?")
        // leave it on for the next test
        app.typeKey(",", modifierFlags: .command)
        settingsCheckbox().click()
        closeSettings()
    }
}
