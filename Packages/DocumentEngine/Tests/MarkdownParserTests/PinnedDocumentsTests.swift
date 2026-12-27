// covers: AC-WORK-017
// Pinned documents (FR-WS-006): the list, its order, the limit, renames and the stored form. No file is touched.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct PinnedDocumentsTests {
    /// What `pin` throws for this list and path (the list is not changed).
    private func pinError(_ list: PinnedDocuments, _ path: String) -> PinnedDocuments.PinError? {
        var copy = list
        do { try copy.pin(path); return nil } catch { return error as? PinnedDocuments.PinError }
    }

    @Test func pinsKeepTheOrderAndRepeatsChangeNothing() throws {
        var p = PinnedDocuments()
        try p.pin("b.md"); try p.pin("a.md"); try p.pin("b.md")
        #expect(p.paths == ["b.md", "a.md"])
        p.unpin("b.md")
        #expect(p.paths == ["a.md"])
        p.unpin("zzz.md")
        #expect(p.paths == ["a.md"])
    }

    @Test func theUserChoosesTheOrder() throws {
        var p = PinnedDocuments()
        for n in ["a.md", "b.md", "c.md"] { try p.pin(n) }
        p.move(from: 2, to: 0)
        #expect(p.paths == ["c.md", "a.md", "b.md"])
        p.move(from: 0, to: 99)
        #expect(p.paths == ["a.md", "b.md", "c.md"])
        p.move(from: 7, to: 0)
        #expect(p.paths == ["a.md", "b.md", "c.md"])
    }

    @Test func atMostFiftyPins() throws {
        var p = PinnedDocuments()
        for n in 0..<PinnedDocuments.maxPins { try p.pin("f\(n).md") }
        #expect(pinError(p, "one-more.md") == .limitReached)
        try p.pin("f3.md")   // already pinned: still fine
        #expect(p.paths.count == 50)
    }

    @Test func badPathsAreRefused() {
        let p = PinnedDocuments()
        for bad in ["", "/etc/passwd", "../x.md", "a/../x.md", "a//b.md", "./a.md", "a/", "a\\b.md", "a\u{0}b.md", "a\nb.md"] {
            #expect(pinError(p, bad) == .invalidPath, "\(bad)")
        }
        #expect(p.paths.isEmpty)
    }

    @Test func aPinFollowsARenameOrAMoveOfTheFileOrItsFolder() throws {
        var p = PinnedDocuments()
        for n in ["a.md", "notes/b.md", "notes/deep/c.md", "other.md"] { try p.pin(n) }
        do { let changed = p.renamed(from: "a.md", to: "z.md"); #expect(changed) }
        do { let changed = p.renamed(from: "notes", to: "ideas"); #expect(changed) }
        #expect(p.paths == ["z.md", "ideas/b.md", "ideas/deep/c.md", "other.md"])
        do { let changed = p.renamed(from: "nothing.md", to: "x.md"); #expect(!changed) }
        // a folder name that only starts the same is not the folder
        do { let changed = p.renamed(from: "idea", to: "x"); #expect(!changed) }
    }

    @Test func aRenameOntoAnotherPinKeepsTheOneThatWasThere() throws {
        var p = PinnedDocuments()
        try p.pin("a.md"); try p.pin("b.md")
        p.renamed(from: "a.md", to: "b.md")
        #expect(p.paths == ["b.md"])
    }

    @Test func aMovedPinThatLandsOnAnotherPinIsDroppedAndTheOtherKeepsItsPlace() throws {
        var p = PinnedDocuments()
        for n in ["a.md", "c.md", "b.md"] { try p.pin(n) }
        p.renamed(from: "a.md", to: "b.md")
        #expect(p.paths == ["c.md", "b.md"])
        var q = PinnedDocuments()
        for n in ["notes/a.md", "x.md", "ideas/a.md"] { try q.pin(n) }
        q.renamed(from: "notes", to: "ideas")
        #expect(q.paths == ["x.md", "ideas/a.md"])
    }

    @Test func missingFilesStayListedUntilRemoved() throws {
        var p = PinnedDocuments()
        try p.pin("a.md"); try p.pin("gone.md")
        #expect(p.missing(existing: ["a.md", "c.md"]) == ["gone.md"])
        #expect(p.paths == ["a.md", "gone.md"])
        p.unpin("gone.md")
        #expect(p.missing(existing: ["a.md"]).isEmpty)
    }

    @Test func tamilNamesInAnotherUnicodeFormAreTheSamePin() throws {
        let nfc = "\u{0B95}\u{0BCA}.md", nfd = "\u{0B95}\u{0BC6}\u{0BBE}.md"
        var p = PinnedDocuments()
        try p.pin(nfc); try p.pin(nfd)
        #expect(p.paths.count == 1)
        #expect(p.missing(existing: [nfd]).isEmpty)
        p.unpin(nfd)
        #expect(p.paths.isEmpty)
    }

    @Test func theStoredFormRoundTripsWithTheSameBytes() throws {
        var p = PinnedDocuments()
        try p.pin("a/b.md"); try p.pin("\u{0B95}\u{0BCA}.md")
        let data = p.encoded()
        #expect(PinnedDocuments.decoded(from: data) == p)
        #expect(data == PinnedDocuments.decoded(from: data).encoded())
        #expect(PinnedDocuments.isReadable(data))
    }

    @Test func aDamagedOrNewerFileGivesAnEmptyListAndIsNotRewritable() {
        for text in ["", "not json", "{\"version\":2,\"pins\":[\"a.md\"]}", "{\"pins\":[\"a.md\"]}"] {
            let d = Data(text.utf8)
            #expect(PinnedDocuments.decoded(from: d).paths.isEmpty)
            #expect(!PinnedDocuments.isReadable(d))
        }
        #expect(!PinnedDocuments.isReadable(Data(count: PinnedDocuments.maxFileBytes + 1)))
    }

    @Test func badEntriesRepeatsAndTooManyAreDroppedOnRead() {
        let many = (0..<80).map { "\"f\($0).md\"" }.joined(separator: ",")
        let d = Data("{\"version\":1,\"pins\":[\"../x.md\",\"a.md\",\"a.md\",\(many)]}".utf8)
        let p = PinnedDocuments.decoded(from: d)
        #expect(p.paths.first == "a.md")
        #expect(p.paths.count == PinnedDocuments.maxPins)
        #expect(!p.paths.contains("../x.md"))
    }

    @Test func theLibraryKeepsOneListPerFolderAndRoundTrips() throws {
        var a = PinnedDocuments(), b = PinnedDocuments()
        try a.pin("x.md"); try b.pin("y.md"); try b.pin("z.md")
        var lib = PinnedLibrary()
        lib.set(a, for: "/Users/me/one"); lib.set(b, for: "/Users/me/two")
        #expect(lib.list(for: "/Users/me/two").paths == ["y.md", "z.md"])
        #expect(lib.list(for: "/nowhere").paths.isEmpty)
        let data = lib.encoded()
        #expect(PinnedLibrary.decoded(from: data) == lib)
        #expect(data == PinnedLibrary.decoded(from: data).encoded())
        lib.set(PinnedDocuments(), for: "/Users/me/one")
        #expect(lib.list(for: "/Users/me/one").paths.isEmpty)
        #expect(PinnedLibrary.decoded(from: lib.encoded()).list(for: "/Users/me/two").paths == ["y.md", "z.md"])
    }

    @Test func theLibraryDropsTheOldestFoldersPastTheLimitAndRefusesDamagedFiles() throws {
        var one = PinnedDocuments()
        try one.pin("a.md")
        var lib = PinnedLibrary()
        for n in 0..<(PinnedLibrary.maxWorkspaces + 5) { lib.set(one, for: "/f\(n)") }
        #expect(lib.lists.count == PinnedLibrary.maxWorkspaces)
        #expect(lib.list(for: "/f0").paths.isEmpty && lib.list(for: "/f204").paths == ["a.md"])
        for text in ["", "x", "{\"version\":9,\"workspaces\":[]}"] {
            #expect(!PinnedLibrary.isReadable(Data(text.utf8)))
            #expect(PinnedLibrary.decoded(from: Data(text.utf8)).lists.isEmpty)
        }
        #expect(!PinnedLibrary.isReadable(Data(count: PinnedLibrary.maxFileBytes + 1)))
    }
}
