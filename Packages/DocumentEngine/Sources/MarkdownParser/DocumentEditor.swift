// M1-20: typed edit operations with preconditions, and the byte-exact undo history that DocumentEngine owns
// (ADR-007, LEAD-002; FR-DOC-002; AC-DOC-005 undo and redo, AC-DOC-008 localized edits).
//
// `DocumentEditor` is a value type. It holds the current bytes, a version counter, the undo and redo stacks and
// the bytes that were last saved. It never decodes the document to `String`. Every edit is a typed `ByteEdit`
// that names a byte range, the replacement bytes and (optionally) the bytes the caller expects to find there.
// Edits only change the bytes inside their range, so everything outside it (unknown constructs, a byte order
// mark, line endings elsewhere) stays byte for byte the same. Undo and redo store only the removed and inserted
// bytes of each edit, so they restore the exact earlier bytes.
//
// Rules that make an edit safe (a failed edit changes nothing, not even the version):
//   - the document is editable (valid UTF-8, tiling complete); a read-only document refuses every edit;
//   - the caller names the version it saw (`expectedVersion`); a stale version is refused, never rebased;
//   - range ends are inside the document, on UTF-8 character boundaries, after the byte order mark, and do not
//     split a CRLF pair;
//   - the replacement is valid UTF-8 and has no NUL byte;
//   - `expectedBytes`, when given, must equal the bytes now in the range (a precondition for block edits);
//   - inserted line breaks take the line ending style of the document (uniform LF, CRLF or CR; a mixed or
//     line-less document keeps what it is given, LF for a line-less one);
//   - with `requireLocalized`, the tiles before and after the changed region must come out the same (same
//     kind, same bytes). This is the check that typed block edits (AI, diagram) turn on: an edit that would
//     change how other blocks are read is refused. Plain source typing leaves it off, because typing "```" is a
//     legitimate source edit that changes the structure.
//
// A reload is a barrier: `reset(bytes:)` clears both stacks (so Undo cannot cross it) but the version counter
// keeps growing. Saving is not a barrier: `markSaved()` only records the bytes, undo still works after it.
// Not thread safe: one owner at a time (the app wraps it in its main-actor session).

import Foundation

/// One typed edit: replace `start..<end` with `replacement`.
public struct ByteEdit: Sendable, Equatable {
    public var start: Int
    public var end: Int
    public var replacement: [UInt8]
    /// When set, the bytes now in `start..<end` must equal this, or the edit is refused (`.expectationFailed`).
    public var expectedBytes: [UInt8]?

    public init(start: Int, end: Int, replacement: [UInt8], expectedBytes: [UInt8]? = nil) {
        self.start = start; self.end = end; self.replacement = replacement; self.expectedBytes = expectedBytes
    }

    public static func insert(_ bytes: [UInt8], at offset: Int) -> ByteEdit {
        ByteEdit(start: offset, end: offset, replacement: bytes)
    }

    public static func delete(_ range: Range<Int>, expecting: [UInt8]? = nil) -> ByteEdit {
        ByteEdit(start: range.lowerBound, end: range.upperBound, replacement: [], expectedBytes: expecting)
    }

    public static func replace(_ range: Range<Int>, with bytes: [UInt8], expecting: [UInt8]? = nil) -> ByteEdit {
        ByteEdit(start: range.lowerBound, end: range.upperBound, replacement: bytes, expectedBytes: expecting)
    }
}

public struct EditOptions: Sendable, Equatable {
    /// Refuse an edit that changes the tiles outside the changed region (see the file comment).
    public var requireLocalized: Bool
    /// Rewrite inserted line breaks to the document's own style.
    public var normalizeLineBreaks: Bool
    public init(requireLocalized: Bool = false, normalizeLineBreaks: Bool = true) {
        self.requireLocalized = requireLocalized; self.normalizeLineBreaks = normalizeLineBreaks
    }
}

public enum EditError: Error, Sendable, Equatable {
    case readOnly(ReadOnlyReason)
    /// The caller saw an older (or newer) version than the current one. Nothing was applied.
    case staleVersion(expected: Int, actual: Int)
    case rangeOutOfBounds
    case notCharacterBoundary
    case touchesByteOrderMark
    case splitsLineBreak
    case invalidUTF8Replacement
    case replacementContainsNul
    case expectationFailed
    /// `requireLocalized` was set and the edit would change how other blocks are read.
    case structureChanged
    case nothingToUndo
    case nothingToRedo
    /// The history did not match the bytes. Fail closed: the history is dropped, the bytes are untouched.
    case historyCorrupt
}

