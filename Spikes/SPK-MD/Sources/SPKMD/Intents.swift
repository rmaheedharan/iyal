// SPK-MD-03/04 spike: typed intents with an emitter that regenerates ONLY the edited block's
// first-line content, a read-back check, an INV-5 gate and a model-level inverse.
// The inverse is another typed intent (set the old content back), not a byte splice.

public enum Intent: Sendable, Equatable {
    case setAtxHeadingText(block: Int, text: [UInt8])
    case setListItemText(block: Int, item: Int, text: [UInt8])
    case setParagraphText(block: Int, text: [UInt8])
}

public struct AppliedIntent: Sendable {
    public let document: SourceDocument
    public let inverse: Intent
    public let oldRange: Range<Int>      // replaced bytes in the old document
    public let replacement: [UInt8]
    /// Apply the inverse intent to the edited document (INV-6).
    public func undo() -> IntentOutcome { document.apply(inverse, restoring: true) }
}

public enum IntentOutcome: Sendable {
    case applied(AppliedIntent)
    case rejected(String)
}

private func isEOL(_ b: UInt8) -> Bool { b == 0x0A || b == 0x0D }
private func isWS(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 }

/// End of the first line's content (before CR/LF) inside `span`.
private func firstLineContentEnd(_ bytes: [UInt8], _ s: Span) -> Int {
    var i = s.start
    while i < s.end, !isEOL(bytes[i]) { i += 1 }
    return i
}

/// End of editable content on a line: excludes trailing hard-break markup (trailing spaces/tabs, or an
/// odd run of backslashes before the line end) so a text edit can never drop a hard line break (MD-R1).
private func trimHardBreak(_ bytes: [UInt8], from start: Int, to le: Int) -> Int {
    var e = le
    while e > start, isWS(bytes[e - 1]) { e -= 1 }
    var k = e
    while k > start, bytes[k - 1] == 0x5C { k -= 1 }
    if (e - k) % 2 == 1 { e -= 1 }   // last backslash is a hard break, not an escaped one
    return e
}

/// New text that would start a link reference definition or footnote definition: `[label]:` (MD-R2).
/// The label table does not exist in this spike, so such text is rejected instead of silently
/// changing the meaning of other paragraphs. Applies to the START of the content only.
func startsLabelDefinition(_ t: [UInt8]) -> Bool {
    var i = 0, sp = 0
    while i < t.count, t[i] == 0x20, sp < 3 { i += 1; sp += 1 }
    guard i < t.count, t[i] == 0x5B else { return false }
    i += 1
    var sawLabel = false
    while i < t.count, t[i] != 0x5D {
        if t[i] == 0x5B { return false }
        if t[i] == 0x5C, i + 1 < t.count { i += 1 }
        sawLabel = sawLabel || !isWS(t[i]); i += 1
    }
    return sawLabel && i + 1 < t.count && t[i] == 0x5D && t[i + 1] == 0x3A
}

/// Byte range of the editable first-line content of a block, or nil if the shape is unsupported.
func contentRange(_ bytes: [UInt8], kind: BlockKind, span s: Span) -> Range<Int>? {
    let le = firstLineContentEnd(bytes, s)
    var i = s.start
    switch kind {
    case .atxHeading:
        var sp = 0
        while i < le, bytes[i] == 0x20, sp < 3 { i += 1; sp += 1 }
        var h = 0
        while i < le, bytes[i] == 0x23 { i += 1; h += 1 }
        guard (1...6).contains(h) else { return nil }
        if i < le { guard isWS(bytes[i]) else { return nil } }
        while i < le, isWS(bytes[i]) { i += 1 }
        var e = le
        while e > i, isWS(bytes[e - 1]) { e -= 1 }
        var k = e
        while k > i, bytes[k - 1] == 0x23 { k -= 1 }          // optional closing sequence
        if k < e, (k == i || isWS(bytes[k - 1])) {
            e = k
            while e > i, isWS(bytes[e - 1]) { e -= 1 }
        }
        return i..<max(i, e)
    case .listItem:
        while i < le, bytes[i] == 0x20 { i += 1 }
        if i < le, bytes[i] == 0x2D || bytes[i] == 0x2B || bytes[i] == 0x2A { i += 1 }
        else {
            var d = 0
            while i < le, bytes[i] >= 0x30, bytes[i] <= 0x39, d < 9 { i += 1; d += 1 }
            guard d > 0, i < le, bytes[i] == 0x2E || bytes[i] == 0x29 else { return nil }
            i += 1
        }
        guard i < le, isWS(bytes[i]) else { return nil }          // empty items unsupported
        while i < le, isWS(bytes[i]) { i += 1 }
        return i..<max(i, trimHardBreak(bytes, from: i, to: le))
    case .paragraph:
        while i < le, isWS(bytes[i]) { i += 1 }
        return i..<max(i, trimHardBreak(bytes, from: i, to: le))
    default: return nil
    }
}

