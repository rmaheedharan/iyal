// covers: AC-DOC-006
// Leftover temporary save folders are removed at launch (REL-1226-F1-F1, UXC-QUIT-01-D03). The choice is tested in
// StaleStagingFoldersTests (Linux); this checks the real system folder.
import XCTest
@testable import IYAL

final class StagingCleanupTests: XCTestCase {
    private var made: [URL] = []
    override func tearDown() { for u in made { try? FileManager.default.removeItem(at: u) } }

    /// A folder next to the system's own staging folders, with the same name pattern.
    private func makeSibling(_ suffix: String, age: TimeInterval) throws -> URL {
        let fm = FileManager.default
        let probe = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: NSTemporaryDirectory()), create: true)
        try? fm.removeItem(at: probe)
        let name = probe.lastPathComponent
        let prefix = String(name[...name.lastIndex(of: "_")!])
        let url = probe.deletingLastPathComponent().appendingPathComponent(prefix + suffix)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url.appendingPathComponent("A.md"))
        let then = Date().addingTimeInterval(-age)
        try fm.setAttributes([.modificationDate: then], ofItemAtPath: url.appendingPathComponent("A.md").path)
        try fm.setAttributes([.modificationDate: then], ofItemAtPath: url.path)
        made.append(url)
        return url
    }

    /// False if the system refuses to list the folder that holds the staging folders (seen on macOS 27.2.1).
    private static func systemAllowsListingTheStagingParent() -> Bool {
        let fm = FileManager.default
        guard let probe = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: NSTemporaryDirectory()), create: true) else { return false }
        defer { try? fm.removeItem(at: probe) }
        return (try? fm.contentsOfDirectory(atPath: probe.deletingLastPathComponent().path)) != nil
    }

    func testAnOldLeftoverIsRemovedAndANewOneAndOtherFoldersStay() throws {
        let old = try makeSibling("OLD-\(UUID().uuidString.prefix(6))", age: 3600)
        let fresh = try makeSibling("NEW-\(UUID().uuidString.prefix(6))", age: 5)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-keep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        made.append(other)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: other.path)
        let removed = StagingCleanup.sweep(copyRunning: { false })
        if !Self.systemAllowsListingTheStagingParent() {
            // CI-SELFHOSTED-003 (owner decision 2027-01-01): on the owner's Mac (macOS 27.2.1) the system refuses to list
            // `TemporaryItems` ("Operation not permitted", even with Full Disk Access), so old folders cannot be found there.
            // The cleanup must then do nothing at all and never fail. This is not an XCTSkip: CI requires zero skipped tests.
            // On a system that allows the listing, the checks below run in full (GitHub macos-26).
            XCTAssertEqual(removed, [], "if the folder cannot be listed, nothing is removed")
            XCTAssertTrue(FileManager.default.fileExists(atPath: old.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
            return
        }
        XCTAssertTrue(removed.contains(old.lastPathComponent))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: fresh.path), "a recent folder may belong to a save that is still running")
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path), "a folder with another name is never touched")
    }

    func testALinkWithTheSamePrefixIsNotFollowedOrRemovedAsAFolder() throws {
        let target = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-target-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: target.appendingPathComponent("keep.txt"))
        made.append(target)
        let real = try makeSibling("REAL-\(UUID().uuidString.prefix(6))", age: 3600)
        let link = real.deletingLastPathComponent().appendingPathComponent(real.lastPathComponent.replacingOccurrences(of: "REAL-", with: "LINK-"))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        made.append(link)
        StagingCleanup.sweep(copyRunning: { false })
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.appendingPathComponent("keep.txt").path))
        XCTAssertNotNil(try? FileManager.default.destinationOfSymbolicLink(atPath: link.path), "the link itself stays")
    }

    func testNothingIsSweptWhileAnotherCopyRuns() throws {
        let old = try makeSibling("OLD-\(UUID().uuidString.prefix(6))", age: 3600)
        XCTAssertTrue(StagingCleanup.sweep(copyRunning: { true }).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: old.path))
    }

    func testAFolderWhoseFileWasWrittenJustNowIsKeptEvenIfTheFolderItselfIsOld() throws {
        let busy = try makeSibling("BUSY-\(UUID().uuidString.prefix(6))", age: 3600)
        // The file inside is new; the folder's own date is old (it was set back after the file was written).
        try Data("more".utf8).write(to: busy.appendingPathComponent("A.md"))
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: busy.path)
        StagingCleanup.sweep(copyRunning: { false })
        XCTAssertTrue(FileManager.default.fileExists(atPath: busy.path))
    }
}
