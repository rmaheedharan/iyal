// M1-22 (engine part): save and reopen through the engine (AC-DOC-006, AC-WORK-013, FR-EXP-001).
//
// The engine decides what bytes a save writes, and it only calls a document clean after the bytes on disk are
// proven to be the bytes it handed out. The app does the writing itself (`SafeSave` in the app: staging outside
// the workspace, flush, coordinated swap). The steps are:
//   1. `saveTicket()` gives the bytes and the version they belong to. A read-only document (not UTF-8, or a
//      tiling that did not cover every byte) gives no ticket: IYAL never writes over such a file.
//   2. The app writes `ticket.bytes` and reads the file back.
//   3. `SaveTicket.verified(readBack:)` checks that the read-back bytes equal the ticket bytes and that the bytes
//      on disk open to the same bytes again (the "reopen gives the same bytes" rule, for every size). It needs
//      only the ticket, so the app runs it off the main actor, together with the write (M1-22-F2).
//   4. `recordSaved(_:)` takes that proof (a `VerifiedSave` can be made in no other way) and records the save in
//      the live editor (`markSaved`). If the version moved on while the save ran (the user kept typing), the editor
//      stays dirty, and undo back to the written state does not make it clean (it cannot be proven the same).
// `confirmSaved(_:readBack:)` does steps 3 and 4 in one call, for a caller that owns the editor all along.
//
// Bridge for the plain text box (until M1-21): the window holds `String` text today. `adopt(_:expectedVersion:)`
// turns the whole new text into one typed `ByteEdit` (the smallest range that differs, moved out to character
// and CRLF boundaries), so every save already goes through the engine rules (no NUL, valid UTF-8, the byte order
// mark is kept, read-only refused). M1-21 replaces the bridge with one typed edit per keystroke and calls
// the same `saveTicket` and `confirmSaved`.

import Foundation

/// Why the engine did not let a save go ahead, or did not count it as saved.
public enum SaveError: Error, Sendable, Equatable {
    /// The document is read only (ADR-007): nothing may be written over it.
    case readOnly(ReadOnlyReason)
    /// The bytes read back after the write are not the bytes that were written. The editor stays dirty.
    case readBackMismatch
    /// The written bytes do not open to the same bytes again. The editor stays dirty.
    case reopenMismatch
    /// The ticket belongs to an older reload of the document (a reload is a barrier). Nothing is recorded.
    case staleTicket
}

/// The bytes one save writes, and the editor state they belong to.
public struct SaveTicket: Sendable, Equatable {
    public let bytes: [UInt8]
    public let version: Int
    /// The reload count when the ticket was made (a reload is a barrier; an older ticket is stale).
    let epoch: Int
}

/// Proof that the disk held exactly the bytes of `ticket` after the write and that they reopen to the same bytes.
/// Only `SaveTicket.verified(readBack:)` makes one.
public struct VerifiedSave: Sendable, Equatable {
    public let ticket: SaveTicket
    fileprivate init(ticket: SaveTicket) { self.ticket = ticket }
}

extension SaveTicket {
    /// Step 3: checks the bytes read back after the write. It needs no editor, so it can run on any thread. For a
    /// very big file the full reopen check takes seconds: never call it on the main actor.
    public func verified(readBack: [UInt8]) throws -> VerifiedSave {
        guard readBack == bytes else { throw SaveError.readBackMismatch }
        guard Self.reopensTheSame(readBack) else { throw SaveError.reopenMismatch }
        return VerifiedSave(ticket: self)
    }

    /// Opens the bytes as a fresh source model (tiling, serialize, editability), as opening the file would.
    static func reopensTheSame(_ bytes: [UInt8]) -> Bool {
        let reopened = SourceModel(bytes: bytes)
        return reopened.editability == .editable && reopened.serialize() == bytes
    }
}

extension DocumentEditor {
    /// Step 1: the bytes to write. Refuses a read-only document.
    public func saveTicket() throws -> SaveTicket {
        if case .readOnly(let why) = editability { throw SaveError.readOnly(why) }
        return SaveTicket(bytes: bytes, version: version, epoch: resetEpoch)
    }

    /// False when the document was reloaded since the ticket was made (a reload is a barrier).
    public func accepts(_ ticket: SaveTicket) -> Bool { ticket.epoch == resetEpoch }

    /// Step 4: records a save that `SaveTicket.verified(readBack:)` has proven.
    /// When the editor moved on since the ticket (more edits), the save is not recorded as the clean state; going
    /// back to it never makes the document clean (the engine cannot prove it is the same state), and the newer
    /// edits stay dirty.
    public mutating func recordSaved(_ save: VerifiedSave) throws {
        guard accepts(save.ticket) else { throw SaveError.staleTicket }
        if save.ticket.version == version {
            markSaved()
        } else {
            // The editor moved on while the save ran. The written state may no longer be reachable by undo (the
            // user may have undone below it and typed something new), so do not guess: stay dirty for good.
            markSavedStateUnreachable()
        }
    }