extension SourceDocument {
    /// Emit one typed intent. Rejects (never writes) when the text is unsafe, when the edited block
    /// cannot be read back to the same text, or when the INV-5 gate sees any structure change.
    ///
    /// `restoring: true` is used only for inverses: bytes that were already in the user's file
    /// (for example a NUL) must be restorable, while NEW text containing NUL is rejected.
    public func apply(_ intent: Intent, restoring: Bool = false) -> IntentOutcome {
        let blockIdx: Int, kind: BlockKind, text: [UInt8]
        var item: Int? = nil
        switch intent {
        case let .setAtxHeadingText(b, t): blockIdx = b; kind = .atxHeading; text = t
        case let .setListItemText(b, i, t): blockIdx = b; kind = .listItem; text = t; item = i
        case let .setParagraphText(b, t): blockIdx = b; kind = .paragraph; text = t
        }
        guard blocks.indices.contains(blockIdx) else { return .rejected("no such block") }
        var target = blocks[blockIdx]
        let wantKind: BlockKind = kind == .listItem ? .list : kind
        guard target.kind == wantKind else { return .rejected("block kind is \(target.kind.rawValue)") }
        if let item {
            guard target.children.indices.contains(item) else { return .rejected("no such item") }
            target = target.children[item]
        }
        guard !text.contains(where: isEOL) else { return .rejected("text contains a line break") }
        guard restoring || !text.contains(0x00) else { return .rejected("text contains NUL") }
        guard let r = contentRange(bytes, kind: kind, span: target) else { return .rejected("unsupported block shape") }
        let old = Array(bytes[r])
        if !restoring, kind != .atxHeading {
            if startsLabelDefinition(text) { return .rejected("text would start a link reference/footnote definition") }
            if startsLabelDefinition(old) { return .rejected("block is a link reference/footnote definition (label table not modelled)") }
        }
        // The emitter regenerates the edited block only: prefix + new content + suffix.
        let newBlock = Array(bytes[target.start..<r.lowerBound]) + text + Array(bytes[r.upperBound..<target.end])
        let doc = replacing(target.start..<target.end, with: newBlock)
        // Read-back: the new document must yield exactly `text` for the same block.
        guard doc.blocks.count == blocks.count, doc.blocks.indices.contains(blockIdx) else {
            return .rejected("block count changed")
        }
        var nt = doc.blocks[blockIdx]
        if let item {
            guard nt.children.count == blocks[blockIdx].children.count else { return .rejected("item count changed") }
            nt = nt.children[item]
        }
        guard nt.kind == target.kind, let nr = contentRange(doc.bytes, kind: kind, span: nt),
              Array(doc.bytes[nr]) == text else { return .rejected("read-back mismatch") }
        // INV-5 gate (kind, count, unedited blocks, unedited list items).
        let rep = reparseReport(old: self, blockIndex: blockIdx, range: r, new: text, result: doc)
        guard rep.stable else { return .rejected("INV-5 gate: structure changed") }
        let inv: Intent
        switch intent {
        case let .setAtxHeadingText(b, _): inv = .setAtxHeadingText(block: b, text: old)
        case let .setListItemText(b, i, _): inv = .setListItemText(block: b, item: i, text: old)
        case let .setParagraphText(b, _): inv = .setParagraphText(block: b, text: old)
        }
        return .applied(AppliedIntent(document: doc, inverse: inv, oldRange: r, replacement: text))
    }
}
