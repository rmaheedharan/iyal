// covers: AC-AI-007
// covers: AC-AI-008
// covers: AC-AI-009
// covers: AC-AI-010
// covers: AC-AI-011
// AI edit proposals (NEXT-01, FR-AI-003, FR-AI-004): the strict output shape, the hunks a person reviews, selective
// accept, reject, one-step undo to the exact bytes, and refusal of bad output without any change.
import Foundation
import Testing
import MarkdownParser
@testable import AIEdits

@Suite struct EditProposalTests {
    private let doc = "# Title\n\nFirst paragraph here.\n\nSecond paragraph here.\n\nThird.\n"

    private func output(_ changes: String, summary: String = "Tidy up") -> [UInt8] {
        Array("{\"summary\":\"\(summary)\",\"changes\":[\(changes)]}".utf8)
    }

    private func change(_ op: String, _ find: String, _ text: String? = nil) -> String {
        func q(_ s: String) -> String {
            let data = try! JSONSerialization.data(withJSONObject: [s], options: [])
            let t = String(decoding: data, as: UTF8.self)
            return String(t.dropFirst().dropLast())
        }
        return "{\"op\":\"\(op)\",\"find\":\(q(find))" + (text.map { ",\"text\":\(q($0))" } ?? "") + "}"
    }

    private func proposal(_ changes: String, document: String? = nil) throws -> EditProposal {
        try EditProposal.parse(output: output(changes), document: Array((document ?? doc).utf8), baseVersion: 0)
    }

    private func refusal(_ output: [UInt8], document: String? = nil) -> ProposalError? {
        do { _ = try EditProposal.parse(output: output, document: Array((document ?? doc).utf8), baseVersion: 0); return nil }
        catch { return error as? ProposalError }
    }

    // MARK: reviewable proposal (AC-AI-007)

    @Test func aProposalIsAListOfHunksWithLineOldTextAndNewText() throws {
        let p = try proposal(change("replace", "First paragraph here.", "First paragraph, improved.") + "," + change("delete", "Third.\n"))
        #expect(p.summary == "Tidy up")
        #expect(p.hunks.map(\.id) == [0, 1])
        #expect(p.hunks[0].line == 3 && p.hunks[0].oldText == "First paragraph here." && p.hunks[0].newText == "First paragraph, improved.")
        #expect(p.hunks[1].kind == .delete && p.hunks[1].line == 7 && p.hunks[1].newText.isEmpty)
        // building a proposal changes nothing: the document is not even given to an editor
    }

    @Test func hunksAreInDocumentOrderWhateverTheOrderOfTheModel() throws {
        let p = try proposal(change("replace", "Third.", "Last.") + "," + change("replace", "# Title", "# New"))
        #expect(p.hunks.map(\.oldText) == ["# Title", "Third."])
        #expect(p.hunks.map(\.change) == [1, 0])
    }

    @Test func insertAfterAndBeforeUseTheNamedText() throws {
        let p = try proposal(change("insert_after", "# Title\n", "\nSubtitle\n") + "," + change("insert_after", "Third.", " More."))
        #expect(p.hunks[0].start == p.hunks[0].end && p.hunks[0].oldText.isEmpty)
        var e = DocumentEditor(bytes: Array(doc.utf8))
        try p.applyAll(to: &e)
        #expect(String(decoding: e.bytes, as: UTF8.self) == "# Title\n\nSubtitle\n\nFirst paragraph here.\n\nSecond paragraph here.\n\nThird. More.\n")
    }

    // MARK: reject, selective accept, undo (AC-AI-008, 009, 010)

    @Test func rejectingEverythingChangesNothingNotEvenTheVersion() throws {
        let p = try proposal(change("replace", "Third.", "Last."))
        var e = DocumentEditor(bytes: Array(doc.utf8))
        let result = try p.apply(accepting: [], to: &e)
        #expect(result == nil)
        #expect(e.bytes == Array(doc.utf8) && e.version == 0 && !e.canUndo)
    }

