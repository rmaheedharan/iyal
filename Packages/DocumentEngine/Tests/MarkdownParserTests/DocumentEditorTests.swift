// covers: AC-DOC-005 (undo and redo restore the exact bytes)
// covers: AC-DOC-008 (localized edits keep unrelated source)
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct DocumentEditorTests {
    func b(_ s: String) -> [UInt8] { Array(s.utf8) }
    func s(_ x: [UInt8]) -> String { String(decoding: x, as: UTF8.self) }

    static let unknownMix = "---\ntitle: x\n---\n\n# Head\n\n:::note\nunknown {#id .c}\n:::\n\nA paragraph.\n\n$$ x^2 $$\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n<div>\nraw\n</div>\n"

    @Test func insertDeleteReplaceChangeOnlyTheirRange() throws {
        var e = DocumentEditor(bytes: b("hello world\n"))
        try e.apply(.insert(b(","), at: 5), expectedVersion: 0)
        #expect(s(e.bytes) == "hello, world\n")
        try e.apply(.replace(7..<12, with: b("தமிழ்")), expectedVersion: 1)
        #expect(s(e.bytes) == "hello, தமிழ்\n")
        try e.apply(.delete(0..<7, expecting: b("hello, ")), expectedVersion: 2)
        #expect(s(e.bytes) == "தமிழ்\n")
        #expect(e.version == 3); #expect(e.isDirty)
    }

    @Test func resultListsTheChangedRanges() throws {
        var e = DocumentEditor(bytes: b("abcdef"))
        let r = try e.apply([.replace(1..<3, with: b("XYZ")), .delete(0..<1)], expectedVersion: 0)
        #expect(s(e.bytes) == "XYZdef")
        #expect(r.replacements == [Replacement(start: 1, oldLength: 2, newLength: 3), Replacement(start: 0, oldLength: 1, newLength: 0)])
        #expect(r.cause == .edit); #expect(r.version == 1); #expect(r.canUndo); #expect(!r.canRedo)
    }

    @Test func undoAndRedoRestoreTheExactBytes() throws {
        let original = b(Self.unknownMix)
        var e = DocumentEditor(bytes: original)
        var seen = [original]
        let edits: [ByteEdit] = [.insert(b("New "), at: 0x2A), .delete(0..<4), .replace(10..<12, with: b("##")), .insert(b("\n\n"), at: original.count)]
        for ed in edits { try e.apply(ed, expectedVersion: e.version); seen.append(e.bytes) }
        #expect(e.undoDepth == 4)
        for expected in seen.dropLast().reversed() {
            let r = try e.undo(expectedVersion: e.version)
            #expect(e.bytes == expected); #expect(r.cause == .undo)
        }
        #expect(e.bytes == original); #expect(!e.isDirty); #expect(!e.canUndo); #expect(e.redoDepth == 4)
        for expected in seen.dropFirst() {
            try e.redo(expectedVersion: e.version)
            #expect(e.bytes == expected)
        }
        #expect(!e.canRedo)
    }

    @Test func aTransactionIsOneUndoStep() throws {
        var e = DocumentEditor(bytes: b("abc\ndef\n"))
        try e.apply([.insert(b("1"), at: 0), .insert(b("2"), at: 5), .delete(2..<3)], expectedVersion: 0)
        #expect(e.undoDepth == 1)
        try e.undo(expectedVersion: e.version)
        #expect(s(e.bytes) == "abc\ndef\n")
    }

    @Test func aNewEditClearsRedo() throws {
        var e = DocumentEditor(bytes: b("ab"))
        try e.apply(.insert(b("x"), at: 1), expectedVersion: 0)
        try e.undo(expectedVersion: 1)
        #expect(e.canRedo)
        try e.apply(.insert(b("y"), at: 0), expectedVersion: 2)
        #expect(!e.canRedo)
        #expect(throws: EditError.nothingToRedo) { try e.redo(expectedVersion: e.version) }
        var f = DocumentEditor(bytes: b("q"))
        #expect(throws: EditError.nothingToUndo) { try f.undo(expectedVersion: 0) }
    }

    @Test func staleVersionIsRefusedAndNothingChanges() throws {
        var e = DocumentEditor(bytes: b("abc"))
        try e.apply(.insert(b("x"), at: 0), expectedVersion: 0)
        let before = e.bytes
        #expect(throws: EditError.staleVersion(expected: 0, actual: 1)) { try e.apply(.insert(b("y"), at: 0), expectedVersion: 0) }
        #expect(throws: EditError.staleVersion(expected: 5, actual: 1)) { try e.undo(expectedVersion: 5) }
        #expect(e.bytes == before); #expect(e.version == 1); #expect(e.undoDepth == 1)
    }

    @Test func badRangesAndBytesAreRefused() throws {
        var e = DocumentEditor(bytes: b("aé\r\nb"))   // a, é (2 bytes), CR LF, b
        func refuse(_ ed: ByteEdit, _ err: EditError, line: UInt = #line) {
            let before = e.bytes
            #expect(throws: err) { try e.apply(ed, expectedVersion: 0) }
            #expect(e.bytes == before); #expect(e.version == 0); #expect(!e.canUndo)
        }
        refuse(.insert(b("x"), at: 99), .rangeOutOfBounds)
        refuse(ByteEdit(start: 3, end: 2, replacement: []), .rangeOutOfBounds)
        refuse(.insert(b("x"), at: -1), .rangeOutOfBounds)
        refuse(.insert(b("x"), at: 2), .notCharacterBoundary)   // inside é
        refuse(.insert(b("x"), at: 4), .splitsLineBreak)        // between CR and LF
        refuse(.delete(1..<4), .splitsLineBreak)
        refuse(.insert([0x61, 0x00], at: 0), .replacementContainsNul)
        refuse(.insert([0xE9], at: 0), .invalidUTF8Replacement)
        refuse(.insert([0xF0, 0x9F], at: 0), .invalidUTF8Replacement)
        refuse(ByteEdit(start: 0, end: 1, replacement: b("z"), expectedBytes: b("q")), .expectationFailed)
    }

    @Test func aFailedEditInATransactionChangesNothing() throws {
        var e = DocumentEditor(bytes: b("abc"))
        #expect(throws: EditError.rangeOutOfBounds) {
            try e.apply([.insert(b("1"), at: 0), .insert(b("2"), at: 50)], expectedVersion: 0)
        }
        #expect(s(e.bytes) == "abc"); #expect(e.version == 0); #expect(!e.canUndo)
    }

    @Test func aNoOpEditKeepsTheVersionAndHistory() throws {
        var e = DocumentEditor(bytes: b("abc"))
        let r = try e.apply(.replace(1..<1, with: []), expectedVersion: 0)
        #expect(r.replacements.isEmpty); #expect(e.version == 0); #expect(!e.canUndo); #expect(!e.isDirty)
    }

    @Test func readOnlyDocumentsRefuseEveryEdit() throws {
        var e = DocumentEditor(bytes: [0x63, 0xE9, 0x0A])   // not UTF-8
        #expect(throws: EditError.readOnly(.notUTF8)) { try e.apply(.insert(b("x"), at: 0), expectedVersion: 0) }
        #expect(throws: EditError.readOnly(.notUTF8)) { try e.undo(expectedVersion: 0) }
        #expect(e.bytes == [0x63, 0xE9, 0x0A])
    }

    @Test func theByteOrderMarkIsProtected() throws {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        var e = DocumentEditor(bytes: bom + b("hi\n"))
        #expect(e.hasBOM)
        #expect(throws: EditError.touchesByteOrderMark) { try e.apply(.insert(b("x"), at: 0), expectedVersion: 0) }
        #expect(throws: EditError.touchesByteOrderMark) { try e.apply(.delete(0..<4), expectedVersion: 0) }
        try e.apply(.insert(b("x"), at: 3), expectedVersion: 0)
        #expect(Array(e.bytes.prefix(3)) == bom); #expect(s(Array(e.bytes.dropFirst(3))) == "xhi\n")
    }

    @Test func aByteOrderMarkMadeByAnEditIsProtectedToo() throws {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        var e = DocumentEditor(bytes: b("a\n"))
        #expect(!e.hasBOM)
        try e.apply(.insert(bom, at: 0), expectedVersion: 0)
        #expect(e.hasBOM)
        #expect(throws: EditError.touchesByteOrderMark) { try e.apply(.insert(b("x"), at: 0), expectedVersion: 1) }
        try e.undo(expectedVersion: 1)
        #expect(!e.hasBOM)
        try e.apply(.insert(b("x"), at: 0), expectedVersion: 2)          // no mark now, so this is fine
        try e.undo(expectedVersion: 3); try e.redo(expectedVersion: 4)
        // a mark made inside one transaction protects the later steps of the same transaction
        var t = DocumentEditor(bytes: b("a\n"))
        #expect(throws: EditError.touchesByteOrderMark) {
            try t.apply([.insert(bom, at: 0), .insert(b("x"), at: 0)], expectedVersion: 0)
        }
        #expect(t.bytes == b("a\n"))
    }

    @Test func replacingBytesWithTheSameBytesIsANoOp() throws {
        var e = DocumentEditor(bytes: b("abc"))
        let r = try e.apply(.replace(0..<3, with: b("abc")), expectedVersion: 0)
        #expect(r.replacements.isEmpty); #expect(e.version == 0); #expect(!e.canUndo)
    }

    @Test func insertedLineBreaksTakeTheDocumentStyle() throws {
        var crlf = DocumentEditor(bytes: b("a\r\nb\r\n"))
        try crlf.apply(.insert(b("x\ny\rz\r\n"), at: 1), expectedVersion: 0)
        #expect(s(crlf.bytes) == "ax\r\ny\r\nz\r\n\r\nb\r\n")
        var lf = DocumentEditor(bytes: b("a\nb\n"))
        try lf.apply(.insert(b("x\r\ny\rz"), at: 1), expectedVersion: 0)
        #expect(s(lf.bytes) == "ax\ny\nz\nb\n")
        var cr = DocumentEditor(bytes: b("a\rb\r"))
        try cr.apply(.insert(b("x\ny"), at: 1), expectedVersion: 0)
        #expect(s(cr.bytes) == "ax\ry\rb\r")
        var none = DocumentEditor(bytes: b("abc"))
        try none.apply(.insert(b("\r\n"), at: 3), expectedVersion: 0)
        #expect(s(none.bytes) == "abc\n")
        var mixed = DocumentEditor(bytes: b("a\nb\r\nc"))
        try mixed.apply(.insert(b("\r"), at: 0), expectedVersion: 0)
        #expect(mixed.bytes.first == 0x0D)
        // opt out
        var raw = DocumentEditor(bytes: b("a\n"))
        try raw.apply(.insert(b("\r\n"), at: 0), expectedVersion: 0, options: EditOptions(normalizeLineBreaks: false))
        #expect(s(raw.bytes) == "\r\na\n")
        // undo gives back the exact old bytes
        try crlf.undo(expectedVersion: crlf.version)
        #expect(s(crlf.bytes) == "a\r\nb\r\n")
    }

    @Test func editingOneBlockKeepsUnrelatedSourceByteForByte() throws {
        let src = b(Self.unknownMix)
        let before = SourceModel(bytes: src)
        let heading = try #require(before.tiles.first { $0.kind == "atxHeading" })
        var e = DocumentEditor(model: before)
        // change "Head" to "Headline" inside the heading line
        try e.apply(.insert(b("line"), at: heading.start + 6), expectedVersion: 0, options: EditOptions(requireLocalized: true))
        #expect(s(Array(e.bytes[heading.start..<(heading.end + 4)])) == "# Headline\n")
        let after = e.snapshot()
        // every other tile is the same bytes, shifted by 4 after the heading
        #expect(after.tiles.count == before.tiles.count)
        for (a, c) in zip(before.tiles, after.tiles) where a.start != heading.start {
            let shift = a.start > heading.start ? 4 : 0
            #expect(Array(src[a.start..<a.end]) == Array(e.bytes[(c.start)..<(c.end)]), "tile \(a.kind) changed")
            #expect(c.start == a.start + shift)
        }
        try e.undo(expectedVersion: e.version)
        #expect(e.bytes == src)
    }

    @Test func aSourceEditMayChangeTheStructureButARequiredLocalEditMayNot() throws {
        let src = b("para one\n\nlast `x` line\n\n# Next\n\ntext\n")
        // Typing an opening fence changes how everything below is read. That is a legitimate source edit...
        var plain = DocumentEditor(bytes: src)
        try plain.apply(.insert(b("```\n"), at: 0), expectedVersion: 0)
        #expect(plain.snapshot().tiles.first?.kind == "fencedCode")
        // ...but a typed block edit that asks for a local change is refused, and nothing is applied.
        var local = DocumentEditor(bytes: src)
        #expect(throws: EditError.structureChanged) {
            try local.apply(.insert(b("```\n"), at: 0), expectedVersion: 0, options: EditOptions(requireLocalized: true))
        }
        #expect(local.bytes == src); #expect(local.version == 0); #expect(!local.canUndo)
        // A plain word change in the first paragraph is local.
        try local.apply(.replace(5..<8, with: b("two")), expectedVersion: 0, options: EditOptions(requireLocalized: true))
        #expect(s(local.bytes).hasPrefix("para two\n"))
    }

    @Test func aSetextUnderlineAfterAParagraphIsNotLocal() throws {
        // "text" followed by a blank line: replacing the blank line by "===" turns the paragraph into a heading.
        var e = DocumentEditor(bytes: b("title\n\nbody\n"))
        #expect(throws: EditError.structureChanged) {
            try e.apply(.replace(6..<7, with: b("===\n")), expectedVersion: 0, options: EditOptions(requireLocalized: true))
        }
    }

    @Test func saveIsNotABarrierAndDirtyFollowsTheSavedStep() throws {
        var e = DocumentEditor(bytes: b("abc"))
        try e.apply(.insert(b("x"), at: 3), expectedVersion: 0)
        #expect(e.isDirty)
        e.markSaved()
        #expect(!e.isDirty); #expect(e.canUndo)
        try e.undo(expectedVersion: 1)
        #expect(e.isDirty)                    // differs from what is on disk
        try e.redo(expectedVersion: 2)
        #expect(!e.isDirty)                   // back to the saved bytes
    }

    @Test func aMismatchPartWayThroughAnUndoIsRolledBack() throws {
        var e = DocumentEditor(bytes: b("abc"))
        try e.apply([.insert(b("1"), at: 0), .insert(b("2"), at: 3)], expectedVersion: 0)   // "1ab2c"... two ops, one step
        let before = e.bytes
        let version = e.version
        // Undo replays the ops newest first. Break the older op so the second replay step does not match.
        e.undoStack[e.undoStack.count - 1].ops[0].inserted = b("X")
        #expect(throws: EditError.historyCorrupt) { try e.undo(expectedVersion: version) }
        #expect(e.bytes == before, "the first replay step must be put back")
        #expect(e.version == version)
        #expect(!e.canUndo); #expect(!e.canRedo)       // fails closed: the history is dropped
        #expect(e.isDirty)
        // the same for redo
        var r = DocumentEditor(bytes: b("abc"))
        try r.apply([.insert(b("1"), at: 0), .insert(b("2"), at: 3)], expectedVersion: 0)
        try r.undo(expectedVersion: 1)
        let afterUndo = r.bytes
        r.redoStack[r.redoStack.count - 1].ops[1].removed = b("Y")
        #expect(throws: EditError.historyCorrupt) { try r.redo(expectedVersion: 2) }
        #expect(r.bytes == afterUndo)
        #expect(!r.canRedo)
    }

    @Test func dirtyFollowsTheSavedStepNotTheBytes() throws {
        var e = DocumentEditor(bytes: b("abc"))
        try e.apply(.insert(b("1"), at: 0), expectedVersion: 0)
        try e.apply(.insert(b("2"), at: 0), expectedVersion: 1)
        e.markSaved()                                           // saved at depth 2
        try e.undo(expectedVersion: 2)                          // depth 1
        try e.apply(.insert(b("3"), at: 0), expectedVersion: 3) // depth 2 again, but other bytes
        #expect(e.isDirty)
        try e.undo(expectedVersion: 4); try e.undo(expectedVersion: 5)
        #expect(e.isDirty)                                      // the saved state is gone for good
        e.markSaved()
        try e.redo(expectedVersion: 6)
        #expect(e.isDirty)
        try e.undo(expectedVersion: 7)
        #expect(!e.isDirty)
    }

    @Test func trimmedHistoryKeepsTheDirtyFlagHonest() throws {
        var e = DocumentEditor(bytes: b(""))
        try e.apply(.insert(b("a"), at: 0), expectedVersion: 0)
        e.markSaved()
        for i in 1..<(DocumentEditor.maxUndoSteps + 5) { try e.apply(.insert(b("a"), at: i), expectedVersion: e.version) }
        while e.canUndo { try e.undo(expectedVersion: e.version) }
        #expect(e.isDirty)       // the saved state fell off the history; it is never reported clean
    }

    @Test func reloadIsABarrierAndTheVersionKeepsGrowing() throws {
        var e = DocumentEditor(bytes: b("abc\n"))
        try e.apply(.insert(b("x"), at: 0), expectedVersion: 0)
        try e.undo(expectedVersion: 1)
        let v = e.version
        let r = e.reset(model: SourceModel(bytes: b("new\r\ntext\r\n")))
        #expect(r.cause == .reset); #expect(e.version == v + 1); #expect(e.version > r.version - 1)
        #expect(!e.canUndo); #expect(!e.canRedo); #expect(!e.isDirty)
        #expect(e.lineEnding == .crlf)
        #expect(throws: EditError.nothingToUndo) { try e.undo(expectedVersion: e.version) }
        #expect(throws: EditError.staleVersion(expected: v, actual: v + 1)) { try e.apply(.insert(b("q"), at: 0), expectedVersion: v) }
        try e.apply(.insert(b("\n"), at: 0), expectedVersion: e.version)
        #expect(s(e.bytes) == "\r\nnew\r\ntext\r\n")
        // reload into an unreadable file makes the editor read only
        e.reset(model: SourceModel(bytes: [0xFF, 0xFE]))
        #expect(throws: EditError.readOnly(.notUTF8)) { try e.apply(.insert(b("q"), at: 0), expectedVersion: e.version) }
    }

    @Test func historyIsBounded() async throws {
        try await onOwnThread {
            var e = DocumentEditor(bytes: b(""))
            for i in 0..<(DocumentEditor.maxUndoSteps + 50) { try e.apply(.insert(b("a"), at: i), expectedVersion: e.version) }
            #expect(e.undoDepth == DocumentEditor.maxUndoSteps)
            var big = DocumentEditor(bytes: [])
            let chunk = [UInt8](repeating: 0x61, count: 8 * 1024 * 1024)
            for _ in 0..<6 { try big.apply(.insert(chunk, at: big.bytes.count), expectedVersion: big.version) }
            #expect(big.undoDepth <= 4)           // 32 MiB budget, 8 MiB per step
            #expect(big.canUndo)
            try big.undo(expectedVersion: big.version)
            #expect(big.bytes.count == 5 * chunk.count)
        }
    }

    @Test func randomEditsAndFullUndoRestoreTheOriginal() throws {
        let words = ["a", "க", "\n", " ", "# ", "```\n", "é", "\r\n", "> ", "- "]
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func next() -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) }
        for lineEndingSample in ["", "x\n", "x\r\ny\r\n", Self.unknownMix] {
            let original = b(lineEndingSample)
            var e = DocumentEditor(bytes: original)
            var applied = 0
            for _ in 0..<200 {
                let n = e.bytes.count
                let a = n == 0 ? 0 : next() % (n + 1)
                let c = min(n, a + next() % 4)
                let ins = b(words[next() % words.count])
                do { try e.apply(.replace(a..<c, with: ins), expectedVersion: e.version); applied += 1 }
                catch let err as EditError {
                    #expect([.notCharacterBoundary, .splitsLineBreak].contains(err), "unexpected \(err)")
                }
                #expect(String(validating: e.bytes, as: UTF8.self) != nil, "bytes stopped being UTF-8")
            }
            let finalBytes = e.bytes
            while e.canUndo { try e.undo(expectedVersion: e.version) }
            #expect(e.bytes == original)
            while e.canRedo { try e.redo(expectedVersion: e.version) }
            #expect(e.bytes == finalBytes)
            #expect(applied > 0)
        }
    }
}
