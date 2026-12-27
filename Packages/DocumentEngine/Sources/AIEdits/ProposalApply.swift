// NEXT-01: applying the hunks a person accepted (AC-AI-008 reject, AC-AI-009 selective accept, AC-AI-010 undo).
// The accepted hunks go to `DocumentEditor` as one transaction, so one Undo takes all of them back and restores the
// exact bytes (also a byte order mark and the line ending style). Each edit carries the bytes it expects to find, and
// the editor is told to refuse an edit that changes how other blocks are read (`requireLocalized`). Any refusal
// changes nothing, not even the version.
import Foundation
import MarkdownParser

public enum ApplyError: Error, Equatable, Sendable {
    /// The document changed since the proposal was made. The proposal is not moved to the new text.
    case staleProposal(expected: Int, actual: Int)
    case unknownHunk(Int)
    /// The bytes are not the ones the proposal was made for (checked by length and checksum, also when the version is the same).
    case documentChanged
    case editor(EditError)
}

extension EditProposal {
    /// Applies the hunks with these ids. An empty set is a rejection: nothing is changed and `nil` is returned.
    @discardableResult
    public func apply(accepting ids: Set<Int>, to editor: inout DocumentEditor, requireLocalized: Bool = true) throws -> EditResult? {
        for id in ids where !hunks.indices.contains(id) { throw ApplyError.unknownHunk(id) }
        guard !ids.isEmpty else { return nil }
        guard editor.version == baseVersion else { throw ApplyError.staleProposal(expected: baseVersion, actual: editor.version) }
        guard editor.bytes.count == baseLength, EditProposal.checksum(editor.bytes) == baseChecksum else { throw ApplyError.documentChanged }
        // From the end to the start, so the offsets of the hunks before it stay right (each edit is in the
        // coordinates after the one before it).
        let edits = hunks.filter { ids.contains($0.id) }.sorted { $0.start > $1.start }.map {
            ByteEdit(start: $0.start, end: $0.end, replacement: $0.replacement, expectedBytes: $0.expected)
        }
        do {
            return try editor.apply(edits, expectedVersion: baseVersion, options: EditOptions(requireLocalized: requireLocalized))
        } catch let error as EditError {
            throw ApplyError.editor(error)
        }
    }

    /// Applies every hunk (the person chose Accept All).
    @discardableResult
    public func applyAll(to editor: inout DocumentEditor, requireLocalized: Bool = true) throws -> EditResult? {
        try apply(accepting: Set(hunks.indices), to: &editor, requireLocalized: requireLocalized)
    }
}