public enum EditCause: String, Sendable, Equatable { case edit, undo, redo, reset }

/// One change in the bytes, in the coordinates of the document just before this step (steps of a transaction
/// are listed in order, each in the coordinates after the one before it).
public struct Replacement: Sendable, Equatable {
    public var start: Int
    public var oldLength: Int
    public var newLength: Int
}

public struct EditResult: Sendable, Equatable {
    public var cause: EditCause
    public var version: Int
    public var replacements: [Replacement]
    public var isDirty: Bool
    public var canUndo: Bool
    public var canRedo: Bool
}

public struct DocumentEditor: Sendable {
    /// Undo keeps at most this many steps and about this many bytes; the oldest steps go first. The newest step is
    /// always kept, even when it alone is bigger than the byte budget, so the budget is not a hard limit.
    public static let maxUndoSteps = 1000
    public static let maxUndoBytes = 32 * 1024 * 1024

    struct Op: Sendable, Equatable {
        var start: Int
        var removed: [UInt8]
        var inserted: [UInt8]
    }
    struct Step: Sendable, Equatable {
        var ops: [Op]
        var cost: Int { ops.reduce(0) { $0 + $1.removed.count + $1.inserted.count } }
    }
    /// One in-place change: the bytes at `start` must be `expect`; they are replaced by `with`.
    struct Rep {
        var start: Int
        var expect: [UInt8]
        var with: [UInt8]
    }

    public private(set) var bytes: [UInt8]
    public private(set) var version: Int
    public private(set) var hasBOM: Bool
    public private(set) var lineEnding: LineEnding
    public private(set) var editability: Editability
    var undoStack: [Step] = []   // internal for tests that corrupt the history
    var redoStack: [Step] = []
    private var undoCost = 0
    /// Number of undo steps that were applied when the bytes were last saved; nil when that state can no longer
    /// be reached by undo and redo (so the document counts as changed).
    private var savedDepth: Int? = 0
    /// Counts reloads (`reset`). M1-22: a save ticket made before a reload is stale.
    private(set) var resetEpoch = 0

    public init(model: SourceModel) {
        bytes = model.bytes
        version = 0
        hasBOM = model.hasBOM
        lineEnding = model.lineEnding
        editability = model.editability
    }

    public init(bytes: [UInt8]) { self.init(model: SourceModel(bytes: bytes)) }

    /// True when the document is not at the state that was last saved. Cheap (no byte comparison).
    public var isDirty: Bool { savedDepth != undoStack.count }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoDepth: Int { undoStack.count }
    public var redoDepth: Int { redoStack.count }

    /// A fresh model of the current bytes (tiles and all). This scans the whole document, so call it when the
    /// tiles are needed, not on every keystroke.
    public func snapshot() -> SourceModel { SourceModel(bytes: bytes) }

    // MARK: - Edits

    /// Applies the edits as one transaction (one undo step). Each edit is in the coordinates after the one
    /// before it. All or nothing: on any error the editor is unchanged. The bytes change in place; a failure
    /// part way through puts back the steps already done. Only the changed range is copied, except with
    /// `requireLocalized`, which keeps the old bytes for the comparison.
    @discardableResult
    public mutating func apply(_ edits: [ByteEdit], expectedVersion: Int, options: EditOptions = EditOptions()) throws -> EditResult {
        try check(expectedVersion)
        let before: [UInt8]? = options.requireLocalized ? bytes : nil
        var done: [Rep] = []
        var ops: [Op] = []
        var replacements: [Replacement] = []
        do {
            for edit in edits {
                let (op, rep) = try prepare(edit, options: options)
                if op.removed == op.inserted { continue }   // nothing changes
                let r = Rep(start: op.start, expect: op.removed, with: op.inserted)
                replaceInPlace(r)
                done.append(r); ops.append(op); replacements.append(rep)
            }
            if let before, !ops.isEmpty, !Self.isLocalized(old: before, new: bytes) { throw EditError.structureChanged }
        } catch {
            rollBack(done)
            throw error
        }
        guard !ops.isEmpty else { return result(.edit, replacements: []) }
        hasBOM = Self.startsWithBOM(bytes)
        // A new edit ends the redo branch. If the saved state was on it, that state is gone.
        if let s = savedDepth, s > undoStack.count { savedDepth = nil }
        push(Step(ops: ops))
        redoStack.removeAll()
        version += 1
        return result(.edit, replacements: replacements)
    }

