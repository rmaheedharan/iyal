// covers: AC-DOC-010
// covers: AC-NFR-004
// Autosave engine and model (M1-24a): UXC-AUTOSAVE-01 T01..T07, B01..B08, L01..L03, O02..O04; safety checks S01..S16 and
// S18 of implementation/audit/M1-31-AUTOSAVE-SAFETY.md. Time is a clock the test moves; the files are real, in a temp folder.
// Quit is in AutosaveQuitTests, the real text view in EditorTextViewTests. Killing the app is M1-24c.
import Foundation
import Synchronization
import XCTest
@testable import IYAL

/// A clock that moves only when the test says so.
@MainActor
final class ManualClock {
    private(set) var now: Duration = .zero
    private var nextID = 0
    private var timers: [Int: (at: Duration, action: @MainActor () -> Void)] = [:]
    var hasTimer: Bool { !timers.isEmpty }

    var clock: AutosaveClock {
        AutosaveClock(now: { self.now }, schedule: { delay, action in
            self.nextID += 1
            let id = self.nextID
            self.timers[id] = (self.now + delay, action)
            return { self.timers[id] = nil }
        })
    }

    /// Moves the time and runs every timer that is due on the way, in order, each at its own time.
    func advance(_ seconds: Double) {
        let end = now + .milliseconds(Int((seconds * 1000).rounded()))
        while let (id, timer) = timers.min(by: { $0.value.at < $1.value.at }), timer.at <= end {
            timers[id] = nil
            now = max(now, timer.at)
            timer.action()
        }
        now = end
    }
}

@MainActor
final class AutosaveTests: XCTestCase {
    /// What each save did, seen from inside `SafeSave`.
    private final class Log: Sendable {
        private let swaps = Mutex(0)
        var count: Int { swaps.withLock { $0 } }
        func add() { swaps.withLock { $0 += 1 } }
    }

    /// Stands for the editor: an input method composes, or not.
    private final class Composition { var isOn = false; var commits = 0 }

    private struct Fixture {
        let dir: URL
        let model: WorkspaceModel
        let time: ManualClock
        let settings: AutosaveSettings
        let log: Log
        func disk(_ rel: String = "a.md") throws -> String {
            try String(contentsOf: dir.appendingPathComponent(rel), encoding: .utf8)
        }
        func write(_ s: String, _ rel: String = "a.md") throws { try Data(s.utf8).write(to: dir.appendingPathComponent(rel)) }
        var file: URL { dir.appendingPathComponent("a.md") }
    }