    /// Steps 3 and 4 together: records the save only when the disk holds exactly the ticket bytes and they reopen
    /// the same.
    public mutating func confirmSaved(_ ticket: SaveTicket, readBack: [UInt8]) throws {
        guard accepts(ticket) else { throw SaveError.staleTicket }
        try recordSaved(ticket.verified(readBack: readBack))
    }

    // MARK: - Bridge for the plain text box (until M1-21)

    static let bom: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// The window shows the file's byte order mark as an invisible U+FEFF at the start of the text. When `old`
    /// starts with the mark and `target` does not, the user typed before it, or replaced it:
    ///   - the U+FEFF the user moved is the first one in `target` that lies in the changed region (at or before the
    ///     end of what differs from `old`); it is the file's mark, so it is taken out of the text;
    ///   - when the changed region holds none (Select All and type, or the mark alone deleted), nothing is taken out;
    /// and then the mark is put back first. So "x" typed before the mark saves as mark + "x...", with exactly one
    /// mark, and a U+FEFF elsewhere in the text (in the unchanged part) is left as the user's own character.
    static func keepingByteOrderMark(of old: [UInt8], in target: [UInt8]) -> [UInt8] {
        guard startsWithBOM(old), !startsWithBOM(target) else { return target }
        let limit = min(old.count, target.count)
        var s = 0
        while s < limit, old[old.count - 1 - s] == target[target.count - 1 - s] { s += 1 }
        let changedEnd = target.count - s
        var rest = target
        var i = 0
        while i + 3 <= target.count, i <= changedEnd {
            if target[i] == 0xEF, target[i + 1] == 0xBB, target[i + 2] == 0xBF {
                rest.removeSubrange(i..<(i + 3))
                break
            }
            i += 1
        }
        return bom + rest
    }

    /// The one typed edit that turns `old` into `new`, or nil when they are equal. The range is the smallest one
    /// that differs, widened so that both ends are on UTF-8 character boundaries in `old` and in `new` and do not
    /// split a CRLF pair in `old`. The edit carries `expectedBytes`, so it applies only to the bytes it was made for.
    public static func bridgingEdit(from old: [UInt8], to new: [UInt8]) -> ByteEdit? {
        if old == new { return nil }
        let limit = min(old.count, new.count)
        var p = 0
        while p < limit, old[p] == new[p] { p += 1 }
        var s = 0
        while s < limit - p, old[old.count - 1 - s] == new[new.count - 1 - s] { s += 1 }
        func isContinuation(_ a: [UInt8], _ i: Int) -> Bool { i < a.count && (a[i] & 0xC0) == 0x80 }
        // Start: move left until it is a boundary in both arrays and is not inside a CRLF pair of `old`.
        while p > 0 {
            if isContinuation(old, p) || isContinuation(new, p) { p -= 1; continue }
            if p < old.count, old[p - 1] == 0x0D, old[p] == 0x0A { p -= 1; continue }
            break
        }
        // End: the common suffix shrinks until its first byte starts a character and does not split a CRLF pair.
        while s > 0 {
            let oe = old.count - s, ne = new.count - s
            if isContinuation(old, oe) || isContinuation(new, ne) { s -= 1; continue }
            if oe > 0, old[oe - 1] == 0x0D, old[oe] == 0x0A { s -= 1; continue }
            break
        }
        let oldEnd = old.count - s, newEnd = new.count - s
        return ByteEdit(start: p, end: oldEnd, replacement: Array(new[p..<newEnd]), expectedBytes: Array(old[p..<oldEnd]))
    }

    /// Makes the editor hold `target` through one typed edit (one undo step), with the line breaks kept exactly
    /// as given (the text box already holds the bytes the user sees). Returns nil when nothing changes. All or
    /// nothing: on an error (read only, NUL, stale version) the editor is unchanged.
    ///
    ///
    /// Byte order mark (Vignesh PR 112 B1, B1b): when the document starts with one, the mark stays first and is
    /// never copied into the text. See `keepingByteOrderMark(of:in:)`.
    @discardableResult
    public mutating func adopt(_ target: [UInt8], expectedVersion: Int) throws -> EditResult? {
        let target = Self.keepingByteOrderMark(of: bytes, in: target)
        guard let edit = Self.bridgingEdit(from: bytes, to: target) else {
            guard expectedVersion == version else { throw EditError.staleVersion(expected: expectedVersion, actual: version) }
            return nil
        }
        return try apply(edit, expectedVersion: expectedVersion, options: EditOptions(normalizeLineBreaks: false))
    }
}