    @discardableResult
    public mutating func apply(_ edit: ByteEdit, expectedVersion: Int, options: EditOptions = EditOptions()) throws -> EditResult {
        try apply([edit], expectedVersion: expectedVersion, options: options)
    }

    // MARK: - Undo and redo

    @discardableResult
    public mutating func undo(expectedVersion: Int) throws -> EditResult {
        try check(expectedVersion)
        guard let step = undoStack.last else { throw EditError.nothingToUndo }
        let reps = step.ops.reversed().map { Rep(start: $0.start, expect: $0.inserted, with: $0.removed) }
        guard replay(reps) else { try dropHistory() }
        undoStack.removeLast(); undoCost -= step.cost
        redoStack.append(step)
        hasBOM = Self.startsWithBOM(bytes)
        version += 1
        return result(.undo, replacements: reps.map { Replacement(start: $0.start, oldLength: $0.expect.count, newLength: $0.with.count) })
    }

    @discardableResult
    public mutating func redo(expectedVersion: Int) throws -> EditResult {
        try check(expectedVersion)
        guard let step = redoStack.last else { throw EditError.nothingToRedo }
        let reps = step.ops.map { Rep(start: $0.start, expect: $0.removed, with: $0.inserted) }
        guard replay(reps) else { try dropHistory() }
        redoStack.removeLast()
        undoStack.append(step); undoCost += step.cost
        hasBOM = Self.startsWithBOM(bytes)
        version += 1
        return result(.redo, replacements: reps.map { Replacement(start: $0.start, oldLength: $0.expect.count, newLength: $0.with.count) })
    }

    // MARK: - Barrier and save

    /// Reload (accept the disk version): new bytes and facts (byte order mark, line ending style, editability)
    /// from the new model, both stacks cleared, and the version keeps growing.
    @discardableResult
    public mutating func reset(model: SourceModel) -> EditResult {
        let oldCount = bytes.count
        bytes = model.bytes
        hasBOM = model.hasBOM
        lineEnding = model.lineEnding
        editability = model.editability
        undoStack.removeAll(); redoStack.removeAll(); undoCost = 0
        savedDepth = 0
        resetEpoch += 1
        version += 1
        return result(.reset, replacements: [Replacement(start: 0, oldLength: oldCount, newLength: model.bytes.count)])
    }

    /// Records that the current bytes are on disk. Not a barrier: undo still works, and going back to this
    /// state by undo or redo makes the document clean again.
    public mutating func markSaved() { savedDepth = undoStack.count }

    /// M1-22: a save wrote a state the editor has since moved away from; no undo or redo state counts as saved.
    mutating func markSavedStateUnreachable() { savedDepth = nil }

    // MARK: - Internals

    private func check(_ expected: Int) throws {
        if case .readOnly(let why) = editability { throw EditError.readOnly(why) }
        guard expected == version else { throw EditError.staleVersion(expected: expected, actual: version) }
    }

    private func result(_ cause: EditCause, replacements: [Replacement]) -> EditResult {
        EditResult(cause: cause, version: version, replacements: replacements,
                   isDirty: isDirty, canUndo: canUndo, canRedo: canRedo)
    }

    private mutating func replaceInPlace(_ r: Rep) {
        bytes.replaceSubrange(r.start..<(r.start + r.expect.count), with: r.with)
    }

    /// Puts back the in-place changes in `done`, newest first.
    private mutating func rollBack(_ done: [Rep]) {
        for r in done.reversed() {
            bytes.replaceSubrange(r.start..<(r.start + r.with.count), with: r.expect)
        }
    }

    /// Applies each change after checking that the bytes there are what the history says. If one does not match,
    /// the changes already made are put back and false is returned.
    private mutating func replay(_ reps: [Rep]) -> Bool {
        var done: [Rep] = []
        for r in reps {
            let end = r.start + r.expect.count
            guard r.start >= 0, end <= bytes.count, bytes[r.start..<end].elementsEqual(r.expect) else {
                rollBack(done); return false
            }
            replaceInPlace(r)
            done.append(r)
        }
        return true
    }

