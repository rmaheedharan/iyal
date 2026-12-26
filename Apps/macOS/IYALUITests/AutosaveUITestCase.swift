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
        Self.putRecentsAside()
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
        Self.putRecentsBack()
        super.tearDown()
    }

    static let restoreKey = "IYALRestoreLastFolder"

    private static func defaults(_ args: [String]) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        task.arguments = args
        task.standardError = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        try? task.run()
        task.waitUntilExit()
    }

    /// The checkbox is kept in the app's own preferences. Tests start from the default (on) and never reopen the
    /// folder of an earlier launch. Both values are written as real booleans: the app reads them with `as? Bool`, which
    /// does not accept the text a launch argument gives (finding F1 in the PR), so launch arguments cannot set them.
    static func resetPreference() {
        defaults(["delete", bundleID, prefKey])
        defaults(["delete", bundleID, restoreKey])
    }

    static func setPreference(_ key: String, _ on: Bool) {
        defaults(["write", bundleID, key, "-bool", on ? "true" : "false"])
    }

    /// The app's own list of recent folders (application storage, not a workspace). It is put aside while a test runs, so
    /// a test never leaves a folder in it and never loses the list of the person who runs the tests.
    private static var recentsFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(bundleID).appendingPathComponent("RecentFolders.json")
    }
    private static var recentsBackup: URL { recentsFile.appendingPathExtension("ui-test-backup") }

    static func putRecentsAside() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: recentsFile.path), !fm.fileExists(atPath: recentsBackup.path) else { return }
        try? fm.moveItem(at: recentsFile, to: recentsBackup)
    }

    static func putRecentsBack() {
        let fm = FileManager.default
        try? fm.removeItem(at: recentsFile)
        if fm.fileExists(atPath: recentsBackup.path) { try? fm.moveItem(at: recentsBackup, to: recentsFile) }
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
        Self.setPreference(Self.restoreKey, false)
        if let autosave { Self.setPreference(Self.prefKey, autosave) }
        app = XCUIApplication()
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