    private func makeDefaults() throws -> UserDefaults {
        let name = "iyal-autosave-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    private func makeFixture(_ files: [String: String] = ["a.md": "A"], select rel: String? = "a.md",
                             on: Bool = true) async throws -> Fixture {
        let dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-autosave-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        for (name, text) in files {
            let url = dir.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        let settings = AutosaveSettings(defaults: try makeDefaults())
        settings.isOn = on
        let model = WorkspaceModel(autosave: settings)
        let time = ManualClock()
        model.autosave.clock = time.clock
        let log = Log()
        model.makeSafeSave = { SafeSave(afterSwap: { _ in log.add() }) }
        model.open(folder: dir)
        await model.loadTask?.value
        if let rel {
            model.selectRow(rel)
            XCTAssertEqual(model.selection?.relativePath, rel)
        }
        return Fixture(dir: dir, model: model, time: time, settings: settings, log: log)
    }

    /// Moves the time and lets a save that started run to its end.
    private func pass(_ f: Fixture, _ seconds: Double) async {
        f.time.advance(seconds)
        await f.model.waitForSaves()
    }

    private func check(_ model: WorkspaceModel) async {
        model.checkOpenDocument()
        // A late folder event can start another disk check, and its recheck cancels the one we wait on (a cancelled task
        // ends without acting). So wait until both tasks are the same ones before and after waiting.
        while true {
            let disk = model.diskCheckTask
            let recheck = model.autosaveCheckTask
            await disk?.value
            await recheck?.value
            if model.diskCheckTask == disk, model.autosaveCheckTask == recheck { break }
        }
    }

    private func modified(_ f: Fixture) throws -> Date? {
        try FileManager.default.attributesOfItem(atPath: f.file.path)[.modificationDate] as? Date
    }

    /// REL-1226-F4c: a second look at the disk cancels the first one, and a slow first answer that arrives last is dropped.
    func testASecondLookAtTheDiskCancelsTheFirstAndAStaleAnswerIsDropped() async throws {
        final class Gate: @unchecked Sendable {
            private let lock = NSLock()
            private var open = false
            private var calls = 0
            func release() { lock.lock(); open = true; lock.unlock() }
            var isOpen: Bool { lock.lock(); defer { lock.unlock() }; return open }
            func nextCall() -> Int { lock.lock(); defer { lock.unlock() }; calls += 1; return calls }
            var hasBeenCalled: Bool { lock.lock(); defer { lock.unlock() }; return calls > 0 }
        }
        let f = try await makeFixture()
        let gate = Gate()
        // The first look is slow and says "read-only"; the second is quick and finds nothing.
        f.model.autosaveObstacle = { _ in
            if gate.nextCall() == 1 {
                while !gate.isOpen { usleep(1_000) }
                return .readOnly
            }
            return nil
        }
        // The document must be edited: an unedited document has no problem to look at again (`updateAutosave` clears it).
        f.model.text = "AB"
        f.model.autosaveProblem = .failed(reason: "test")
        f.model.recheckAutosaveProblem()
        let first = try XCTUnwrap(f.model.autosaveCheckTask)
        // Let the first look reach the disk check before the second one starts. Otherwise the two tasks can swap places,
        // the second one becomes "call 1" and waits on the gate forever, and the whole test run hangs.
        var waitedMilliseconds = 0
        while !gate.hasBeenCalled && waitedMilliseconds < 5_000 {
            try await Task.sleep(nanoseconds: 1_000_000)
            waitedMilliseconds += 1
        }
        guard gate.hasBeenCalled else {
            gate.release()
            XCTFail("the first look never reached the disk check")
            return
        }
        f.model.recheckAutosaveProblem()
        XCTAssertTrue(first.isCancelled)
        let second = try XCTUnwrap(f.model.autosaveCheckTask)
        await second.value
        gate.release()
        await first.value  // the stale answer arrives last
        XCTAssertEqual(f.model.autosaveProblem, .failed(reason: "test"), "the old answer must not replace the new state")
    }

    // MARK: When it runs (T01, S01, S02)

    func testOneWriteTwoSecondsAfterTheLastEdit() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        await pass(f, 1)
        f.model.text = "ABC"
        await pass(f, 1.9)
        XCTAssertEqual(f.log.count, 0, "the second edit started the pause again")
        XCTAssertEqual(f.model.windowTitle, "a.md \u{2014} Edited")
        await pass(f, 0.1)
        XCTAssertEqual(f.log.count, 1)
        XCTAssertEqual(try f.disk(), "ABC")
        XCTAssertFalse(f.model.isEdited)
        XCTAssertEqual(f.model.windowTitle, "a.md")
        XCTAssertNil(f.model.errorMessage)
        await pass(f, 120)
        XCTAssertEqual(f.log.count, 1, "nothing new: no more writes")
        XCTAssertFalse(f.time.hasTimer)
    }

    func testTypingWithoutAPauseIsWrittenEveryTenSeconds() async throws {
        let f = try await makeFixture()
        var writes: [Int] = []
        for second in 0...25 {
            let before = f.log.count
            f.time.advance(second == 0 ? 0 : 1)
            await f.model.waitForSaves()
            if f.log.count > before { writes.append(second) }
            f.model.text += "x"
        }
        // The edit at second 10 comes just after the first write, so it starts the next ten seconds.
        XCTAssertEqual(writes, [10, 20])
        XCTAssertEqual(try f.disk(), "A" + String(repeating: "x", count: 20))
    }

