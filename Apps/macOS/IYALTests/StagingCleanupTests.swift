// covers: AC-DOC-006
// Leftover temporary save folders are removed at launch (REL-1226-F1-F1, UXC-QUIT-01-D03). The choice is tested in
// StaleStagingFoldersTests (Linux); this checks the real system folder.
import MarkdownParser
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

    func testAnOldLeftoverIsRemovedAndANewOneAndOtherFoldersStay() throws {
        let old = try makeSibling("OLD-\(UUID().uuidString.prefix(6))", age: 3600)
        let fresh = try makeSibling("NEW-\(UUID().uuidString.prefix(6))", age: 5)
        let other = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-keep-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        made.append(other)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-7200)], ofItemAtPath: other.path)
        let removed = StagingCleanup.sweep(copyRunning: { false })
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

    // TEMP-DIAG-MACRUNNER: removed before merge.
    func testDIAGStaging() throws {
        let fm = FileManager.default
        let probe = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: NSTemporaryDirectory()), create: true)
        NSLog("DIAG staging probe=%@ parentLast=%@ tmp=%@ prefix=%@", probe.path, probe.deletingLastPathComponent().lastPathComponent,
              NSTemporaryDirectory(), String(describing: StaleStagingFolders.prefix(ofStagingName: probe.lastPathComponent)))
        try? fm.removeItem(at: probe)
        let old = try makeSibling("OLD-DIAG", age: 3600)
        let parent = old.deletingLastPathComponent()
        var names: [String] = []
        do { names = try fm.contentsOfDirectory(atPath: parent.path) } catch { NSLog("DIAG staging list error %@", "\(error)") }
        var pinfo = stat()
        _ = lstat(parent.path, &pinfo)
        NSLog("DIAG staging parentMode=%o uid=%d me=%d exists=%d", pinfo.st_mode, pinfo.st_uid, getuid(), fm.fileExists(atPath: old.path) ? 1 : 0)
        if let d = opendir(parent.path) {
            var raw: [String] = []
            while let e = readdir(d) { raw.append(withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }) }
            closedir(d)
            NSLog("DIAG staging readdir=%@", raw.joined(separator: ","))
        } else { NSLog("DIAG staging opendir failed errno=%d", errno) }
        NSLog("DIAG staging url=%@ path=%@ std=%@", old.absoluteString, old.path, old.standardizedFileURL.path)
        NSLog("DIAG staging parent=%@ count=%d names=%@", parent.path, names.count, names.prefix(12).joined(separator: ","))
        var info = stat()
        let rc = lstat(old.path, &info)
        NSLog("DIAG staging lstat rc=%d mtime=%ld now=%ld mode=%o", rc, info.st_mtimespec.tv_sec, Int(Date().timeIntervalSince1970), info.st_mode)
        var cinfo = stat()
        let rc2 = lstat(old.path + "/A.md", &cinfo)
        NSLog("DIAG staging child rc=%d mtime=%ld", rc2, cinfo.st_mtimespec.tv_sec)
        let removed = StagingCleanup.sweep(copyRunning: { false })
        NSLog("DIAG staging removed=%@ oldExists=%d", removed.joined(separator: ","), fm.fileExists(atPath: old.path) ? 1 : 0)
        if fm.fileExists(atPath: old.path) {
            do { try fm.removeItem(at: old); NSLog("DIAG staging manual remove ok") } catch { NSLog("DIAG staging manual remove error %@", "\(error)") }
        }
    }
}
