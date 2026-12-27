// Shared helpers for the autosave UI tests (M1-24c): a temp folder outside any repository, opening it through the real
// Open Folder panel, the window title, files on disk, and force quit. Test code only; the app has no test hook.
import AppKit
import XCTest

class AutosaveUITestCase: XCTestCase {
    static let bundleID = "io.github.rmaheedharan.iyal"
    static let prefKey = "IYAL.saveAutomatically"

    var app: XCUIApplication!
    var dir: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .resolvingSymlinksInPath()
            .appendingPathComponent("iyal-ui-autosave-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        for runner in NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID) { runner.forceTerminate() }
        if let dir {
            chmod(dir.path, 0o755)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] {
                chmod(dir.appendingPathComponent(name).path, 0o644)
            }
            try? FileManager.default.removeItem(at: dir)
        }
        super.tearDown()
    }

    // MARK: Files

    func write(_ text: String, _ name: String) throws {
        try Data(text.utf8).write(to: dir.appendingPathComponent(name))
    }

    func disk(_ name: String = "a.md") throws -> String {
        let data = try Data(contentsOf: dir.appendingPathComponent(name))
        return try XCTUnwrap(String(data: data, encoding: .utf8), "\(name) is not valid UTF-8")
    }

    var folderListing: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
    }

    // MARK: Waiting

    @discardableResult
    @MainActor func wait(_ seconds: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return condition()
    }

    @MainActor func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    // MARK: The app

    /// `autosave`: nil leaves the preference alone; true or false sets it for this launch only (argument domain).
    @MainActor func launch(autosave: Bool? = true) {
        app = XCUIApplication()
        // After a test closed the last window, macOS would bring the app back with no window at all.
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES"]
        // The UI test runner is sandboxed: it cannot write the app's preferences or its list of recent folders. So the
        // checkbox is set through Settings, and the recent folders are cleared through File > Open Recent at the end.
        addTeardownBlock { @MainActor [self] in
            guard app.state == .runningForeground || app.state == .runningBackground else { return }
            setAutosave(true)
            clearRecents()
        }
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20), "No window appeared")
        if let autosave { setAutosave(autosave) }
    }

    /// Sets the Settings checkbox through the real Settings window, then closes it.
    @MainActor func setAutosave(_ on: Bool) {
        app.typeKey(",", modifierFlags: .command)
        let box = settingsCheckbox()
        guard box.waitForExistence(timeout: 10) else { return XCTFail("No Settings checkbox") }
        if isOn(box) != on { box.click() }
        XCTAssertTrue(wait(5) { self.isOn(self.settingsCheckbox()) == on }, "The checkbox did not change to \(on)")
        closeSettings()
    }

    /// Settings is a window of its own: close it with its close button, so the next key goes to the document window.
    @MainActor func closeSettings() {
        let settings = app.windows.matching(NSPredicate(format: "title ENDSWITH 'Settings'")).firstMatch
        if settings.exists {
            let close = settings.buttons[XCUIIdentifierCloseWindow]
            if close.exists { close.click() } else { app.typeKey("w", modifierFlags: .command) }
        }
        XCTAssertTrue(wait(5) { !settings.exists }, "Settings did not close")
    }

    /// File > Open Recent > Clear Menu, so a test leaves no folder in the app's list (the first launch of the older UI
    /// test expects none). Best effort.
    @MainActor func clearRecents() {
        app.menuBars.menuBarItems["File"].click()
        app.menuBars.menuItems["Open Recent"].click()
        let clear = app.menuItems.matching(identifier: "Clear Menu").firstMatch
        if clear.waitForExistence(timeout: 2) { clear.click() } else { app.typeKey(.escape, modifierFlags: []); app.typeKey(.escape, modifierFlags: []) }
    }

    /// The red close button of the document window (what a person clicks; it asks the window's delegate first).
    @MainActor func clickCloseButton() {
        let close = documentWindow.buttons[XCUIIdentifierCloseWindow]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "No close button")
        close.click()
    }

    /// Writes what the app shows into the test report, to read a failure without a Mac.
    @MainActor func attachScreen(_ name: String) {
        let text = XCTAttachment(string: app.debugDescription)
        text.name = name
        text.lifetime = .keepAlways
        add(text)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Opens `dir` through the Open Folder panel (Cmd+O, Go to Folder, Open). Waits until the window shows the folder.
    @MainActor func openFolder() {
        app.typeKey("o", modifierFlags: .command)
        pause(1)
        app.typeKey("g", modifierFlags: [.command, .shift])
        pause(0.5)
        app.typeText(dir.path)
        pause(0.5)
        app.typeKey(.return, modifierFlags: [])  // go to the folder
        pause(1)
        app.typeKey(.return, modifierFlags: [])  // Open
        let name = dir.lastPathComponent
        XCTAssertTrue(wait(15) { self.app.windows.matching(NSPredicate(format: "title == %@", name)).count > 0 },
                      "The window never showed the folder; windows: \(app.windows.allElementsBoundByIndex.map(\.title))")
    }

    @MainActor func select(_ name: String) {
        let row = app.staticTexts[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(name) is not in the sidebar")
        row.click()
        XCTAssertTrue(wait(10) { self.windowTitle.hasPrefix(name) }, "\(name) did not open; title is \(self.windowTitle)")
    }

    /// The document window (the one with the editor), not Settings.
    @MainActor var documentWindow: XCUIElement { app.windows.containing(.textView, identifier: nil).firstMatch }
    @MainActor var windowTitle: String { documentWindow.title }
    @MainActor var editor: XCUIElement { documentWindow.textViews.firstMatch }
    @MainActor var editorText: String { (editor.value as? String) ?? "" }
    @MainActor var banner: XCUIElement { app.descendants(matching: .any).matching(identifier: "autosave-banner").firstMatch }

    /// Puts the cursor at the end of the text and types `text`.
    @MainActor func typeAtEnd(_ text: String) {
        editor.click()
        app.typeKey(.downArrow, modifierFlags: .command)
        app.typeText(text)
    }

    @MainActor func isEdited(_ name: String) -> Bool { windowTitle == "\(name) \u{2014} Edited" }

    @MainActor func forceQuit() {
        for runner in NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID) { runner.forceTerminate() }
        XCTAssertTrue(wait(10) { NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty },
                      "The app did not stop")
    }

    @MainActor func settingsCheckbox() -> XCUIElement {
        app.checkBoxes.matching(identifier: "save-automatically").firstMatch
    }

    @MainActor func isOn(_ box: XCUIElement) -> Bool { "\(box.value ?? "")" == "1" }
}