    /// S02: without a composition or a blocked state, no edit waits longer than ten seconds for its save to start.
    func testNoEditWaitsLongerThanTenSeconds() async throws {
        let f = try await makeFixture()
        var typed: [(at: Duration, length: Int)] = []
        for step in 0..<400 {
            // Uneven typing: gaps from 0.1 s to 1.9 s, never a full pause.
            f.time.advance(Double((step * 7) % 19 + 1) / 10)
            await f.model.waitForSaves()
            let onDisk = try f.disk().count
            typed.removeAll { $0.length <= onDisk }
            if let oldest = typed.first { XCTAssertLessThanOrEqual(f.time.now - oldest.at, .seconds(10)) }
            f.model.text += "x"
            typed.append((f.time.now, f.model.text.count))
        }
        XCTAssertGreaterThan(f.log.count, 20)
    }

    // MARK: Nothing to write (T07, E04, S03, S11)

    func testOpenWithoutTypingAndUndoToTheDiskTextWriteNothing() async throws {
        let f = try await makeFixture()
        let before = try modified(f)
        await pass(f, 60)
        f.model.flushAutosave()
        f.model.text = "AB"
        await pass(f, 1)
        f.model.text = "A"
        XCTAssertFalse(f.model.isEdited)
        XCTAssertFalse(f.time.hasTimer, "E04: the pending autosave is cancelled")
        await pass(f, 60)
        XCTAssertEqual(f.log.count, 0)
        XCTAssertEqual(try modified(f), before)
    }

