// covers: AC-WORK-010
// covers: AC-WORK-006
// Reopen a file where you were (DOC-STATE-1): the store of caret and scroll place.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct DocumentViewStateTests {
    func makeDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-vs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func rememberedPlaceComesBackAfterARestart() throws {
        let dir = try makeDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = DocumentViewStateStore(directory: dir)
        a.remember(DocumentViewState(caret: 42, scrollY: 310.5), forPath: "/w/a.md", size: 100, modified: date)
        let b = DocumentViewStateStore(directory: dir)
        #expect(b.state(forPath: "/w/a.md", size: 100, modified: date) == DocumentViewState(caret: 42, scrollY: 310.5))
        #expect(b.state(forPath: "/w/other.md", size: 100, modified: date) == nil)
    }

    @Test func aFileThatChangedStartsAtTheTop() throws {
        let dir = try makeDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let s = DocumentViewStateStore(directory: dir)
        s.remember(DocumentViewState(caret: 5, scrollY: 1), forPath: "/w/a.md", size: 100, modified: date)
        #expect(s.state(forPath: "/w/a.md", size: 101, modified: date) == nil)
        #expect(s.state(forPath: "/w/a.md", size: 100, modified: date.addingTimeInterval(2)) == nil)
    }

    @Test func theOldestFilesGoFirstWhenThereAreTooMany() throws {
        let dir = try makeDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let s = DocumentViewStateStore(directory: dir, maxEntries: 3)
        for i in 0..<5 { s.remember(DocumentViewState(caret: i, scrollY: 0), forPath: "/w/\(i).md", size: 1, modified: date) }
        #expect(s.count == 3)
        #expect(s.state(forPath: "/w/0.md", size: 1, modified: date) == nil)
        #expect(s.state(forPath: "/w/4.md", size: 1, modified: date)?.caret == 4)
        // Touching a file again keeps it.
        s.remember(DocumentViewState(caret: 9, scrollY: 0), forPath: "/w/2.md", size: 1, modified: date)
        s.remember(DocumentViewState(caret: 10, scrollY: 0), forPath: "/w/5.md", size: 1, modified: date)
        #expect(s.state(forPath: "/w/2.md", size: 1, modified: date)?.caret == 9)
        #expect(s.state(forPath: "/w/3.md", size: 1, modified: date) == nil)
        #expect(DocumentViewStateStore(directory: dir, maxEntries: 3).count == 3)
    }

    @Test func aDamagedOrHugeOrFutureRecordIsIgnored() throws {
        let dir = try makeDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(DocumentViewStateStore.fileName)
        try Data("not json {".utf8).write(to: file)
        #expect(DocumentViewStateStore(directory: dir).count == 0)
        try Data(repeating: 0x20, count: DocumentViewStateStore.maxFileBytes + 10).write(to: file)
        #expect(DocumentViewStateStore(directory: dir).count == 0)
        try Data(#"{"version":2,"entries":[]}"#.utf8).write(to: file)
        #expect(DocumentViewStateStore(directory: dir).count == 0)
        try Data(#"{"version":1,"entries":[{"path":"/a","size":1,"modified":0,"used":0,"state":{"caret":-4,"scrollY":0}}]}"#.utf8).write(to: file)
        #expect(DocumentViewStateStore(directory: dir).count == 0)
        // The store still works after bad input.
        let s = DocumentViewStateStore(directory: dir)
        s.remember(DocumentViewState(caret: 1, scrollY: 2), forPath: "/a", size: 1, modified: date)
        #expect(DocumentViewStateStore(directory: dir).count == 1)
    }

    @Test func badNumbersAreNotKeptAndForgetRemoves() throws {
        let dir = try makeDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let s = DocumentViewStateStore(directory: dir)
        s.remember(DocumentViewState(caret: -1, scrollY: 0), forPath: "/a", size: 1, modified: date)
        s.remember(DocumentViewState(caret: 1, scrollY: .nan), forPath: "/a", size: 1, modified: date)
        s.remember(DocumentViewState(caret: 1, scrollY: .infinity), forPath: "/a", size: 1, modified: date)
        #expect(s.count == 0)
        s.remember(DocumentViewState(caret: 1, scrollY: 1), forPath: "/a", size: 1, modified: date)
        s.forget(path: "/a")
        #expect(s.count == 0)
        #expect(DocumentViewStateStore(directory: dir).count == 0)
    }

    @Test func onlyTheStorageFolderIsWrittenAndNoTempFileStaysBehind() throws {
        let root = try makeDir(); defer { try? FileManager.default.removeItem(at: root) }
        let workspace = root.appendingPathComponent("workspace")
        let storage = root.appendingPathComponent("storage/IYAL")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: workspace.appendingPathComponent("a.md"))
        let s = DocumentViewStateStore(directory: storage)
        s.remember(DocumentViewState(caret: 1, scrollY: 1), forPath: workspace.appendingPathComponent("a.md").path, size: 1, modified: date)
        #expect(try FileManager.default.contentsOfDirectory(atPath: workspace.path) == ["a.md"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: storage.path) == [DocumentViewStateStore.fileName])
    }

    @Test func manyThreadsDoNotBreakIt() async throws {
        let dir = try makeDir(); defer { try? FileManager.default.removeItem(at: dir) }
        let s = DocumentViewStateStore(directory: dir, maxEntries: 50)
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<100 {
                group.addTask { s.remember(DocumentViewState(caret: i, scrollY: 0), forPath: "/w/\(i % 60).md", size: 1, modified: Date(timeIntervalSince1970: 1_700_000_000)) }
            }
        }
        #expect(s.count == 50)
        #expect(DocumentViewStateStore(directory: dir, maxEntries: 50).count == 50)
    }

    @Test func aPlaceIsClampedToTheText() {
        #expect(DocumentViewState(caret: 50, scrollY: 10).clamped(toLength: 20) == DocumentViewState(caret: 20, scrollY: 10))
        #expect(DocumentViewState(caret: -3, scrollY: -5).clamped(toLength: 20) == DocumentViewState(caret: 0, scrollY: 0))
        #expect(DocumentViewState(caret: 5, scrollY: .nan).clamped(toLength: 0) == DocumentViewState(caret: 0, scrollY: 0))
        #expect(DocumentViewState(caret: 7, scrollY: 3).clamped(toLength: 7) == DocumentViewState(caret: 7, scrollY: 3))
    }

    @Test func aCaretInTheMiddleOfAnEmojiMovesToItsStart() {
        let text = "a😀b" as NSString   // the emoji is two UTF-16 units: positions 1 and 2
        #expect(DocumentViewState(caret: 2, scrollY: 3).clamped(to: text).caret == 1)
        #expect(DocumentViewState(caret: 1, scrollY: 3).clamped(to: text).caret == 1)
        #expect(DocumentViewState(caret: 3, scrollY: 3).clamped(to: text).caret == 3)
        #expect(DocumentViewState(caret: 99, scrollY: 3).clamped(to: text).caret == 4)
    }
}
