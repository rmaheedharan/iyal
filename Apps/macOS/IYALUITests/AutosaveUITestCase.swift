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
        Self.resetPreference()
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
        Self.resetPreference()
        super.tearDown()
    }

    /// The checkbox is kept in the app's own preferences. Tests start from the default (on).
    static func resetPreference() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        task.arguments = ["delete", bundleID, prefKey]
        task.standardError = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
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
        app.launchArguments += ["-IYALRestoreLastFolder", "NO"]
        if let autosave { app.launchArguments += ["-\(Self.prefKey)", autosave ? "YES" : "NO"] }
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20), "No window appeared")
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
        XCTAssertTrue(wait(15) { self.app.windows.firstMatch.title == self.dir.lastPathComponent },
                      "The window never showed the folder; title is \(app.windows.firstMatch.title)")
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
