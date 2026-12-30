// covers: AC-DOC-010
// covers: AC-DOC-006
// Quit while a save hangs (REL-1226-F1, UXC-QUIT-01): the app's quit guard with a save that does not end. The clock, the
// alert and the buttons are given by the test; the words and the timing rules are tested in QuitWaitTests (Linux).
import AppKit
import MarkdownParser
import XCTest
@testable import IYAL

@MainActor
final class QuitHangTests: XCTestCase {
    private final class Gate: @unchecked Sendable { let semaphore = DispatchSemaphore(value: 0); func open() { semaphore.signal() } }

    private final class Clock { var now: TimeInterval = 1000; var reads = 0 }

    private struct Fixture {
        let delegate: AppDelegate
        let model: WorkspaceModel
        let gate: Gate
        let clock: Clock
        let file: URL
        let coordinator: WindowCoordinator   // the registry holds windows weakly, so the test keeps this one alive
        var alerts: Alerts
    }

    private final class Alerts {
        var shown: [QuitAlertContent] = []
        var press: ((QuitButton) -> Void)?
        var closed = 0
        var replies: [Bool] = []
    }

    private func make() async throws -> Fixture {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-hang-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("A.md")
        try Data("A".utf8).write(to: file)
        let suite = "iyal-hang-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let settings = AutosaveSettings(defaults: defaults)
        settings.isOn = true
        let model = WorkspaceModel(autosave: settings)
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("A.md")
        model.text = "A1"
        let gate = Gate()
        model.makeSafeSave = { SafeSave(beforeSwap: { _ in gate.semaphore.wait() }) }   // the save hangs until the gate opens
        addTeardownBlock { gate.open(); gate.open() }
        let delegate = AppDelegate()
        let clock = Clock()
        let alerts = Alerts()
        delegate.quitClock = { clock.reads += 1; return clock.now }
        delegate.quitPoll = .milliseconds(5)
        delegate.showHungSaveAlert = { content, press in alerts.shown.append(content); alerts.press = press }
        delegate.closeHungSaveAlert = { alerts.closed += 1 }
        delegate.replyToQuit = { alerts.replies.append($0) }
        delegate.quitAgain = {}
        let coordinator = WindowCoordinator(model: model, registry: delegate.registry)
        delegate.registry.add(coordinator)
        return Fixture(delegate: delegate, model: model, gate: gate, clock: clock, file: file, coordinator: coordinator, alerts: alerts)
    }

    /// The wait reads the clock once when it starts and again at every turn. The test moves the clock only after that, so the
    /// start time is the one the test expects, however late the wait task begins.
    private func waitUntilItIsWaiting(_ f: Fixture) async {
        let started = await until { f.clock.reads >= 2 }
        XCTAssertTrue(started)
    }

    private func until(_ seconds: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    func testASaveThatEndsInTimeQuitsWithNoAlert() async throws {
        let f = try await make()
        XCTAssertEqual(f.delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        await waitUntilItIsWaiting(f)
        f.clock.now += 3
        f.gate.open()
        let replied = await until { !f.alerts.replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(f.alerts.replies, [true])
        XCTAssertTrue(f.alerts.shown.isEmpty)
    }

    func testAHangingSaveShowsTheFirstAlertAndCancelQuitKeepsTheEditsAndShowsTheBanner() async throws {
        let f = try await make()
        XCTAssertEqual(f.delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        await waitUntilItIsWaiting(f)
        f.clock.now += 5
        let shown = await until { !f.alerts.shown.isEmpty }
        XCTAssertTrue(shown)
        XCTAssertEqual(f.alerts.shown.first?.stage, .first)
        XCTAssertEqual(f.alerts.shown.first?.buttons, [.keepWaiting, .cancelQuit])
        f.alerts.press?(.cancelQuit)
        let replied = await until { !f.alerts.replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(f.alerts.replies, [false])
        XCTAssertEqual(f.model.text, "A1")
        XCTAssertTrue(f.model.isEdited)
        guard case .savingSlow(let text)? = f.model.autosaveProblem else { return XCTFail("no banner") }
        XCTAssertTrue(text.hasPrefix("Couldn\u{2019}t finish saving \u{201C}A.md\u{201D}"))
        XCTAssertTrue(text.hasSuffix("Still trying."))
    }

    func testTheSecondAlertOffersQuitAnywayAndItEndsTheApp() async throws {
        let f = try await make()
        XCTAssertEqual(f.delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        await waitUntilItIsWaiting(f)
        f.clock.now += 5
        _ = await until { !f.alerts.shown.isEmpty }
        f.clock.now += 15
        let second = await until { f.alerts.shown.last?.stage == .second }
        XCTAssertTrue(second)
        XCTAssertEqual(f.alerts.shown.last?.buttons, [.keepWaiting, .cancelQuit, .saveACopy, .quitAnyway])
        XCTAssertEqual(f.alerts.shown.last?.buttons.first, .keepWaiting, "the safe choice is the default")
        f.alerts.press?(.quitAnyway)
        let replied = await until { !f.alerts.replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(f.alerts.replies, [true])
    }

    func testTheSaveEndingWhileTheAlertShowsClosesItAndQuits() async throws {
        let f = try await make()
        XCTAssertEqual(f.delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        await waitUntilItIsWaiting(f)
        f.clock.now += 5
        _ = await until { !f.alerts.shown.isEmpty }
        f.gate.open()
        let replied = await until { !f.alerts.replies.isEmpty }
        XCTAssertTrue(replied)
        XCTAssertEqual(f.alerts.replies, [true])
        XCTAssertGreaterThanOrEqual(f.alerts.closed, 1)
        XCTAssertEqual(try String(contentsOf: f.file, encoding: .utf8), "A1")
    }

    func testSaveACopyAsksForTheCopyAndKeepsTheAlert() async throws {
        let f = try await make()
        var copied: [String] = []
        f.delegate.saveCopy = { model in copied.append(model.documentName); return true }
        XCTAssertEqual(f.delegate.applicationShouldTerminate(NSApplication.shared), .terminateLater)
        await waitUntilItIsWaiting(f)
        f.clock.now += 5
        _ = await until { !f.alerts.shown.isEmpty }
        f.clock.now += 15
        _ = await until { f.alerts.shown.last?.stage == .second }
        f.alerts.press?(.saveACopy)
        let afterCopy = await until { f.alerts.shown.last?.message.contains("A copy of") == true }
        XCTAssertTrue(afterCopy)
        XCTAssertEqual(copied, ["A.md"])
        XCTAssertTrue(f.alerts.replies.isEmpty, "the quit still waits")
    }
}
