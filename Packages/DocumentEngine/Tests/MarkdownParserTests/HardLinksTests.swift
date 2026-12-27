// covers: AC-WORK-013
// Hard links (HARDLINK-001): the link count is read without opening or changing anything.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct HardLinksTests {
    private func temp() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-hl-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    @Test func aPlainFileHasOneNameAndALinkedFileHasMore() throws {
        let d = try temp(); defer { try? FileManager.default.removeItem(at: d) }
        let a = d.appendingPathComponent("a.md"), b = d.appendingPathComponent("b.md")
        try Data("x".utf8).write(to: a)
        #expect(HardLinks.linkCount(atPath: a.path) == 1)
        #expect(!HardLinks.saveWouldSplit(atPath: a.path))
        try FileManager.default.linkItem(at: a, to: b)
        #expect(HardLinks.linkCount(atPath: a.path) == 2)
        #expect(HardLinks.saveWouldSplit(atPath: b.path))
    }

    @Test func missingFoldersAndSymlinksAreNotCounted() throws {
        let d = try temp(); defer { try? FileManager.default.removeItem(at: d) }
        let a = d.appendingPathComponent("a.md"), s = d.appendingPathComponent("s.md")
        try Data("x".utf8).write(to: a)
        try FileManager.default.createSymbolicLink(at: s, withDestinationURL: a)
        let linked = d.appendingPathComponent("l.md")
        try FileManager.default.linkItem(at: a, to: linked)
        #expect(HardLinks.linkCount(atPath: s.path) == nil)        // a symlink is not looked through
        #expect(HardLinks.linkCount(atPath: d.path) == nil)        // a folder
        #expect(HardLinks.linkCount(atPath: d.appendingPathComponent("none").path) == nil)
        #expect(!HardLinks.saveWouldSplit(atPath: d.appendingPathComponent("none").path))
    }

    @Test func lookingChangesNothing() throws {
        let d = try temp(); defer { try? FileManager.default.removeItem(at: d) }
        let a = d.appendingPathComponent("a.md")
        try Data("keep".utf8).write(to: a)
        let before = try FileManager.default.attributesOfItem(atPath: a.path)[.modificationDate] as? Date
        _ = HardLinks.linkCount(atPath: a.path)
        #expect(try Data(contentsOf: a) == Data("keep".utf8))
        #expect(try FileManager.default.attributesOfItem(atPath: a.path)[.modificationDate] as? Date == before)
        #expect(!HardLinks.warning.contains(d.path))
        #expect(HardLinks.warning.contains("Saving still works"))   // warn, never refuse (HARDLINK-001)
    }
}
