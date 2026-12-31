// covers: AC-WORK-010
// covers: AC-WORK-011
// covers: AC-WORK-006
// The per-file link cache (WSINDEX-1): same result with or without it, a changed file is read again, a bad cache file is
// ignored, and only the application's storage folder is written.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct WorkspaceIndexTests {
    let text = Array("# Title\n\nSee [other](other.md#intro) and ![pic](a.png).\n\n[ref]: <my file.md>\n".utf8)
    func stamp(size: Int64 = 80, modified: Double = 1000, inode: UInt64 = 7) -> FileStamp { FileStamp(size: size, modified: modified, device: 1, inode: inode) }
    func makeDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-wsi-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func aRecordGivesTheSameLinksAsAFreshRead() throws {
        let fresh = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { text }))
        #expect(fresh.links == DocumentLinks(path: "a.md", bytes: text))
        // Through JSON and back, as the store does.
        let data = try JSONEncoder().encode(fresh.record)
        let back = try JSONDecoder().decode(IndexedDocument.self, from: data)
        #expect(back.links == fresh.links)
        var reads = 0
        let again = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: back, now: 6000, read: { reads += 1; return nil }))
        #expect(again.links == fresh.links && reads == 0, "a good record is used and the file is not read")
    }

    @Test func aChangedFileIsReadAgain() throws {
        let first = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { text }))
        let newer = Array("# Other\n[x](y.md)\n".utf8)
        for changed in [stamp(size: 18), stamp(modified: 1001), stamp(inode: 8)] {
            var reads = 0
            let r = try #require(WorkspaceIndex.links(path: "a.md", stamp: changed, cached: first.record, now: 6000, read: { reads += 1; return newer }))
            #expect(reads == 1 && r.links == DocumentLinks(path: "a.md", bytes: newer))
        }
        var reads = 0
        _ = WorkspaceIndex.links(path: "b.md", stamp: stamp(), cached: first.record, now: 6000, read: { reads += 1; return text })
        #expect(reads == 1, "a record of another path is never used")
    }

    @Test func aFileThatWasYoungWhenReadIsReadAgain() throws {
        // Modified at 4999, read at 5000: an edit in the same second with the same size could not be seen.
        let young = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(modified: 4999), cached: nil, now: 5000, read: { text }))
        var reads = 0
        _ = WorkspaceIndex.links(path: "a.md", stamp: stamp(modified: 4999), cached: young.record, now: 9000, read: { reads += 1; return text })
        #expect(reads == 1)
        let settled = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(modified: 4990), cached: nil, now: 5000, read: { text }))
        _ = WorkspaceIndex.links(path: "a.md", stamp: stamp(modified: 4990), cached: settled.record, now: 9000, read: { reads += 1; return text })
        #expect(reads == 1, "an old file is not read again")
    }

    @Test func anUnreadableFileGivesNothing() {
        #expect(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { nil }) == nil)
    }

    @Test func theStoreKeepsRecordsPerWorkspaceInItsOwnFolderOnly() throws {
        let storage = try makeDir(), workspace = try makeDir()
        defer { try? FileManager.default.removeItem(at: storage); try? FileManager.default.removeItem(at: workspace) }
        let store = WorkspaceIndexStore(directory: storage)
        let r = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { text })).record
        store.save(root: "/w/one", documents: [r])
        #expect(store.load(root: "/w/one") == ["a.md": r])
        #expect(store.load(root: "/w/two").isEmpty, "another workspace has its own file")
        #expect(try FileManager.default.contentsOfDirectory(atPath: workspace.path).isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: storage.path)
        #expect(names.count == 1 && names[0].hasPrefix("workspace-index-") && !names.contains { $0.hasSuffix(".tmp") })
        store.delete(root: "/w/one")
        #expect(store.load(root: "/w/one").isEmpty)
    }

    @Test func aDamagedOrForeignCacheFileIsIgnored() throws {
        let storage = try makeDir()
        defer { try? FileManager.default.removeItem(at: storage) }
        let store = WorkspaceIndexStore(directory: storage)
        let r = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { text })).record
        store.save(root: "/w/one", documents: [r])
        let file = store.url(forRoot: "/w/one")
        try Data("{not json".utf8).write(to: file)
        #expect(store.load(root: "/w/one").isEmpty)
        try Data(#"{"version":99,"scanner":1,"root":"/w/one","documents":[]}"#.utf8).write(to: file)
        #expect(store.load(root: "/w/one").isEmpty, "a newer version is not trusted")
        try Data(#"{"version":1,"scanner":1,"root":"/w/other","documents":[]}"#.utf8).write(to: file)
        #expect(store.load(root: "/w/one").isEmpty, "a file for another folder")
        // A record with an impossible range does not become links.
        var bad = r
        bad.references[0].lower = 10; bad.references[0].upper = 3
        #expect(bad.links == nil)
        // The next save repairs it.
        store.save(root: "/w/one", documents: [r])
        #expect(store.load(root: "/w/one").count == 1)
    }

    @Test func filesThatAreGoneDropOutOfTheCache() throws {
        let storage = try makeDir()
        defer { try? FileManager.default.removeItem(at: storage) }
        let store = WorkspaceIndexStore(directory: storage)
        let a = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { text })).record
        let b = try #require(WorkspaceIndex.links(path: "b.md", stamp: stamp(), cached: nil, now: 5000, read: { text })).record
        store.save(root: "/w", documents: [a, b])
        store.save(root: "/w", documents: [a])
        #expect(Set(store.load(root: "/w").keys) == ["a.md"])
    }

    @Test func aCacheMadeByAnotherScannerVersionIsIgnored() throws {
        let storage = try makeDir()
        defer { try? FileManager.default.removeItem(at: storage) }
        let store = WorkspaceIndexStore(directory: storage)
        let r = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(), cached: nil, now: 5000, read: { text })).record
        store.save(root: "/w", documents: [r])
        #expect(store.load(root: "/w").count == 1)
        let file = store.url(forRoot: "/w")
        let old = try String(contentsOf: file, encoding: .utf8)
            .replacingOccurrences(of: "\"scanner\":\(WorkspaceIndexStore.scannerVersion)", with: "\"scanner\":\(WorkspaceIndexStore.scannerVersion - 1)")
        try Data(old.utf8).write(to: file)
        #expect(store.load(root: "/w").isEmpty, "an older scanner's answers are not used with the new rules")
        // A file without the field at all (made before this field existed) is ignored too.
        try Data(#"{"version":1,"root":"/w","documents":[]}"#.utf8).write(to: file)
        #expect(store.load(root: "/w").isEmpty)
    }

    @Test func aRangePastTheEndOfTheFileDoesNotBecomeLinks() throws {
        var r = try #require(WorkspaceIndex.links(path: "a.md", stamp: stamp(size: 80), cached: nil, now: 5000, read: { text })).record
        #expect(r.links != nil)
        r.references[0].upper = 81
        #expect(r.links == nil)
    }

    @Test func oldTemporaryFilesAreRemovedWhenTheCacheIsRead() throws {
        let storage = try makeDir()
        defer { try? FileManager.default.removeItem(at: storage) }
        let old = storage.appendingPathComponent(".workspace-index-abc.json.\(UUID().uuidString).tmp")
        let fresh = storage.appendingPathComponent(".workspace-index-abc.json.\(UUID().uuidString).tmp")
        try Data("x".utf8).write(to: old); try Data("x".utf8).write(to: fresh)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3 * 86_400)], ofItemAtPath: old.path)
        _ = WorkspaceIndexStore(directory: storage).load(root: "/w")
        #expect(!FileManager.default.fileExists(atPath: old.path) && FileManager.default.fileExists(atPath: fresh.path))
    }
}
