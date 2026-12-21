// covers: AC-WORK-002
// covers: AC-DOC-006
import MarkdownParser
import XCTest
@testable import IYAL

extension FileManager {
    /// The temporary folder by its real path. M1-35: without the App Sandbox the temporary folder is under
    /// `/var/folders`, and `/var` is a link to `/private/var`; IYAL works with real paths (SYMLINK-001), so tests
    /// that compare paths start from the real path, as they did inside the sandbox container (no link there).
    var realTemporaryDirectory: URL {
        let path = temporaryDirectory.path
        guard let real = realpath(path, nil) else { return temporaryDirectory }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }
}

final class WorkspaceFilesTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.realTemporaryDirectory.appendingPathComponent("iyal-test-\(UUID().uuidString)")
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

    /// M1-19 read hook (Vignesh and Yazhini follow-up): the read passes through the source-aware model and gives
    /// back exactly the bytes on disk, for a file with a BOM, mixed line endings, a NUL byte and constructs the
    /// product does not know.
    func testReadThroughTheSourceModelKeepsEveryByte() throws {
        let original = Data([0xEF, 0xBB, 0xBF]) + Data("---\r\nt: x\r\n---\r\n:::note\r\n$$ x $$\rlone\nlf\n".utf8)
            + Data([0x00]) + Data("<div>\nraw\n</div>\n".utf8)
        let url = try put("model.md", original)
        let text = try WorkspaceFiles.read(url, inside: dir)
        XCTAssertEqual(Data(text.utf8), original)
        try WorkspaceFiles.save(text, to: url, inside: dir)
        XCTAssertEqual(try bytes("model.md"), original)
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

    // SHIP-11 part a: New Markdown file core (FR-WS-003; AC-WORK-007, 008, 009 support; UXC-FILEOPS-01 N01, N02,
    // N05, R02, R03, R08, NR01..NR06, Y01, Y02, E01, E04, E05; SYMLINK-001).

    private let ops = WorkspaceFileOperations()

    /// N01: the file is empty and is the only change to the folder.
    func testNewMarkdownFileIsEmptyAndTheOnlyChange() throws {
        try write("a.md", "# A\n"); try write("sub/b.md", "B")
        let before = try snapshot()
        let url = try ops.newMarkdownFile(in: dir, inside: dir)
        XCTAssertEqual(url, dir.appendingPathComponent("Untitled.md"))
        var after = try snapshot()
        XCTAssertEqual(after.removeValue(forKey: url.path), Data())
        XCTAssertEqual(after, before)
    }

    /// N02: names are compared ignoring case and Unicode form; the next free number is used.
    func testNewMarkdownFilePicksNextFreeNameIgnoringCase() throws {
        try write("untitled.md", "mine"); try write("UNTITLED 2.MD", "mine too")
        let url = try ops.newMarkdownFile(in: dir, inside: dir)
        XCTAssertEqual(url.lastPathComponent, "Untitled 3.md")
        XCTAssertEqual(try bytes("untitled.md"), Data("mine".utf8))
        XCTAssertEqual(try ops.newMarkdownFile(in: dir, inside: dir).lastPathComponent, "Untitled 4.md")
        XCTAssertTrue(FileNames.folded("caf\u{E9}.md") == FileNames.folded("CAFE\u{301}.MD"))
    }

    /// N02: another app that makes the same name first is never overwritten; IYAL takes the next name.
    func testNewMarkdownFileNeverOverwritesWhenAnotherAppWinsTheRace() throws {
        var tried: [String] = []
        let racing = WorkspaceFileOperations(beforeCreate: { folder, name in
            tried.append(name)
            if name == "Untitled.md" { try Data("theirs".utf8).write(to: folder.appendingPathComponent(name)) }
        })
        let url = try racing.newMarkdownFile(in: dir, inside: dir)
        XCTAssertEqual(tried, ["Untitled.md", "Untitled 2.md"])
        XCTAssertEqual(url.lastPathComponent, "Untitled 2.md")
        XCTAssertEqual(try bytes("Untitled.md"), Data("theirs".utf8))
        XCTAssertEqual(try bytes("Untitled 2.md"), Data())
    }

    func testNewMarkdownFileGoesInTheGivenSubfolder() throws {
        try write("notes/deep/x.md")
        let folder = dir.appendingPathComponent("notes/deep")
        let url = try ops.newMarkdownFile(in: folder, inside: dir)
        XCTAssertEqual(url, folder.appendingPathComponent("Untitled.md"))
        XCTAssertEqual(try bytes("notes/deep/Untitled.md"), Data())
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Untitled.md").path))
    }

    /// Y02: a folder reached through a link is allowed when its real folder is inside the workspace.
    func testNewMarkdownFileThroughLinkToFolderInsideIsAllowed() throws {
        try write("real/x.md")
        let link = dir.appendingPathComponent("shortcut")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "real")
        XCTAssertTrue(WorkspaceFileOperations.canCreateItems(in: link, inside: dir))
        _ = try ops.newMarkdownFile(in: link, inside: dir)
        XCTAssertEqual(try bytes("real/Untitled.md"), Data())
    }

    /// Y02, E05: a link to a folder outside the workspace, or to nothing, is refused and nothing is made.
    func testNewMarkdownFileThroughLinkOutsideOrDanglingIsRefused() throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        let away = dir.appendingPathComponent("away")
        try FileManager.default.createSymbolicLink(atPath: away.path, withDestinationPath: outside.path)
        let gone = dir.appendingPathComponent("gone")
        try FileManager.default.createSymbolicLink(atPath: gone.path, withDestinationPath: "missing-folder")
        for (folder, name) in [(away, "away"), (gone, "gone")] {
            XCTAssertFalse(WorkspaceFileOperations.canCreateItems(in: folder, inside: dir))
            XCTAssertThrowsError(try ops.newMarkdownFile(in: folder, inside: dir)) { error in
                XCTAssertEqual(error as? FileOperationError, .linkOutsideWorkspace(item: name))
            }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: outside.path), [])
        XCTAssertEqual(try allNames(), ["away", "gone"])
    }

    /// N05, E01: a folder that cannot be changed gives a plain permission error and stays as it was.
    func testNewMarkdownFileInLockedFolderFailsAndLeavesNothing() throws {
        try write("locked/keep.md")
        let locked = dir.appendingPathComponent("locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        XCTAssertFalse(WorkspaceFileOperations.canCreateItems(in: locked, inside: dir))
        XCTAssertThrowsError(try ops.newMarkdownFile(in: locked, inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .noPermission(item: "locked"))
            XCTAssertEqual(error.localizedDescription,
                           "\"locked\" can't be changed. You don't have permission to change this folder.")
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: locked.path), ["keep.md"])
    }

    /// E04.
    func testNewMarkdownFileInMissingFolderSaysSo() throws {
        XCTAssertThrowsError(try ops.newMarkdownFile(in: dir.appendingPathComponent("vanished"), inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .folderMissing(folder: "vanished"))
        }
        XCTAssertEqual(try allNames(), [])
        let goneRoot = dir.appendingPathComponent("old-root")
        XCTAssertThrowsError(try ops.newMarkdownFile(in: dir, inside: goneRoot)) { error in
            XCTAssertEqual(error as? FileOperationError, .folderMissing(folder: "old-root"))
        }
    }

    /// NR01..NR06 and N03, including the 255-byte boundary with Tamil letters (3 bytes each).
    func testNameRulesAndMarkdownExtension() throws {
        XCTAssertEqual(FileNames.problem(in: FileNames.trimmed("   ")), .empty)
        XCTAssertEqual(FileNames.problem(in: "a/b.md"), .slashOrColon)
        XCTAssertEqual(FileNames.problem(in: "a:b.md"), .slashOrColon)
        XCTAssertEqual(FileNames.problem(in: "."), .notAllowed)
        XCTAssertEqual(FileNames.problem(in: ".."), .notAllowed)
        XCTAssertEqual(FileNames.problem(in: "a\nb.md"), .notAllowed)
        let stem = String(repeating: "த", count: 84)
        XCTAssertNil(FileNames.problem(in: FileNames.markdownName(fromTyped: stem)), "252 + 3 = 255 bytes")
        XCTAssertEqual(FileNames.problem(in: FileNames.markdownName(fromTyped: stem + "a")), .tooLong)
        XCTAssertNil(FileNames.problem(in: ".plan.md"))
        XCTAssertEqual(FileNames.warning(for: ".plan.md"), FileNames.hiddenWarning)
        XCTAssertEqual(FileNames.markdownName(fromTyped: "  notes "), "notes.md")
        XCTAssertEqual(FileNames.markdownName(fromTyped: "notes.txt"), "notes.txt.md")
        XCTAssertEqual(FileNames.markdownName(fromTyped: "Notes.MD"), "Notes.MD")
        XCTAssertEqual(FileNames.markdownName(fromTyped: "குறிப்பு 🌱"), "குறிப்பு 🌱.md")
    }

    /// Section 4 step 5: the new file gets the typed name, trimmed (R08); nothing else changes.
    func testRenameNewFileGivesItTheTypedName() throws {
        let url = try ops.newMarkdownFile(in: dir, inside: dir)
        let renamed = try ops.rename(url, to: "  குறிப்பு.md ", inside: dir)
        XCTAssertEqual(renamed, dir.appendingPathComponent("குறிப்பு.md"))
        XCTAssertEqual(try allNames().map(\.precomposedStringWithCanonicalMapping),
                       ["குறிப்பு.md".precomposedStringWithCanonicalMapping])
        XCTAssertEqual(try ops.rename(renamed, to: "குறிப்பு.md", inside: dir), renamed, "same name does nothing")
    }

    /// R03: a name another item has, ignoring case, is refused and nothing is replaced. Bad names are refused too.
    func testRenameNeverReplacesAnotherItem() throws {
        try write("Plan.md", "keep me")
        let url = try ops.newMarkdownFile(in: dir, inside: dir)
        XCTAssertThrowsError(try ops.rename(url, to: "plan.MD", inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .nameTaken(name: "plan.MD"))
        }
        XCTAssertThrowsError(try ops.rename(url, to: "a/b.md", inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .invalidName(.slashOrColon))
        }
        XCTAssertEqual(try bytes("Plan.md"), Data("keep me".utf8))
        XCTAssertEqual(try allNames(), ["Plan.md", "Untitled.md"])
    }

    /// R02: changing only upper and lower case of the same item works on a case-insensitive disk.
    func testRenameChangesOnlyCase() throws {
        let url = try ops.newMarkdownFile(in: dir, inside: dir)
        let renamed = try ops.rename(url, to: "untitled.md", inside: dir)
        XCTAssertEqual(renamed.lastPathComponent, "untitled.md")
        XCTAssertEqual(try allNames(), ["untitled.md"])
    }

    /// Y01: a link is renamed itself; its target keeps its name. E03 when the item is gone.
    func testRenameOfLinkRenamesTheLinkAndMissingItemSaysSo() throws {
        try write("target.md", "t")
        let link = dir.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "target.md")
        let renamed = try ops.rename(link, to: "other.md", inside: dir)
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: renamed.path), "target.md")
        XCTAssertEqual(try allNames(), ["other.md", "target.md"])
        XCTAssertThrowsError(try ops.rename(link, to: "again.md", inside: dir)) { error in
            XCTAssertEqual(error as? FileOperationError, .itemMissing(item: "link.md"))
        }
    }

    // MARK: Save through the engine (M1-22; AC-DOC-006, AC-WORK-013, FR-EXP-001)

    /// AC-DOC-006: open, edit through the engine, save, reopen: the bytes are the edited bytes and nothing else
    /// changed (BOM, CRLF, a lone CR, NUL, unknown constructs, Tamil). The folder holds only the file afterwards.
    func testEngineSaveAndReopenGiveTheSameBytes() throws {
        let fixtures: [(String, Data)] = [
            ("bom-crlf.md", Data([0xEF, 0xBB, 0xBF]) + Data("# தலைப்பு\r\nline two\r\nlast".utf8)),
            ("mixed.md", Data("---\r\nt: x\r\n---\r\n:::note\r\n$$ x $$\rlone\nlf\n".utf8) + Data([0x00])
                + Data("<div>\nraw\n</div>\n".utf8)),
            ("empty.md", Data()),
            ("tamil.md", Data("இயல் 🙂\n\n| a | b |\n|---|---|\n| 1 | 2 |\n".utf8)),
        ]
        for (name, original) in fixtures {
            let url = try put(name, original)
            let file = WorkspaceFile(relativePath: url.lastPathComponent, url: url)
            let opened = try WorkspaceFiles.open(file)
            XCTAssertEqual(opened.data, original); XCTAssertEqual(Data(opened.text.utf8), original)
            var editor = DocumentEditor(model: opened.model)

            // No edit: the same bytes go back.
            XCTAssertEqual(try WorkspaceFiles.save(&editor, to: file, expecting: original), original)
            XCTAssertEqual(try bytes(name), original, name)
            XCTAssertFalse(editor.isDirty)

            // One edit at the end: only those bytes change; reopen gives exactly the saved bytes.
            let edited = original + Data(" ஒரு திருத்தம்".utf8)
            try editor.adopt([UInt8](edited), expectedVersion: editor.version)
            XCTAssertTrue(editor.isDirty)
            let written = try WorkspaceFiles.save(&editor, to: file, expecting: original)
            XCTAssertEqual(written, edited)
            XCTAssertEqual(try WorkspaceFiles.open(file).data, edited, name)
            XCTAssertFalse(editor.isDirty)
        }
        XCTAssertEqual(try allNames(), fixtures.map(\.0).sorted(), "no temporary, backup or lock file in the folder")
    }

    /// A read-only document (not UTF-8) gives the save no bytes: the file is never written.
    func testEngineSaveRefusesAReadOnlyDocument() throws {
        let original = Data([0x23, 0x20, 0xFF, 0xFE, 0x0A])
        let url = try put("latin.md", original)
        var editor = DocumentEditor(bytes: [UInt8](original))
        XCTAssertThrowsError(try WorkspaceFiles.save(&editor, to: WorkspaceFile(relativePath: url.lastPathComponent, url: url), expecting: original)) { error in
            guard case .saveFailed? = error as? WorkspaceFileError else { return XCTFail("\(error)") }
        }
        XCTAssertEqual(try bytes("latin.md"), original)
        XCTAssertEqual(try allNames(), ["latin.md"])
    }

    /// AC-WORK-006 still holds on the engine path: a file another app changed is not saved over, and the editor
    /// stays dirty.
    func testEngineSaveKeepsTheChangedOnDiskRule() throws {
        let url = try put("c.md", Data("theirs".utf8))
        var editor = DocumentEditor(bytes: Array("old".utf8))
        try editor.adopt(Array("mine".utf8), expectedVersion: 0)
        XCTAssertThrowsError(try WorkspaceFiles.save(&editor, to: WorkspaceFile(relativePath: url.lastPathComponent, url: url), expecting: Data("old".utf8))) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .changedOnDisk(diskData: Data("theirs".utf8)))
        }
        XCTAssertTrue(editor.isDirty)
        XCTAssertEqual(try bytes("c.md"), Data("theirs".utf8))
    }

    /// The read-back after the swap: when another app writes right after it, the engine does not count the save
    /// as done (the document stays Edited) and the caller learns what was written and what the disk holds now.
    func testEngineSaveIsNotConfirmedWhenTheFileChangesRightAfterTheSwap() throws {
        let url = try put("r.md", Data("old".utf8))
        var editor = DocumentEditor(bytes: Array("old".utf8))
        try editor.adopt(Array("new".utf8), expectedVersion: 0)
        let saver = SafeSave(afterSwap: { target in try? Data("theirs".utf8).write(to: target) })
        XCTAssertThrowsError(try WorkspaceFiles.save(&editor, to: WorkspaceFile(relativePath: url.lastPathComponent, url: url),
                                                     expecting: Data("old".utf8), using: saver)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .notVerified(written: Data("new".utf8), diskData: Data("theirs".utf8)))
        }
        XCTAssertTrue(editor.isDirty)
    }

    /// The read-back finds no file (removed right after the swap): not confirmed, `diskData` is nil.
    func testEngineSaveIsNotConfirmedWhenTheFileVanishesRightAfterTheSwap() throws {
        let url = try put("v.md", Data("old".utf8))
        var editor = DocumentEditor(bytes: Array("old".utf8))
        try editor.adopt(Array("new".utf8), expectedVersion: 0)
        let saver = SafeSave(afterSwap: { target in try? FileManager.default.removeItem(at: target) })
        XCTAssertThrowsError(try WorkspaceFiles.save(&editor, to: WorkspaceFile(relativePath: url.lastPathComponent, url: url),
                                                     expecting: Data("old".utf8), using: saver)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .notVerified(written: Data("new".utf8), diskData: nil))
        }
        XCTAssertTrue(editor.isDirty)
    }

    /// Yazhini PR 112 finding 1: a link put at the path right after the swap is not followed by the read-back,
    /// so the save is not confirmed and the outside file's bytes are never returned.
    func testEngineSaveReadBackDoesNotFollowALinkPutAtThePath() throws {
        let url = try put("l.md", Data("old".utf8))
        let other = try put("other.md", Data("elsewhere".utf8))
        var editor = DocumentEditor(bytes: Array("old".utf8))
        try editor.adopt(Array("new".utf8), expectedVersion: 0)
        let saver = SafeSave(afterSwap: { target in
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.createSymbolicLink(at: target, withDestinationURL: other)
        })
        XCTAssertThrowsError(try WorkspaceFiles.save(&editor, to: WorkspaceFile(relativePath: "l.md", url: url),
                                                     expecting: Data("old".utf8), using: saver)) { error in
            XCTAssertEqual(error as? WorkspaceFileError, .notVerified(written: Data("new".utf8), diskData: nil))
        }
        XCTAssertTrue(editor.isDirty)
    }

    /// AC-WORK-013: a failure before the swap leaves the old bytes, a dirty editor and a clean folder.
    func testEngineSaveFailureBeforeTheSwapLeavesOldBytesAndDirtyEditor() throws {
        struct Injected: Error {}
        let url = try put("f.md", Data("old".utf8))
        var editor = DocumentEditor(bytes: Array("old".utf8))
        try editor.adopt(Array("new".utf8), expectedVersion: 0)
        let saver = SafeSave(beforeSwap: { _ in throw Injected() })
        XCTAssertThrowsError(try WorkspaceFiles.save(&editor, to: WorkspaceFile(relativePath: url.lastPathComponent, url: url),
                                                     expecting: Data("old".utf8), using: saver))
        XCTAssertTrue(editor.isDirty)
        XCTAssertEqual(try bytes("f.md"), Data("old".utf8))
        XCTAssertEqual(try allNames(), ["f.md"])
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
