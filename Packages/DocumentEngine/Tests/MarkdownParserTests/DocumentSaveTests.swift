// covers: AC-DOC-006 (save and reopen give the same bytes)
// covers: AC-DOC-007 (unknown constructs, BOM and line endings outside the edit are kept on save)
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct DocumentSaveTests {
    func b(_ s: String) -> [UInt8] { Array(s.utf8) }

    static let unknownMix = "---\ntitle: x\n---\n\n# Head\n\n:::note\nunknown {#id .c}\n:::\n\nA paragraph.\n\n$$ x^2 $$\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n<div>\nraw\n</div>\n"

    /// Saves like the app does: ticket, "write" (here: the bytes go to a buffer), read back, confirm.
    func saveAndReopen(_ e: inout DocumentEditor) throws -> [UInt8] {
        let ticket = try e.saveTicket()
        let disk = ticket.bytes
        try e.confirmSaved(ticket, readBack: disk)
        return SourceModel(bytes: disk).serialize()
    }

    @Test func noEditSaveGivesTheSameBytes() throws {
        for text in [Self.unknownMix, "\u{FEFF}# BOM\r\nline\r\n", "a\nb\r\nc\rd", "", "no newline", "தமிழ் 🙂\n"] {
            var e = DocumentEditor(bytes: b(text))
            #expect(try saveAndReopen(&e) == b(text))
            #expect(!e.isDirty)
        }
    }

    @Test func editedSaveReopensToTheEditedBytesAndKeepsTheRest() throws {
        var e = DocumentEditor(bytes: b(Self.unknownMix))
        let target = Self.unknownMix.replacingOccurrences(of: "A paragraph.", with: "ஒரு பத்தி.")
        try e.adopt(b(target), expectedVersion: 0)
        #expect(e.isDirty)
        #expect(try saveAndReopen(&e) == b(target))
        #expect(!e.isDirty)
        // Undo after the save works and makes it dirty again (saving is not a barrier).
        try e.undo(expectedVersion: e.version)
        #expect(e.bytes == b(Self.unknownMix)); #expect(e.isDirty)
    }

    @Test func readOnlyDocumentGivesNoTicket() {
        let e = DocumentEditor(bytes: [0x23, 0x20, 0xFF, 0xFE, 0x0A])
        #expect(throws: SaveError.readOnly(.notUTF8)) { try e.saveTicket() }
    }

    @Test func readBackThatDiffersIsNotCountedAsSaved() throws {
        var e = DocumentEditor(bytes: b("abc\n"))
        try e.adopt(b("abcd\n"), expectedVersion: 0)
        let t = try e.saveTicket()
        #expect(throws: SaveError.readBackMismatch) { try e.confirmSaved(t, readBack: b("abc\n")) }
        #expect(e.isDirty)
    }

    @Test func readBackThatDoesNotReopenAsEditableIsNotCountedAsSaved() throws {
        // A ticket can only hold editable bytes; a forged one with bytes that are not UTF-8 shows the reopen check.
        var e = DocumentEditor(bytes: b("x"))
        try e.adopt(b("y"), expectedVersion: 0)
        let real = try e.saveTicket()
        let forged = SaveTicket(bytes: [0xFF], version: real.version, epoch: real.epoch)
        #expect(throws: SaveError.reopenMismatch) { try e.confirmSaved(forged, readBack: [0xFF]) }
        #expect(e.isDirty)
    }

    @Test func aReloadDuringTheSaveMakesTheTicketStale() throws {
        var e = DocumentEditor(bytes: b("one\n"))
        try e.adopt(b("two\n"), expectedVersion: 0)
        let t = try e.saveTicket()
        e.reset(model: SourceModel(bytes: b("disk\n")))
        #expect(throws: SaveError.staleTicket) { try e.confirmSaved(t, readBack: t.bytes) }
        #expect(!e.isDirty)   // the reload itself is clean; the stale save changed nothing
        #expect(e.bytes == b("disk\n"))
    }

    /// M1-22-F2: the check needs the ticket only, so it runs on another thread while the editor takes more edits. The
    /// proof is then recorded in the live editor; after a reload it is refused.
    @Test func aSaveIsVerifiedAwayFromTheEditorAndRecordedLater() async throws {
        var e = DocumentEditor(bytes: b("one\n"))
        try e.adopt(b("two\n"), expectedVersion: 0)
        let t = try e.saveTicket()
        let proof = try await Task.detached { try t.verified(readBack: t.bytes) }.value
        var typed = e
        try typed.adopt(b("two more\n"), expectedVersion: typed.version)
        try typed.recordSaved(proof)
        #expect(typed.isDirty)
        #expect(typed.bytes == b("two more\n"))   // recording a save never touches the newer text
        var reloaded = e
        reloaded.reset(model: SourceModel(bytes: b("disk\n")))
        #expect(!reloaded.accepts(t))
        #expect(throws: SaveError.staleTicket) { try reloaded.recordSaved(proof) }
        try e.recordSaved(proof)
        #expect(!e.isDirty)
        #expect(throws: SaveError.readBackMismatch) { try t.verified(readBack: b("other\n")) }
    }

    @Test func editsDuringTheSaveStayDirtyAndUndoDoesNotFakeClean() throws {
        var e = DocumentEditor(bytes: b("a"))
        try e.adopt(b("ab"), expectedVersion: 0)
        let t = try e.saveTicket()
        try e.adopt(b("abc"), expectedVersion: e.version)
        try e.confirmSaved(t, readBack: t.bytes)
        #expect(e.isDirty)
        try e.undo(expectedVersion: e.version)
        #expect(e.bytes == b("ab"))
        #expect(e.isDirty)   // cannot be proven the saved state, so it stays marked Edited
    }

    @Test func bridgingEditIsTheSmallestRangeOnCharacterBoundaries() throws {
        // A Tamil letter shares its first bytes with the next one: the range must widen to whole characters.
        let old = b("அ"), new = b("ஆ")
        let edit = try #require(DocumentEditor.bridgingEdit(from: old, to: new))
        #expect(edit.start == 0); #expect(edit.end == old.count); #expect(edit.replacement == new)
        #expect(edit.expectedBytes == old)
        #expect(DocumentEditor.bridgingEdit(from: b("same"), to: b("same")) == nil)
        let ins = try #require(DocumentEditor.bridgingEdit(from: b("hello world"), to: b("hello, world")))
        #expect(ins == ByteEdit(start: 5, end: 5, replacement: b(","), expectedBytes: []))
    }

    @Test func bridgingEditNeverSplitsACRLFPair() throws {
        var e = DocumentEditor(bytes: b("a\r\nb\r\n"))
        // Inserting a CR before the CR of a pair, or an LF after it, must not cut the pair.
        try e.adopt(b("a\r\r\nb\r\n"), expectedVersion: 0)
        #expect(e.bytes == b("a\r\r\nb\r\n"))
        try e.adopt(b("a\r\r\n\nb\r\n"), expectedVersion: e.version)
        #expect(e.bytes == b("a\r\r\n\nb\r\n"))
        // Line breaks are kept as given (the text box shows them), not rewritten.
        try e.adopt(b("a\r\r\n\nb\r\nnew\n"), expectedVersion: e.version)
        #expect(e.bytes == b("a\r\r\n\nb\r\nnew\n"))
    }

    @Test func adoptKeepsExactlyOneByteOrderMarkWhateverTheTextBoxDoes() throws {
        let bom = "\u{FEFF}"
        var e = DocumentEditor(bytes: b(bom + "hello\n"))
        // Typing before the invisible U+FEFF (Vignesh PR 112 B1, B1b): one mark, then the typed text.
        try e.adopt(b("x" + bom + "hello\n"), expectedVersion: 0)
        #expect(e.bytes == b(bom + "xhello\n"))
        #expect(try saveAndReopen(&e) == b(bom + "xhello\n"))
        // Reopen (the window shows the mark first again) and type before it once more: still one mark.
        var r = DocumentEditor(bytes: e.bytes)
        try r.adopt(b("y" + bom + "xhello\n"), expectedVersion: 0)
        #expect(r.bytes == b(bom + "yxhello\n"))
        // Typing after the mark is the normal path.
        try r.adopt(b(bom + "yxhello!\n"), expectedVersion: r.version)
        #expect(r.bytes == b(bom + "yxhello!\n"))
        // Select All and type: the text box no longer holds the mark; the mark is kept, once.
        try r.adopt(b("bye\n"), expectedVersion: r.version)
        #expect(r.bytes == b(bom + "bye\n"))
        // Deleting only the mark changes nothing.
        #expect(try r.adopt(b("bye\n"), expectedVersion: r.version) == nil)
        #expect(try saveAndReopen(&r) == b(bom + "bye\n"))
    }

    @Test func aUserZeroWidthNoBreakSpaceOutsideTheChangeIsKept() throws {
        let bom = "\u{FEFF}"
        // The file has the mark and a U+FEFF of the user's own later in the text.
        var e = DocumentEditor(bytes: b(bom + "a" + bom + "b\n"))
        try e.adopt(b("x" + bom + "a" + bom + "b\n"), expectedVersion: 0)
        #expect(e.bytes == b(bom + "xa" + bom + "b\n"))
        // Deleting only the leading mark: the later one is the user's and stays; nothing changes.
        #expect(try e.adopt(b("xa" + bom + "b\n"), expectedVersion: e.version) == nil)
        #expect(e.bytes == b(bom + "xa" + bom + "b\n"))
    }

    @Test func adoptRefusesNulAndStaleVersionAndChangesNothing() throws {
        var e = DocumentEditor(bytes: b("abc"))
        #expect(throws: EditError.replacementContainsNul) { try e.adopt([0x61, 0x00, 0x63], expectedVersion: 0) }
        #expect(throws: EditError.staleVersion(expected: 5, actual: 0)) { try e.adopt(b("abd"), expectedVersion: 5) }
        #expect(throws: EditError.staleVersion(expected: 5, actual: 0)) { try e.adopt(b("abc"), expectedVersion: 5) }
        #expect(e.bytes == b("abc")); #expect(e.version == 0); #expect(!e.isDirty)
        #expect(try e.adopt(b("abc"), expectedVersion: 0) == nil)
    }

    @Test func adoptOnAReadOnlyDocumentIsRefused() {
        var e = DocumentEditor(bytes: [0x61, 0xFF])
        #expect(throws: EditError.readOnly(.notUTF8)) { try e.adopt(b("ab"), expectedVersion: 0) }
    }

    @Test func randomTextChangesAlwaysAdoptToTheExactTarget() throws {
        // Seeded so a failure can be repeated. Pieces mix ASCII, Tamil, emoji, CR, LF and CRLF.
        let pieces = ["a", "b", " ", "\n", "\r\n", "\r", "த", "மி", "ழ்", "🙂", "#", "`", "-"]
        var rng = SplitMix64(seed: 2212)
        var text = "start\r\nதமிழ்\n"
        var e = DocumentEditor(bytes: b(text))
        for _ in 0..<400 {
            var chars = Array(text.unicodeScalars)
            let at = chars.isEmpty ? 0 : Int(rng.next() % UInt64(chars.count + 1))
            let cut = min(chars.count - at, Int(rng.next() % 4))
            let ins = (0..<Int(rng.next() % 3)).map { _ in pieces[Int(rng.next() % UInt64(pieces.count))] }.joined()
            chars.replaceSubrange(at..<(at + cut), with: Array(ins.unicodeScalars))
            var next = String.UnicodeScalarView(); next.append(contentsOf: chars)
            text = String(next)
            try e.adopt(b(text), expectedVersion: e.version)
            #expect(e.bytes == b(text))
        }
        #expect(try saveAndReopen(&e) == b(text))
    }

    /// M1-22-F2: the full reopen check has no size limit any more (it was 2 MiB while saves ran on the main actor).
    @Test func bigDocumentsGetTheFullReopenCheck() async throws {
        try await onOwnThread {
            let line = Array("தமிழ் line\n".utf8)
            let size = 2 * 1024 * 1024
            var big = [UInt8](); big.reserveCapacity(size + 64)
            while big.count <= size { big += line }
            #expect(SaveTicket.reopensTheSame(big))
            #expect(!SaveTicket.reopensTheSame(big + [0xFF]))
            #expect(!SaveTicket.reopensTheSame([0xFF]))
            var e = DocumentEditor(bytes: big)
            try e.adopt(big + Array("end\n".utf8), expectedVersion: 0)
            let t = try e.saveTicket()
            try e.confirmSaved(t, readBack: t.bytes)
            #expect(!e.isDirty)
        }
    }
}