    @Test func acceptingSomeHunksAppliesOnlyThoseAndOneUndoRestoresTheExactBytes() throws {
        let p = try proposal(change("replace", "# Title", "# Better title") + "," + change("replace", "Second paragraph here.", "Second.") + "," + change("replace", "Third.", "Third, changed."))
        var e = DocumentEditor(bytes: Array(doc.utf8))
        try p.apply(accepting: [0, 2], to: &e)
        #expect(String(decoding: e.bytes, as: UTF8.self) == "# Better title\n\nFirst paragraph here.\n\nSecond paragraph here.\n\nThird, changed.\n")
        #expect(e.undoDepth == 1, "all accepted hunks are one undo step")
        try e.undo(expectedVersion: e.version)
        #expect(e.bytes == Array(doc.utf8))
        try e.redo(expectedVersion: e.version)
        #expect(String(decoding: e.bytes, as: UTF8.self).hasPrefix("# Better title"))
    }

    @Test func undoKeepsABomAndCrlfLineEndingsExactly() throws {
        let original: [UInt8] = [0xEF, 0xBB, 0xBF] + Array("# T\r\n\r\nOne line.\r\n".utf8)
        let p = try EditProposal.parse(output: output(change("replace", "One line.", "Two\nlines.")), document: original, baseVersion: 0)
        var e = DocumentEditor(bytes: original)
        try p.applyAll(to: &e)
        #expect(e.bytes.starts(with: [0xEF, 0xBB, 0xBF]))
        #expect(String(decoding: e.bytes, as: UTF8.self).contains("Two\r\nlines."), "new line breaks take the document's style")
        try e.undo(expectedVersion: e.version)
        #expect(e.bytes == original)
    }

    @Test func aProposalForAnOlderVersionIsRefusedAndNothingChanges() throws {
        let p = try proposal(change("replace", "Third.", "Last."))
        var e = DocumentEditor(bytes: Array(doc.utf8))
        try e.apply(ByteEdit.insert(Array("x".utf8), at: 0), expectedVersion: 0)
        let before = e.bytes
        #expect(throws: ApplyError.staleProposal(expected: 0, actual: 1)) { try p.applyAll(to: &e) }
        #expect(e.bytes == before && e.version == 1)
    }

    @Test func aHunkWhoseTextChangedMeanwhileIsRefusedAsAWhole() throws {
        let p = try proposal(change("replace", "# Title", "# A") + "," + change("replace", "Third.", "Last."))
        var e = DocumentEditor(bytes: Array(doc.utf8))
        // the same version number but other bytes, as if the model had seen another text
        let other = DocumentEditor(bytes: Array(doc.replacingOccurrences(of: "Third.", with: "Fourth.").utf8))
        e = other
        #expect(throws: ApplyError.editor(.expectationFailed)) { try p.applyAll(to: &e) }
        #expect(String(decoding: e.bytes, as: UTF8.self).contains("Fourth."), "no hunk was applied, not even the first")
        #expect(e.version == 0)
    }

    @Test func anUnknownHunkNumberIsRefused() throws {
        let p = try proposal(change("delete", "Third.\n"))
        var e = DocumentEditor(bytes: Array(doc.utf8))
        #expect(throws: ApplyError.unknownHunk(5)) { try p.apply(accepting: [0, 5], to: &e) }
        #expect(e.bytes == Array(doc.utf8))
    }

    // MARK: bad output (AC-AI-011)

    @Test func outputThatIsNotTheShapeIsRefused() {
        #expect(refusal(Array("not json".utf8)) == .notJSON)
        #expect(refusal(Array("[]".utf8)) == .wrongShape("The answer is not an object."))
        #expect(refusal(Array("{\"summary\":\"x\"}".utf8)) == .wrongShape("The changes are missing or not a list."))
        #expect(refusal(Array("{\"changes\":[]}".utf8)) == .wrongShape("The summary is missing or not text."))
        #expect(refusal(output("")) == .noChanges)
        #expect(refusal(Array("{\"summary\":\"x\",\"changes\":[],\"run\":\"rm -rf\"}".utf8)) == .wrongShape("The answer has a key that is not allowed."))
        #expect(refusal(Array("{\"summary\":5,\"changes\":[]}".utf8)) == .wrongShape("The summary is missing or not text."))
    }

