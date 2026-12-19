// covers: AC-WORK-002
// covers: AC-DOC-006
import XCTest
@testable import IYAL

final class WorkspaceFilesTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // Give back the permission taken away by the unreadable-folder test so the folder can be removed.
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("locked").path)
        try? FileManager.default.removeItem(at: dir)
    }

    private func write(_ rel: String, _ s: String = "x") throws {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: u)
    }

    private func allNames() throws -> [String] {
        let e = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        return (e.allObjects as! [URL]).map { $0.lastPathComponent }.sorted()
    }

    func testListSkipsHiddenDirsAndNonMarkdown() throws {
        try write("b.md"); try write("a.markdown"); try write("sub/c.MD"); try write("notes.txt")
        try write(".hidden/d.md"); try write(".e.md"); try write("sub/.git/f.md")
        let names = WorkspaceFiles.listMarkdownFiles(in: dir).map(\.relativePath)
        XCTAssertEqual(names, ["a.markdown", "b.md", "sub/c.MD"])
    }

    func testSaveRoundTripsTamil() throws {
        try write("t.md", "old")
        let url = dir.appendingPathComponent("t.md")
        let text = "இயல்\n# தலைப்பு\n"
        try WorkspaceFiles.save(text, to: url, inside: dir)
        XCTAssertEqual(try WorkspaceFiles.read(url, inside: dir), text)
        XCTAssertEqual(try Data(contentsOf: url), Data(text.utf8))
    }

    func testSaveLeavesNoExtraFiles() throws {
        try write("t.md", "old"); try write("sub/u.md")
        let before = try allNames()
        try WorkspaceFiles.save("new", to: dir.appendingPathComponent("t.md"), inside: dir)
        XCTAssertEqual(try allNames(), before)
    }

    // SHIP-04 folder tree. UXC-SHELL-01 5.1 sort and visibility rules.

    private func names(_ nodes: [WorkspaceNode]) -> [String] { nodes.map(\.name) }

    func testTreeFoldersFirstNaturalSortHidesDotNames() throws {
        try write("10.md"); try write("2.md"); try write("B.md"); try write("a.txt")
        try write("zeta/x.md"); try write("Alpha/y.md"); try write("folder 10/z.md"); try write("folder 2/z.md")
        try write(".git/config"); try write(".hidden.md"); try write("Alpha/.secret/s.md")
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertFalse(tree.rootUnreadable)
        XCTAssertEqual(names(tree.nodes), ["Alpha", "folder 2", "folder 10", "zeta", "2.md", "10.md", "a.txt", "B.md"])
        let alpha = try XCTUnwrap(tree.nodes.first)
        XCTAssertEqual(alpha.kind, .folder)
        XCTAssertEqual(names(try XCTUnwrap(alpha.children)), ["y.md"])
        XCTAssertEqual(alpha.children?.first?.relativePath, "Alpha/y.md")
        XCTAssertNil(tree.nodes.last?.children, "files have no disclosure triangle")
    }

    func testTreeShowsNestedFoldersAndNonMarkdownFiles() throws {
        try write("a/b/c/deep.md"); try write("a/image.png"); try write("a/b/empty-sibling.txt")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("empty"), withIntermediateDirectories: true)
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(names(tree.nodes), ["a", "empty"])
        XCTAssertEqual(tree.nodes[1].children, [])
        let a = try XCTUnwrap(tree.nodes[0].children)
        XCTAssertEqual(names(a), ["b", "image.png"])
        let b = try XCTUnwrap(a[0].children)
        XCTAssertEqual(names(b), ["c", "empty-sibling.txt"])
        XCTAssertEqual(b[0].children?.map(\.relativePath), ["a/b/c/deep.md"])
        XCTAssertEqual(tree.allFiles.filter(\.isMarkdown).map(\.relativePath), ["a/b/c/deep.md"])
    }

    func testTreeKeepsTamilAndEmojiNames() throws {
        try write("தமிழ்/குறிப்பு.md"); try write("🌱 ideas.md")
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(tree.nodes.count, 2)
        XCTAssertEqual(tree.nodes[0].kind, .folder)
        XCTAssertEqual(tree.nodes[0].name.precomposedStringWithCanonicalMapping, "தமிழ்".precomposedStringWithCanonicalMapping)
        XCTAssertEqual(tree.nodes[0].children?.first?.name.precomposedStringWithCanonicalMapping,
                       "குறிப்பு.md".precomposedStringWithCanonicalMapping)
        XCTAssertEqual(tree.nodes[1].name.precomposedStringWithCanonicalMapping, "🌱 ideas.md")
    }

    func testUnreadableFolderIsMarkedAndSiblingsStillLoad() throws {
        try write("locked/secret.md"); try write("open/ok.md"); try write("top.md")
        let locked = dir.appendingPathComponent("locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        let tree = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(names(tree.nodes), ["locked", "open", "top.md"])
        let node = tree.nodes[0]
        XCTAssertTrue(node.isUnreadable)
        XCTAssertEqual(node.children?.map(\.kind), [.accessNeeded])
        XCTAssertNotEqual(node.children?.first?.id, node.id)
        XCTAssertEqual(tree.nodes[1].children?.map(\.name), ["ok.md"])
    }

    func testUnreadableRootIsReported() throws {
        let missing = dir.appendingPathComponent("does-not-exist")
        let tree = WorkspaceFiles.listTree(in: missing)
        XCTAssertTrue(tree.rootUnreadable)
        XCTAssertEqual(tree.nodes, [])
    }

    func testListingWritesNothing() throws {
        try write("a.md", "# A\n"); try write("sub/b.md", "B"); try write("sub/pic.png", "png")
        let before = try snapshot()
        _ = WorkspaceFiles.listTree(in: dir)
        XCTAssertEqual(try snapshot(), before)
    }

    // SHIP-06 safe save. FR-EXP-001, AC-DOC-006; ADR-006 save path; PR #6 items 2, 3 (file part), 10, 11.

    private func bytes(_ rel: String) throws -> Data { try Data(contentsOf: dir.appendingPathComponent(rel)) }

    private func put(_ rel: String, _ data: Data) throws -> URL {
        let u = dir.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: u)
        return u
    }

    func testSaveKeepsBOMAndLineEndingsByteForByte() throws {
        // BOM, CRLF, a lone CR, LF and Tamil text, with no final newline.
        let original = Data([0xEF, 0xBB, 0xBF]) + Data("# தலைப்பு\r\nline two\rthree\nlast".utf8)
        let url = try put("bom.md", original)
        let text = try WorkspaceFiles.read(url, inside: dir)
        XCTAssertEqual(text.unicodeScalars.first, "\u{FEFF}", "the BOM is kept in the text")
        try WorkspaceFiles.save(text, to: url, inside: dir)
        XCTAssertEqual(try bytes("bom.md"), original, "an unedited save writes the same bytes")

        try WorkspaceFiles.save(text + " edit", to: url, inside: dir)
        XCTAssertEqual(try bytes("bom.md"), original + Data(" edit".utf8), "an edit changes only the edited bytes")
    }

    func testReadRefusesTextThatIsNotUTF8() throws {
        let original = Data([0x23, 0x20, 0xFF, 0xFE, 0x0A])
        let url = try put("latin.md", original)
        XCTAssertThrowsError(try WorkspaceFiles.read(url, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .notUTF8)
            XCTAssertTrue(error.localizedDescription.contains("not UTF-8"))
        }
        XCTAssertEqual(try bytes("latin.md"), original)
    }

    func testReadOfMissingFileGivesPlainMessage() throws {
        XCTAssertThrowsError(try WorkspaceFiles.read(dir.appendingPathComponent("gone.md"), inside: dir)) { error in
            XCTAssertEqual(error.localizedDescription, "The file or its folder no longer exists.")
        }
    }

    func testSaveKeepsTagsExtendedAttributesPermissionsAndCreationDate() throws {
        let url = try put("tagged.md", Data("old".utf8))
        try (url as NSURL).setResourceValue(["Red", "இயல்"], forKey: .tagNamesKey)
        let value = Array("custom value".utf8)
        XCTAssertEqual(setxattr(url.path, "org.example.iyal-test", value, value.count, 0, 0), 0)
        let created = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.posixPermissions: 0o640, .creationDate: created], ofItemAtPath: url.path)

        try WorkspaceFiles.save("new", to: url, inside: dir)

        XCTAssertEqual(try bytes("tagged.md"), Data("new".utf8))
        let fresh = URL(fileURLWithPath: url.path)
        XCTAssertEqual(Set(try fresh.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []), ["Red", "இயல்"])
        var buffer = [UInt8](repeating: 0, count: 64)
        let size = getxattr(url.path, "org.example.iyal-test", &buffer, buffer.count, 0, 0)
        XCTAssertEqual(size, value.count)
        XCTAssertEqual(Array(buffer.prefix(max(size, 0))), value)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o640)
        XCTAssertEqual(attributes[.creationDate] as? Date, created)
    }

    func testSaveThroughSymbolicLinkKeepsTheLink() throws {
        let real = try put("real.md", Data("old".utf8))
        let link = dir.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        try WorkspaceFiles.save("new", to: link, inside: dir)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), real.path)
        XCTAssertEqual(try bytes("real.md"), Data("new".utf8))
    }

    func testFailureBeforeSwapLeavesFileAndFolderUntouched() throws {
        let url = try put("t.md", Data("old".utf8)); try write("sub/u.md")
        let before = try snapshot()
        var stagedURL: URL?
        struct Injected: Error {}
        let saver = SafeSave(beforeSwap: { staged in
            stagedURL = staged
            // The new bytes are staged outside the workspace; the workspace is still exactly as it was.
            XCTAssertFalse(staged.resolvingSymlinksInPath().path.hasPrefix(self.dir.resolvingSymlinksInPath().path + "/"))
            XCTAssertEqual(try Data(contentsOf: staged), Data("new".utf8))
            XCTAssertEqual(try self.snapshot(), before)
            throw Injected()
        })
        XCTAssertThrowsError(try saver.write(Data("new".utf8), to: url, inside: dir)) { error in
            XCTAssertTrue(error.localizedDescription.hasSuffix("The file on disk was not changed."))
        }
        XCTAssertEqual(try snapshot(), before)
        let staged = try XCTUnwrap(stagedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path), "the staged copy is removed")
    }

    func testSaveRefusesReadOnlyFile() throws {
        let url = try put("ro.md", Data("old".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        XCTAssertThrowsError(try WorkspaceFiles.save("new", to: url, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .saveFailed(reason: "The file is read-only."))
        }
        XCTAssertEqual(try bytes("ro.md"), Data("old".utf8))
    }

    func testSaveInLockedFolderFailsAndKeepsOldBytes() throws {
        let url = try put("locked/t.md", Data("old".utf8))
        let before = try snapshot()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.appendingPathComponent("locked").path)
        XCTAssertThrowsError(try WorkspaceFiles.save("new", to: url, inside: dir)) { error in
            XCTAssertTrue(error.localizedDescription.hasSuffix("The file on disk was not changed."), error.localizedDescription)
        }
        XCTAssertEqual(try snapshot(), before)
    }

    func testSaveRefusesFolder() throws {
        try write("folder.md/inner.md")
        XCTAssertThrowsError(try WorkspaceFiles.save("x", to: dir.appendingPathComponent("folder.md"), inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .notAFile)
        }
    }

    func testSaveRecreatesFileRemovedOutsideTheApp() throws {
        let url = try put("gone.md", Data("old".utf8))
        try FileManager.default.removeItem(at: url)
        try WorkspaceFiles.save("kept edits", to: url, inside: dir)
        XCTAssertEqual(try bytes("gone.md"), Data("kept edits".utf8))
        XCTAssertEqual(try allNames(), ["gone.md"])
    }

    // Yazhini PR 22 Y1: links are followed only inside the open folder.

    private func makeOutside() throws -> URL {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: outside) }
        return outside
    }

    func testLinkToOutsideFileIsRefusedAndOutsideFileUnchanged() throws {
        let secret = try makeOutside().appendingPathComponent("secret.md")
        try Data("outside".utf8).write(to: secret)
        let link = dir.appendingPathComponent("notes.md")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secret)
        XCTAssertThrowsError(try WorkspaceFiles.read(link, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .linkOutsideWorkspace)
            XCTAssertTrue(error.localizedDescription.contains("outside the open folder"))
        }
        XCTAssertThrowsError(try WorkspaceFiles.save("new", to: link, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .linkOutsideWorkspace)
        }
        XCTAssertEqual(try Data(contentsOf: secret), Data("outside".utf8))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), secret.path)
    }

    func testDotDotLinkOutsideIsRefused() throws {
        let outside = try makeOutside()
        let secret = outside.appendingPathComponent("secret.md")
        try Data("outside".utf8).write(to: secret)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        let link = dir.appendingPathComponent("sub/up.md")
        try FileManager.default.createSymbolicLink(atPath: link.path,
                                                   withDestinationPath: "../../\(outside.lastPathComponent)/secret.md")
        XCTAssertEqual(try Data(contentsOf: link), Data("outside".utf8), "the link really reaches the outside file")
        XCTAssertThrowsError(try WorkspaceFiles.save("new", to: link, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .linkOutsideWorkspace)
        }
        XCTAssertThrowsError(try WorkspaceFiles.read(link, inside: dir))
        XCTAssertEqual(try Data(contentsOf: secret), Data("outside".utf8))
    }

    func testLinkChainInsideIsFollowed() throws {
        let real = try put("real.md", Data("old".utf8))
        let first = dir.appendingPathComponent("first.md")
        let second = dir.appendingPathComponent("second.md")
        try FileManager.default.createSymbolicLink(atPath: first.path, withDestinationPath: "real.md")
        try FileManager.default.createSymbolicLink(atPath: second.path, withDestinationPath: "first.md")
        XCTAssertEqual(try WorkspaceFiles.read(second, inside: dir), "old")
        try WorkspaceFiles.save("new", to: second, inside: dir)
        XCTAssertEqual(try Data(contentsOf: real), Data("new".utf8))
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: second.path), "first.md")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: first.path), "real.md")
    }

    func testDanglingLinkIsRefused() throws {
        let link = dir.appendingPathComponent("dangling.md")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "missing.md")
        XCTAssertThrowsError(try WorkspaceFiles.read(link, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .danglingLink)
        }
        XCTAssertThrowsError(try WorkspaceFiles.save("new", to: link, inside: dir)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .danglingLink)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("missing.md").path))
    }

    func testWorkspaceFileKnowsItsRootAndReadsAndSaves() throws {
        try write("sub/deep/n.md", "old")
        let file = try XCTUnwrap(WorkspaceFiles.listMarkdownFiles(in: dir).first)
        XCTAssertEqual(file.root.resolvingSymlinksInPath().path, dir.resolvingSymlinksInPath().path)
        XCTAssertEqual(try WorkspaceFiles.read(file), "old")
        try WorkspaceFiles.save("new", to: file)
        XCTAssertEqual(try bytes("sub/deep/n.md"), Data("new".utf8))
    }

    func testLockedFileIsRefusedAndUnchanged() throws {
        let url = try put("uchg.md", Data("old".utf8))
        XCTAssertEqual(chflags(url.path, UInt32(UF_IMMUTABLE)), 0)
        defer { _ = chflags(url.path, 0) }
        XCTAssertThrowsError(try WorkspaceFiles.save("new", to: url, inside: dir)) { error in
            XCTAssertTrue(error.localizedDescription.hasSuffix("The file on disk was not changed."), error.localizedDescription)
        }
        XCTAssertEqual(try bytes("uchg.md"), Data("old".utf8))
    }

    // SHIP-10-F3, F4 (AC-WORK-006 with AC-DOC-006): with `expecting`, SafeSave checks the disk right before its swap.

    func testSaveExpectingSameBytesWrites() throws {
        let url = try put("e.md", Data("old".utf8))
        try SafeSave().write(Data("new".utf8), to: url, inside: dir, expecting: Data("old".utf8))
        XCTAssertEqual(try bytes("e.md"), Data("new".utf8))
        XCTAssertEqual(try allNames(), ["e.md"])
    }

    func testSaveExpectingRefusesWhenDiskChanged() throws {
        let url = try put("e.md", Data("theirs".utf8))
        let before = try snapshot()
        XCTAssertThrowsError(try SafeSave().write(Data("mine".utf8), to: url, inside: dir, expecting: Data("old".utf8))) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .changedOnDisk(diskData: Data("theirs".utf8)))
        }
        XCTAssertEqual(try snapshot(), before)
    }

    /// F4: a change that lands after the save started (after staging, before the swap) is still caught.
    func testLateOutsideChangeDuringSaveIsCaught() throws {
        let url = try put("e.md", Data("old".utf8))
        var stagedURL: URL?
        let saver = SafeSave(
            beforeSwap: { staged in stagedURL = staged },
            beforeDiskCheck: { target in try Data("theirs".utf8).write(to: target) }
        )
        XCTAssertThrowsError(try saver.write(Data("mine".utf8), to: url, inside: dir, expecting: Data("old".utf8))) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .changedOnDisk(diskData: Data("theirs".utf8)))
        }
        XCTAssertNil(stagedURL, "the check runs before the swap step")
        XCTAssertEqual(try bytes("e.md"), Data("theirs".utf8))
        XCTAssertEqual(try allNames(), ["e.md"])
    }

    /// F3: a file IYAL cannot read is never saved over, because it cannot tell whether another app changed it.
    func testUnreadableFileIsNotSavedOver() throws {
        let url = try put("w.md", Data("old".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o200], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        XCTAssertThrowsError(try SafeSave().write(Data("new".utf8), to: url, inside: dir, expecting: Data("old".utf8))) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .saveFailed(
                reason: "IYAL could not read the file on disk to check it for changes made by other apps."))
            XCTAssertTrue(error.localizedDescription.hasSuffix("The file on disk was not changed."))
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        XCTAssertEqual(try bytes("w.md"), Data("old".utf8))
        XCTAssertEqual(try allNames(), ["w.md"])
    }

    func testFileRemovedDuringSaveIsNotWritten() throws {
        let url = try put("e.md", Data("old".utf8))
        let saver = SafeSave(beforeDiskCheck: { target in try FileManager.default.removeItem(at: target) })
        XCTAssertThrowsError(try saver.write(Data("new".utf8), to: url, inside: dir, expecting: Data("old".utf8))) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .saveFailed(reason: "The file was moved or deleted while saving."))
        }
        XCTAssertEqual(try allNames(), [])
    }

    /// A file already missing when the save starts is put back, as without `expecting` (SHIP-06, X05).
    func testSaveExpectingPutsBackFileMissingAtStart() throws {
        let url = try put("gone.md", Data("old".utf8))
        try FileManager.default.removeItem(at: url)
        try SafeSave().write(Data("kept".utf8), to: url, inside: dir, expecting: Data("old".utf8))
        XCTAssertEqual(try bytes("gone.md"), Data("kept".utf8))
    }

    private func snapshot() throws -> [String: Data] {
        var out: [String: Data] = [:]
        let e = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        for case let u as URL in e {
            out[u.path] = (try? Data(contentsOf: u)) ?? Data()
        }
        return out
    }
}
