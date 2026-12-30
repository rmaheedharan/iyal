// covers: AC-DOC-010
// Quit with autosave on (UXC-AUTOSAVE-01-L01, L02, L05): every window is saved first; only a failed save asks. The app's own
// quit guard runs; the alert, the late answer and the second quit are given by the test.
import AppKit
import XCTest
@testable import IYAL

@MainActor
final class AutosaveQuitTests: XCTestCase {
    /// One user quitting: collects the answers of the quit guard until the app quits or stays.
    @MainActor private final class Quit {
        let delegate = AppDelegate()
        let coordinators: [WindowCoordinator]
        private(set) var asked: [String] = []
        private(set) var lateReplies: [Bool] = []

        init(_ models: [WorkspaceModel]) {
            let registry = delegate.registry
            coordinators = models.map { WindowCoordinator(model: $0, registry: registry) }
            coordinators.forEach(registry.add)
        }

        func run(_ choice: @escaping (WorkspaceModel) -> UnsavedChoice) async -> Bool {
            asked = []
            lateReplies = []
            delegate.askUnsaved = { [unowned self] in asked.append($0.model.documentName); return choice($0.model) }
            let (answers, answer) = AsyncStream.makeStream(of: Bool.self)
            var secondQuit = false
            delegate.replyToQuit = { [unowned self] in lateReplies.append($0); answer.yield($0) }
            delegate.quitAgain = { secondQuit = true }
            while true {
                switch delegate.applicationShouldTerminate(NSApplication.shared) {
                case .terminateNow: return true
                case .terminateLater:
                    var quits = false
                    for await reply in answers { quits = reply; break }
                    await Task.yield()
                    if quits { return true }
                    if !secondQuit { return false }
                    secondQuit = false
                default: return false
                }
            }
        }
    }

    private func makeModel(_ text: String, edit: String?, on: Bool = true) async throws -> (URL, WorkspaceModel, ManualClock) {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-quit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("\(text).md")
        try Data(text.utf8).write(to: file)
        let suite = "iyal-quit-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let settings = AutosaveSettings(defaults: defaults)
        settings.isOn = on
        let model = WorkspaceModel(autosave: settings)
        let time = ManualClock()
        model.autosave.clock = time.clock
        model.open(folder: dir)
        await model.loadTask?.value
        model.selectRow("\(text).md")
        XCTAssertNotNil(model.selection)
        if let edit { model.text = edit }
        return (file, model, time)
    }