    @Test func aBadChangeRefusesTheWholeProposal() {
        #expect(refusal(output(change("replace", "Third.", "x") + "," + change("rewrite", "# Title", "y"))) == .badOperation(change: 1))
        #expect(refusal(output("{\"op\":\"replace\",\"find\":\"Third.\"}")) == .missingText(change: 0))
        #expect(refusal(output("{\"op\":\"delete\",\"find\":\"Third.\",\"text\":\"x\"}")) == .unexpectedText(change: 0))
        #expect(refusal(output(change("replace", "", "x"))) == .emptyFind(change: 0))
        #expect(refusal(output("{\"op\":\"replace\",\"find\":\"Third.\",\"text\":\"x\",\"path\":\"/etc\"}")) == .wrongShape("A change has a key that is not allowed."))
        #expect(refusal(output("{\"op\":\"replace\",\"find\":\"Third.\",\"text\":7}")) == .wrongShape("The new text of a change is not text."))
        #expect(refusal(output(change("replace", "Third.", "a\u{0}b"))) == .containsNul(change: 0))
    }

    @Test func textThatIsMissingOrThereTwiceIsRefused() {
        #expect(refusal(output(change("replace", "Not in the document", "x"))) == .notFound(change: 0))
        #expect(refusal(output(change("replace", "paragraph", "x"))) == .ambiguous(change: 0))
    }

    @Test func changesThatTouchTheSameBytesAreRefused() {
        #expect(refusal(output(change("replace", "First paragraph here.", "a") + "," + change("replace", "First paragraph", "b"))) == .overlap(change: 0, other: 1))
        #expect(refusal(output(change("insert_before", "Third.", "a") + "," + change("replace", "Third.", "b"))) != nil)
    }

    @Test func tooManyChangesOrTooMuchTextAreRefused() {
        let many = (0..<201).map { _ in change("delete", "Third.") }.joined(separator: ",")
        #expect(refusal(output(many)) == .tooManyChanges)
        #expect(refusal(output(change("replace", "Third.", String(repeating: "x", count: 100_001)))) == .limitExceeded(change: 0))
        #expect(refusal(Array(repeating: 0x20, count: EditProposal.maxOutputBytes + 1)) == .outputTooLarge)
    }

    @Test func aHostileDocumentAndFindTextStayFast() {
        let hay = String(repeating: "a", count: 4_000_000) + "b"
        let find = String(repeating: "a", count: 15_000) + "c"
        let start = Date()
        #expect(refusal(output(change("replace", find, "x")), document: hay) == .notFound(change: 0))
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// The editor's locality check counts a block that the change touches at its edge as changed. So a text put right
    /// in front of a block is refused (fail closed) and the model must name more context (replace the block instead).
    @Test func aTextPutRightBeforeABlockIsRefusedButOtherReplacementsWork() throws {
        var e = DocumentEditor(bytes: Array(doc.utf8))
        let before = try proposal(change("insert_before", "Third.", "Before third. "))
        #expect(throws: ApplyError.editor(.structureChanged)) { try before.applyAll(to: &e) }
        #expect(e.bytes == Array(doc.utf8))
        let replace = try proposal(change("replace", "Third.", "Before the end."))
        try replace.applyAll(to: &e)
        #expect(String(decoding: e.bytes, as: UTF8.self).hasSuffix("Before the end.\n"))
    }

    @Test func theEditorCanRefuseAChangeThatBreaksTheStructureAroundIt() throws {
        let md = "Intro\n\n```\ncode\n```\n\nAfter\n"
        let p = try EditProposal.parse(output: output(change("replace", "```\ncode\n```", "```\ncode")), document: Array(md.utf8), baseVersion: 0)
        var e = DocumentEditor(bytes: Array(md.utf8))
        #expect(throws: ApplyError.editor(.structureChanged)) { try p.applyAll(to: &e) }
        #expect(e.bytes == Array(md.utf8) && e.version == 0)
    }

    @Test func tamilTextAndEmojiAreFoundAndReplacedByBytes() throws {
        let md = "# தலைப்பு\n\nஇது ஒரு வரி 😀.\n"
        let p = try EditProposal.parse(output: output(change("replace", "இது ஒரு வரி", "இது மாற்றம்")), document: Array(md.utf8), baseVersion: 0)
        var e = DocumentEditor(bytes: Array(md.utf8))
        try p.applyAll(to: &e)
        #expect(String(decoding: e.bytes, as: UTF8.self) == "# தலைப்பு\n\nஇது மாற்றம் 😀.\n")
    }
}