    /// Fail closed. `canUndo` and `canRedo` change without a version change, so the caller refreshes its undo
    /// menu items when it sees `historyCorrupt`. The bytes are untouched.
    private mutating func dropHistory() throws -> Never {
        undoStack.removeAll(); redoStack.removeAll(); undoCost = 0
        savedDepth = nil
        throw EditError.historyCorrupt
    }

    private mutating func push(_ step: Step) {
        undoStack.append(step); undoCost += step.cost
        while undoStack.count > 1, undoStack.count > Self.maxUndoSteps || undoCost > Self.maxUndoBytes {
            undoCost -= undoStack.removeFirst().cost
            if let s = savedDepth { savedDepth = s > 0 ? s - 1 : nil }
        }
    }

    private func prepare(_ edit: ByteEdit, options: EditOptions) throws -> (Op, Replacement) {
        guard edit.start >= 0, edit.start <= edit.end, edit.end <= bytes.count else { throw EditError.rangeOutOfBounds }
        for i in [edit.start, edit.end] where i < bytes.count && (bytes[i] & 0xC0) == 0x80 {
            throw EditError.notCharacterBoundary
        }
        if Self.startsWithBOM(bytes), edit.start < 3 { throw EditError.touchesByteOrderMark }
        for i in [edit.start, edit.end] where i > 0 && i < bytes.count && bytes[i - 1] == 0x0D && bytes[i] == 0x0A {
            throw EditError.splitsLineBreak
        }
        let removed = Array(bytes[edit.start..<edit.end])
        if let expected = edit.expectedBytes, expected != removed { throw EditError.expectationFailed }
        if edit.replacement.contains(0) { throw EditError.replacementContainsNul }
        guard String(validating: edit.replacement, as: UTF8.self) != nil else { throw EditError.invalidUTF8Replacement }
        let inserted = options.normalizeLineBreaks ? Self.normalized(edit.replacement, to: lineEnding) : edit.replacement
        return (Op(start: edit.start, removed: removed, inserted: inserted),
                Replacement(start: edit.start, oldLength: removed.count, newLength: inserted.count))
    }

    /// `hasBOM` follows the bytes, so a byte order mark made by an edit is protected like an original one.
    static func startsWithBOM(_ b: [UInt8]) -> Bool { b.count >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF }

    /// Gives every line break in `b` the document's style. Mixed documents keep what they are given.
    static func normalized(_ b: [UInt8], to style: LineEnding) -> [UInt8] {
        let target: [UInt8]
        switch style {
        case .lf, .none: target = [0x0A]
        case .crlf: target = [0x0D, 0x0A]
        case .cr: target = [0x0D]
        case .mixed: return b
        }
        guard b.contains(where: { $0 == 0x0A || $0 == 0x0D }) else { return b }
        var out = [UInt8](); out.reserveCapacity(b.count + 8)
        var i = 0
        while i < b.count {
            if b[i] == 0x0D {
                out.append(contentsOf: target)
                if i + 1 < b.count, b[i + 1] == 0x0A { i += 1 }
            } else if b[i] == 0x0A {
                out.append(contentsOf: target)
            } else {
                out.append(b[i])
            }
            i += 1
        }
        return out
    }

    /// Localized check (AC-DOC-008): the changed region is what is left after cutting the common prefix and
    /// suffix of the old and new bytes. Every old tile wholly before it, and every old tile wholly after it,
    /// must come back as the same tile (same kind, same length) in the new tiling at the shifted position.
    static func isLocalized(old: [UInt8], new: [UInt8]) -> Bool {
        var prefix = 0
        let limit = min(old.count, new.count)
        while prefix < limit, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < limit - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] { suffix += 1 }
        let oldTiles = SourceModel(bytes: old).tiles
        let newTiles = SourceModel(bytes: new).tiles
        let before = oldTiles.prefix { $0.end <= prefix }
        let after = oldTiles.reversed().prefix { $0.start >= old.count - suffix }
        guard before.count + after.count <= newTiles.count else { return false }
        for (a, b) in zip(before, newTiles) where a.start != b.start || a.end != b.end || a.kind != b.kind { return false }
        let delta = new.count - old.count
        for (a, b) in zip(after, newTiles.reversed()) where a.start + delta != b.start || a.end + delta != b.end || a.kind != b.kind {
            return false
        }
        return true
    }
}