    private func disk(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func testQuitSavesEveryWindowWithoutAsking() async throws {
        let (a, first, _) = try await makeModel("A", edit: "A1")
        let (b, second, _) = try await makeModel("B", edit: "B1")
        let (_, clean, _) = try await makeModel("C", edit: nil)
        let quit = Quit([first, second, clean])
        let quits = await quit.run { _ in .cancel }
        XCTAssertTrue(quits)
        XCTAssertEqual(quit.asked, [])
        XCTAssertEqual(quit.lateReplies, [true])
        XCTAssertEqual(try disk(a), "A1")
        XCTAssertEqual(try disk(b), "B1")
    }

    func testOnlyTheWindowThatCouldNotSaveAsks() async throws {
        let (a, good, _) = try await makeModel("A", edit: "A1")
        let (b, bad, time) = try await makeModel("B", edit: "B1")
        bad.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        let quit = Quit([good, bad])

        let cancelled = await quit.run { _ in .cancel }
        XCTAssertFalse(cancelled)
        XCTAssertEqual(quit.asked, ["B.md"])
        XCTAssertEqual(try disk(a), "A1")
        XCTAssertEqual(try disk(b), "B")
        XCTAssertEqual(bad.text, "B1")
        XCTAssertTrue(time.hasTimer, "autosave goes on after Cancel")

        let failed = await quit.run { _ in .save }
        XCTAssertFalse(failed, "still full: the app stays open")
        XCTAssertTrue(bad.isEdited)

        let dropped = await quit.run { _ in .dontSave }
        XCTAssertTrue(dropped)
        XCTAssertEqual(try disk(b), "B")
    }

    /// Don't Save in one window, then a question in the next: no timer may write the dropped text meanwhile.
    func testNoAutosaveWhileTheQuitQuestionsAreUp() async throws {
        let full: @Sendable () -> SafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        let (a, first, time) = try await makeModel("A", edit: "A1")
        let (_, second, _) = try await makeModel("B", edit: "B1")
        first.makeSafeSave = full
        second.makeSafeSave = full
        let quit = Quit([first, second])
        let quits = await quit.run { model in
            first.makeSafeSave = { SafeSave() }  // there is room again
            time.advance(120)
            XCTAssertFalse(first.isSaving, "asking about \(model.documentName)")
            return .dontSave
        }
        XCTAssertTrue(quits)
        XCTAssertEqual(quit.asked, ["A.md", "B.md"])
        XCTAssertEqual(try disk(a), "A")
    }

    func testAFileChangedOnDiskAsksAndIsNotOverwritten() async throws {
        let (a, model, _) = try await makeModel("A", edit: "A1")
        try Data("theirs".utf8).write(to: a)
        let quit = Quit([model])
        let quits = await quit.run { _ in .save }
        XCTAssertFalse(quits)
        XCTAssertEqual(quit.asked, ["A.md"])
        XCTAssertEqual(try disk(a), "theirs")
        XCTAssertEqual(model.text, "A1")
    }

    func testWithAutosaveOffQuitAsksAsBefore() async throws {
        let (a, model, _) = try await makeModel("A", edit: "A1", on: false)
        let quit = Quit([model])
        let cancelled = await quit.run { _ in .cancel }
        XCTAssertFalse(cancelled)
        XCTAssertEqual(quit.asked, ["A.md"])
        XCTAssertEqual(try disk(a), "A")
    }

    /// T02: the app goes to the background.
    func testLeavingTheAppSavesAtOnce() async throws {
        let (a, model, _) = try await makeModel("A", edit: "A1")
        let quit = Quit([model])
        quit.delegate.applicationDidResignActive(Notification(name: NSApplication.didResignActiveNotification))
        XCTAssertTrue(model.isSaving)
        await model.waitForSaves()
        XCTAssertEqual(try disk(a), "A1")
    }

    // TABS-1 (UXC-TABS-01 C02, C03): several edited tabs are several windows; the quit guard asks one by one.
    func testCancelOnTheFirstOfTwoEditedTabsStopsTheQuitAndKeepsBothTexts() async throws {
        let (a, modelA, _) = try await makeModel("A", edit: "A1", on: false)
        let (b, modelB, _) = try await makeModel("B", edit: "B1", on: false)
        let quit = Quit([modelA, modelB])
        let quits = await quit.run { _ in .cancel }
        XCTAssertFalse(quits)
        XCTAssertEqual(quit.asked, ["A.md"])   // Cancel stopped the rest
        XCTAssertEqual(modelA.text, "A1"); XCTAssertEqual(modelB.text, "B1")
        XCTAssertEqual(try disk(a), "A"); XCTAssertEqual(try disk(b), "B")
    }

    func testDontSaveOnTheFirstThenCancelOnTheSecondStopsTheQuit() async throws {
        let (a, modelA, _) = try await makeModel("A", edit: "A1", on: false)
        let (b, modelB, _) = try await makeModel("B", edit: "B1", on: false)
        let quit = Quit([modelA, modelB])
        let quits = await quit.run { $0 === modelA ? .dontSave : .cancel }
        XCTAssertFalse(quits)
        XCTAssertEqual(quit.asked, ["A.md", "B.md"])
        XCTAssertEqual(modelB.text, "B1")   // the tab that was cancelled keeps its edits
        XCTAssertEqual(try disk(a), "A"); XCTAssertEqual(try disk(b), "B")
    }

    func testSaveOnBothEditedTabsSavesBothAndQuits() async throws {
        let (a, modelA, _) = try await makeModel("A", edit: "A1", on: false)
        let (b, modelB, _) = try await makeModel("B", edit: "B1", on: false)
        let quit = Quit([modelA, modelB])
        let quits = await quit.run { _ in .save }
        XCTAssertTrue(quits)
        XCTAssertEqual(quit.asked, ["A.md", "B.md"])
        await modelA.waitForSaves(); await modelB.waitForSaves()
        XCTAssertEqual(try disk(a), "A1"); XCTAssertEqual(try disk(b), "B1")
    }

    /// C02: Cancel on the close of one edited tab keeps the tab, its text and the file on disk.
    func testCancelOnTheCloseOfAnEditedTabKeepsItsText() async throws {
        let (a, model, _) = try await makeModel("A", edit: "A1", on: false)
        XCTAssertFalse(model.requestClose())
        XCTAssertNotNil(model.pendingAction)
        _ = model.resolvePending(.cancel)
        XCTAssertNil(model.pendingAction)
        XCTAssertEqual(model.text, "A1")
        XCTAssertNotNil(model.selection)
        XCTAssertEqual(try disk(a), "A")
    }
}