    func testNothingIsWrittenWithoutAMarkdownFile() async throws {
        let f = try await makeFixture(["pic.png": "P", "a.md": "A"], select: nil)
        f.model.text = "typed with no file"
        await pass(f, 60)
        f.model.text = ""
        f.model.selectRow("pic.png")
        f.model.text = "typed over a picture"
        await pass(f, 60)
        f.model.flushAutosave()
        XCTAssertEqual(f.log.count, 0)
        XCTAssertEqual(try f.disk("pic.png"), "P")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.dir.path).sorted(), ["a.md", "pic.png"])
    }

    // MARK: Marked text (T03, G1, S04, S05)

    func testNoWriteDuringACompositionAndNoForcedCommit() async throws {
        let f = try await makeFixture()
        let ime = Composition()
        f.model.isComposing = { ime.isOn }
        f.model.commitPendingEdit = { ime.commits += 1 }
        f.model.text = "Aத"
        ime.isOn = true
        for wait in [2.0, 8, 50] {
            await pass(f, wait)
            f.model.flushAutosave()  // background, minimise, sleep
        }
        XCTAssertEqual(f.log.count, 0)
        XCTAssertEqual(try f.disk(), "A")
        ime.isOn = false
        f.model.text = "Aதமிழ்"  // the commit; far over ten seconds, so it is written now
        XCTAssertTrue(f.model.isSaving)
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "Aதமிழ்")
        XCTAssertEqual(ime.commits, 0, "only the user ends a composition")
    }

    func testACancelledCompositionLetsTheEarlierEditBeWritten() async throws {
        let f = try await makeFixture()
        let ime = Composition()
        f.model.isComposing = { ime.isOn }
        f.model.text = "AB"
        ime.isOn = true
        await pass(f, 5)
        XCTAssertEqual(f.log.count, 0)
        ime.isOn = false  // Esc: the text does not change
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "AB")
    }

    // MARK: Changed on disk (B02, G3, S06, S07)

    func testAFileChangedOnDiskIsNeverOverwrittenUntilTheUserChooses() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        try f.write("theirs")
        await pass(f, 2)  // the watcher may not have told us yet: the save itself finds it
        XCTAssertEqual(f.model.externalChange, .changed(diskText: "theirs", diskData: Data("theirs".utf8)))
        XCTAssertNil(f.model.visibleAutosaveProblem)
        XCTAssertNil(f.model.errorMessage, "a banner, not an alert")
        f.model.text = "ABC"
        XCTAssertFalse(f.time.hasTimer, "no retry")
        await pass(f, 300)
        f.model.flushAutosave()
        XCTAssertEqual(f.log.count, 0)
        XCTAssertEqual(try f.disk(), "theirs")
        XCTAssertEqual(f.model.text, "ABC")

        f.model.keepMyVersion()
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "ABC")
        XCTAssertFalse(f.model.isEdited)
    }

    func testReloadStopsTheAutosaveOfTheOldText() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        try f.write("theirs")
        await check(f.model)
        f.model.reloadFromDisk()
        await pass(f, 60)
        XCTAssertEqual(f.model.text, "theirs")
        XCTAssertEqual(try f.disk(), "theirs")
        XCTAssertEqual(f.log.count, 0)
    }

    func testAChangeAfterTheAutosaveStartedIsKept() async throws {
        let f = try await makeFixture()
        f.model.makeSafeSave = { SafeSave(beforeDiskCheck: { try Data("theirs".utf8).write(to: $0) }) }
        f.model.text = "AB"
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "theirs")
        XCTAssertEqual(f.model.externalChange, .changed(diskText: "theirs", diskData: Data("theirs".utf8)))
        XCTAssertTrue(f.model.isEdited)
        XCTAssertFalse(f.time.hasTimer)
    }

    // MARK: Read-only and links (B01, B04, S08, S09)

    func testAReadOnlyFileIsNotWrittenAndNotRetriedUntilItCanBeWritten() async throws {
        let f = try await makeFixture()
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: f.file.path)
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: f.file.path), "root can write any file")
        f.model.text = "AB"
        await pass(f, 2)
        XCTAssertEqual(f.model.visibleAutosaveProblem, .readOnly)
        XCTAssertEqual(f.model.autosaveProblem?.message(name: "a.md"),
                       "The file is read-only. The file on disk was not changed.")
        XCTAssertNil(f.model.errorMessage)
        f.model.text = "ABC"
        XCTAssertFalse(f.time.hasTimer)
        await pass(f, 300)
        XCTAssertEqual(try f.disk(), "A")
        XCTAssertTrue(f.model.isEdited)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: f.file.path)
        await check(f.model)
        XCTAssertNil(f.model.visibleAutosaveProblem)
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "ABC")
    }

    /// B01, B07: a file that turns read-only after a failed save gets the read-only banner, and the tries stop.
    func testAFailedSaveThenReadOnlyStopsTheRetries() async throws {
        let f = try await makeFixture()
        f.model.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        f.model.text = "AB"
        await pass(f, 2)
        await check(f.model)
        guard case .failed? = f.model.visibleAutosaveProblem else { return XCTFail("no failed banner") }
        XCTAssertTrue(f.time.hasTimer)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: f.file.path)
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: f.file.path), "root can write any file")
        await check(f.model)
        XCTAssertEqual(f.model.visibleAutosaveProblem, .readOnly)
        XCTAssertFalse(f.time.hasTimer)
    }

    func testNoWriteThroughALinkThatLeadsOutside() async throws {
        let f = try await makeFixture()
        let outside = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-out-\(UUID().uuidString).md")
        try Data("A".utf8).write(to: outside)
        addTeardownBlock { try? FileManager.default.removeItem(at: outside) }
        f.model.text = "AB"
        try FileManager.default.removeItem(at: f.file)
        try FileManager.default.createSymbolicLink(at: f.file, withDestinationURL: outside)
        await pass(f, 2)
        XCTAssertEqual(try String(contentsOf: outside, encoding: .utf8), "A")
        XCTAssertEqual(f.model.visibleAutosaveProblem, .refused(reason: "\"a.md\" can't be changed. This is a link to "
            + "something outside the workspace. IYAL does not follow it."))
        XCTAssertFalse(f.time.hasTimer)
        await pass(f, 60)
        XCTAssertEqual(f.log.count, 0)
        XCTAssertTrue(f.model.isEdited)
    }

    func testALinkPutInPlaceDuringTheAutosaveIsNotFollowed() async throws {
        let f = try await makeFixture()
        let outside = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-out-\(UUID().uuidString).md")
        try Data("other".utf8).write(to: outside)
        addTeardownBlock { try? FileManager.default.removeItem(at: outside) }
        f.model.makeSafeSave = {
            SafeSave(beforeDiskCheck: {
                try FileManager.default.removeItem(at: $0)
                try FileManager.default.createSymbolicLink(at: $0, withDestinationURL: outside)
            })
        }
        f.model.text = "AB"
        await pass(f, 2)
        XCTAssertEqual(try String(contentsOf: outside, encoding: .utf8), "other")
        XCTAssertTrue(f.model.isEdited)
    }

    // MARK: Deleted (B03, G2, S10)

    func testADeletedFileIsNotPutBackByAutosaveButSaveDoes() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        try FileManager.default.removeItem(at: f.file)
        await pass(f, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.file.path))
        XCTAssertEqual(f.model.externalChange, .deleted)
        XCTAssertNil(f.model.errorMessage)
        await pass(f, 300)
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.file.path))
        XCTAssertTrue(f.model.isEdited)

        f.model.save()  // the user's own choice
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "AB")
        XCTAssertNil(f.model.externalChange)
        f.model.text = "ABC"
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "ABC", "autosave goes on")
    }

    func testAFileDeletedDuringTheAutosaveIsNotPutBack() async throws {
        let remove: @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        for point in ["before the check", "after the check"] {
            let f = try await makeFixture()
            let file = f.file
            f.model.makeSafeSave = {
                point == "before the check" ? SafeSave(beforeDiskCheck: remove) : SafeSave(beforeSwap: { _ in try remove(file) })
            }
            f.model.text = "AB"
            await pass(f, 2)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.dir.path), [], point)
            XCTAssertEqual(f.model.externalChange, .deleted, point)
            XCTAssertTrue(f.model.isEdited, point)
        }
    }

    /// REL-1226-F4b: Cmd+S that joins a running autosave is the same write, so it keeps `onlyIfExists`: a file that was
    /// deleted meanwhile is not put back.
    func testSaveThatJoinsARunningAutosaveDoesNotPutADeletedFileBack() async throws {
        let remove: @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        let f = try await makeFixture()
        let file = f.file
        f.model.makeSafeSave = { SafeSave(beforeSwap: { _ in try remove(file) }) }
        f.model.text = "AB"
        f.time.advance(2)
        XCTAssertTrue(f.model.isSaving)
        f.model.save()  // joins the autosave that runs
        await f.model.waitForSaves()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.dir.path), [])
        XCTAssertEqual(f.model.externalChange, .deleted)
        XCTAssertTrue(f.model.isEdited)
        XCTAssertNotNil(f.model.errorTitle, "Cmd+S gets its alert, because the save it joined did not write")
    }

    // MARK: Failed writes (B05, B08, AC-NFR-004, S13, S14)

    func testAFailedWriteIsTriedAfterTenSecondsThenEveryThirty() async throws {
        let f = try await makeFixture()
        let tries = Log()
        f.model.makeSafeSave = { SafeSave(beforeSwap: { _ in tries.add(); throw CocoaError(.fileWriteOutOfSpace) }) }
        f.model.text = "AB"
        await pass(f, 2)
        XCTAssertEqual(tries.count, 1)
        XCTAssertEqual(f.model.visibleAutosaveProblem, .failed(reason: "The disk is full. The file on disk was not changed."))
        XCTAssertEqual(f.model.autosaveProblem?.message(name: "a.md"),
                       "The document \u{201C}a.md\u{201D} could not be saved. Your changes are still in the window. "
                           + "The disk is full. The file on disk was not changed.")
        XCTAssertNil(f.model.errorMessage)
        let announced = f.model.announcement
        XCTAssertNotNil(announced)
        f.model.text = "ABC"  // typing does not bring the next try forward
        for (wait, count) in [(9.9, 1), (0.1, 2), (29.9, 2), (0.1, 3), (30, 4)] {
            await pass(f, wait)
            XCTAssertEqual(tries.count, count)
        }
        XCTAssertEqual(f.model.announcement, announced, "said once, not at every try")
        XCTAssertEqual(try f.disk(), "A")
        XCTAssertTrue(f.model.isEdited)

        f.model.makeSafeSave = { SafeSave() }
        f.model.tryAutosaveAgain()
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "ABC")
        XCTAssertNil(f.model.visibleAutosaveProblem)
        XCTAssertFalse(f.time.hasTimer)
    }

    /// AC-NFR-004: at every point the file is the old bytes or the new bytes, and the folder holds nothing else.
    func testAnInterruptedAutosaveLeavesTheOldOrTheNewBytes() async throws {
        let stop: @Sendable (URL) throws -> Void = { _ in throw CocoaError(.fileWriteUnknown) }
        let points: [(String, SafeSave)] = [
            ("during staging", SafeSave(whileStaging: stop)),
            ("before the disk check", SafeSave(beforeDiskCheck: stop)),
            ("before the swap", SafeSave(beforeSwap: stop)),
        ]
        for (name, safeSave) in points {
            let f = try await makeFixture()
            let staged = Mutex<URL?>(nil)
            nonisolated(unsafe) let failing = safeSave
            f.model.makeSafeSave = {
                var s = failing
                let inner = s.whileStaging
                s.whileStaging = { url in staged.withLock { $0 = url }; try inner?(url) }
                return s
            }
            f.model.text = "A much longer text"
            await pass(f, 2)
            XCTAssertEqual(try f.disk(), "A", name)
            XCTAssertTrue(f.model.isEdited, name)
            XCTAssertTrue(f.model.engineIsDirty, name)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.dir.path), ["a.md"], name)
            let copy = try XCTUnwrap(staged.withLock { $0 }, name)
            XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path), "the staged copy is removed: \(name)")
        }
        // After the swap: the new bytes are there. Without the read-back the save is not proven, so it runs again, and
        // the written bytes are the new baseline (G3): no false "changed on disk".
        let f = try await makeFixture()
        f.model.makeSafeSave = { SafeSave(afterSwap: { chmod($0.path, 0) }) }
        f.model.text = "A much longer text"
        await pass(f, 2)
        chmod(f.file.path, 0o644)
        XCTAssertEqual(try f.disk(), "A much longer text")
        if f.model.isEdited {  // root can read any file, so there the save is proven at once
            f.model.makeSafeSave = { SafeSave() }
            await check(f.model)
            await pass(f, 10)
        }
        XCTAssertFalse(f.model.isEdited)
        XCTAssertNil(f.model.externalChange)
        XCTAssertNil(f.model.visibleAutosaveProblem)
    }

    func testTextTheEngineRefusesWaitsForTheNextGoodEdit() async throws {
        let f = try await makeFixture()
        f.model.text = "A\u{0}"
        await pass(f, 2)
        guard case .unsaveableText? = f.model.visibleAutosaveProblem else { return XCTFail("no banner") }
        XCTAssertFalse(f.time.hasTimer)
        XCTAssertNil(f.model.errorMessage)
        f.model.text = "AB"
        XCTAssertNil(f.model.visibleAutosaveProblem)
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "AB")
    }

    // MARK: One save at a time (T05, S15)

    func testSaveDuringAnAutosaveWritesOnceAndAnswersTheUser() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        f.time.advance(2)
        XCTAssertTrue(f.model.isSaving)
        f.model.save()
        f.model.flushAutosave()
        await f.model.waitForSaves()
        XCTAssertEqual(f.log.count, 1)
        XCTAssertFalse(f.model.isEdited)

        f.model.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        f.model.text = "ABC"
        f.time.advance(2)
        f.model.save()  // the same text, already being written
        await f.model.waitForSaves()
        XCTAssertEqual(f.model.errorTitle, "The document \u{201C}a.md\u{201D} could not be saved.", "Cmd+S gets its alert")
    }

    func testTypingOrUndoDuringAnAutosaveIsWrittenByTheNextOne() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        f.time.advance(2)
        f.model.text = "A"  // undo to the old disk text while "AB" goes out
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "AB")
        XCTAssertTrue(f.model.isEdited)
        await pass(f, 2)
        XCTAssertEqual(try f.disk(), "A")
        XCTAssertFalse(f.model.isEdited)
        XCTAssertEqual(f.log.count, 2)
    }

    // MARK: Losing actions (L01..L03)

    func testSwitchingFilesSavesWithoutAsking() async throws {
        let f = try await makeFixture(["a.md": "A", "b.md": "B"])
        f.model.text = "AB"
        f.model.selectRow("b.md")
        XCTAssertNil(f.model.pendingAction)
        XCTAssertEqual(f.model.sidebarSelection, "a.md", "until the save is proven")
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "AB")
        XCTAssertEqual(f.model.selection?.relativePath, "b.md")
        XCTAssertEqual(f.model.text, "B")
        await pass(f, 60)
        XCTAssertEqual(f.log.count, 1)
        XCTAssertEqual(try f.disk("b.md"), "B")
    }

    func testClosingCommitsMarkedTextThenSaves() async throws {
        let f = try await makeFixture()
        let ime = Composition()
        ime.isOn = true
        var closed = 0
        f.model.isComposing = { ime.isOn }
        f.model.commitPendingEdit = { [model = f.model] in if ime.isOn { ime.isOn = false; model.text = "Aக" } }
        f.model.closeWindow = { closed += 1 }
        XCTAssertFalse(f.model.requestClose())
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "Aக")
        XCTAssertEqual(closed, 1)
        XCTAssertNil(f.model.pendingAction)
        XCTAssertTrue(f.model.requestClose())
    }

    func testAFailedFlushAsksAndEachAnswerWorks() async throws {
        let f = try await makeFixture(["a.md": "A", "b.md": "B"])
        f.model.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        f.model.text = "AB"
        f.model.selectRow("b.md")
        await f.model.waitForSaves()
        XCTAssertNotNil(f.model.pendingAction)
        XCTAssertTrue(f.model.unsavedSheetMessage.hasSuffix("\nAutosave could not save this document."))
        await pass(f, 60)
        XCTAssertFalse(f.time.hasTimer, "no try while the sheet is up")

        f.model.resolvePending(.save)
        await f.model.waitForSaves()
        XCTAssertNil(f.model.pendingAction, "L03: the sheet does not come back by itself")
        XCTAssertNil(f.model.errorMessage)
        XCTAssertNotNil(f.model.visibleAutosaveProblem)
        XCTAssertEqual(f.model.selection?.relativePath, "a.md")
        XCTAssertTrue(f.time.hasTimer)

        f.model.selectRow("b.md")
        await f.model.waitForSaves()
        f.model.resolvePending(.cancel)
        XCTAssertEqual(f.model.text, "AB")
        XCTAssertTrue(f.time.hasTimer, "autosave goes on after Cancel")

        f.model.selectRow("b.md")
        await f.model.waitForSaves()
        f.model.resolvePending(.dontSave)
        XCTAssertEqual(f.model.selection?.relativePath, "b.md")
        XCTAssertNil(f.model.visibleAutosaveProblem)
        await pass(f, 60)
        XCTAssertEqual(try f.disk(), "A")
        XCTAssertEqual(try f.disk("b.md"), "B")
    }

    func testABlockedDocumentAsksAtOnceAndNeverOverwrites() async throws {
        let f = try await makeFixture(["a.md": "A", "b.md": "B"])
        f.model.text = "AB"
        try f.write("theirs")
        await check(f.model)
        f.model.selectRow("b.md")
        XCTAssertNotNil(f.model.pendingAction)
        XCTAssertFalse(f.model.isSaving)
        f.model.resolvePending(.save)
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "theirs")
        XCTAssertEqual(f.model.selection?.relativePath, "a.md")
        XCTAssertTrue(f.model.isEdited)
    }

    /// A file picked while an autosave runs: when that autosave fails, the user is asked (L02).
    func testASwitchThatWaitsForAFailingAutosaveAsks() async throws {
        let f = try await makeFixture(["a.md": "A", "b.md": "B"])
        f.model.makeSafeSave = { SafeSave(beforeSwap: { _ in throw CocoaError(.fileWriteOutOfSpace) }) }
        f.model.text = "AB"
        f.time.advance(2)
        XCTAssertTrue(f.model.isSaving)
        f.model.selectRow("b.md")
        await f.model.waitForSaves()
        XCTAssertNotNil(f.model.pendingAction)
        XCTAssertEqual(f.model.text, "AB")
    }

    /// The new-file rename waits for saves, and autosave waits for the rename; the text goes to the new name.
    func testAutosaveWaitsForARename() async throws {
        let f = try await makeFixture()
        f.model.newMarkdownFile(forRow: nil)
        await f.model.fileTask?.value
        XCTAssertEqual(f.model.selection?.relativePath, "Untitled.md")
        f.model.text = "typed"
        f.model.nameDraft = "note"
        f.model.commitName(fieldHasFocus: true)
        f.time.advance(5)
        XCTAssertFalse(f.model.isSaving)
        await f.model.fileTask?.value
        await pass(f, 2)
        XCTAssertEqual(try f.disk("note.md"), "typed")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.dir.path).sorted(), ["a.md", "note.md"])
    }

    /// SHIP-12: a move or Trash of the open file while its autosave runs waits for that save. The new text goes along, and
    /// nothing is left or shown for the old place.
    func testMoveAndTrashWaitForARunningAutosave() async throws {
        let slow: @Sendable () -> SafeSave = { SafeSave(beforeSwap: { _ in Thread.sleep(forTimeInterval: 0.4) }) }
        let f = try await makeFixture(["a.md": "A", "sub/b.md": "B"])
        f.model.makeSafeSave = slow
        f.model.text = "AB"
        f.time.advance(2)
        XCTAssertTrue(f.model.isSaving)
        f.model.moveRow("a.md", to: f.dir.appendingPathComponent("sub"))
        await f.model.fileTask?.value  // looks for clashes and links
        await f.model.fileTask?.value  // moves
        await f.model.loadTask?.value
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk("sub/a.md"), "AB")
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.file.path))
        XCTAssertEqual(f.model.selection?.relativePath, "sub/a.md")
        XCTAssertFalse(f.model.isEdited)
        XCTAssertNil(f.model.externalChange)

        f.model.text = "ABC"
        f.time.advance(2)
        XCTAssertTrue(f.model.isSaving)
        f.model.requestTrash(row: "sub/a.md")
        await f.model.fileTask?.value
        XCTAssertNotNil(f.model.fileSheet)
        f.model.answerFileSheet(1)
        await f.model.fileTask?.value
        await f.model.waitForSaves()
        let trashed = try XCTUnwrap(f.model.fileHistory.undoStack.last?.after)
        addTeardownBlock { try? FileManager.default.removeItem(at: trashed) }
        XCTAssertEqual(try String(contentsOf: trashed, encoding: .utf8), "ABC")
        XCTAssertFalse(FileManager.default.fileExists(atPath: f.dir.appendingPathComponent("sub/a.md").path))
    }

    // MARK: Setting (O02..O04, S18) and the workspace (S12)

    func testTurningAutosaveOffAndOn() async throws {
        let f = try await makeFixture()
        f.model.text = "AB"
        XCTAssertFalse(f.model.showsEditedDot, "E01: no dot")
        f.settings.isOn = false
        XCTAssertFalse(f.time.hasTimer)
        await pass(f, 60)
        f.model.flushAutosave()
        XCTAssertEqual(f.log.count, 0)
        XCTAssertTrue(f.model.isEdited)
        XCTAssertTrue(f.model.showsEditedDot)
        XCTAssertFalse(f.model.requestClose())
        XCTAssertEqual(f.model.pendingAction, .closeWindow, "the old sheet is back")
        XCTAssertEqual(f.model.unsavedSheetMessage, WorkspaceModel.unsavedSheetMessage)
        f.model.resolvePending(.cancel)

        f.settings.isOn = true
        XCTAssertTrue(f.model.isSaving, "O04: at once")
        await f.model.waitForSaves()
        XCTAssertEqual(try f.disk(), "AB")
    }

    func testTheSettingIsOnByDefaultAndKeptInPreferences() throws {
        let defaults = try makeDefaults()
        let settings = AutosaveSettings(defaults: defaults)
        XCTAssertTrue(settings.isOn)
        settings.isOn = false
        XCTAssertFalse(AutosaveSettings(defaults: defaults).isOn)
        XCTAssertEqual(defaults.object(forKey: AutosaveSettings.key) as? Bool, false)
    }

    func testAutosaveAddsNothingToTheWorkspace() async throws {
        let f = try await makeFixture(["a.md": "A", ".gitignore": "x\n"])
        for n in 0..<5 {
            f.model.text += "\(n)"
            await pass(f, 2)
        }
        XCTAssertEqual(f.log.count, 5)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: f.dir.path).sorted(), [".gitignore", "a.md"])
        XCTAssertEqual(try f.disk(".gitignore"), "x\n")
    }
}
