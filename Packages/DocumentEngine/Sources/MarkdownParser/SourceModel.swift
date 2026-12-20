// M1-19: the source-aware document model (ADR-007, FR-DOC-003, FR-DOC-004, FR-EXP-001; AC-DOC-007, AC-IO-003).
//
// The original bytes are the source of truth. The model records facts about them (byte order mark, line ending
// style, whether they are valid UTF-8) and a tiling of byte spans that covers every byte exactly once. Saving
// without an edit emits the tiles in order, so a no-op open and save gives back the same bytes, including a BOM,
// CRLF or mixed line endings, NUL bytes and constructs the product does not know. A file that is not valid UTF-8
// opens read only (ADR-007; no policy for converting it exists yet). Nothing here ever decodes to `String`.

import Foundation

public enum LineEnding: String, Sendable, Equatable {
    case none      // no line ending at all
    case lf, crlf, cr
    case mixed
}

public enum ReadOnlyReason: String, Sendable, Equatable {
    /// The bytes are not valid UTF-8. They are shown, never converted or saved over.
    case notUTF8
    /// The tiling did not cover the bytes exactly once. Fail closed: no edit could be proven safe.
    case tilingIncomplete
}

public enum Editability: Sendable, Equatable {
    case editable
    case readOnly(ReadOnlyReason)
}

public struct SourceModel: Sendable {
    /// The exact bytes that were opened.
    public let bytes: [UInt8]
    /// Top-level tiling spans: sorted, not overlapping, covering `0..<bytes.count` exactly.
    public let tiles: [SourceTile]
    public let hasBOM: Bool
    public let lineEnding: LineEnding
    public let preflight: Preflight
    public let editability: Editability

    public init(bytes: [UInt8]) {
        self.bytes = bytes
        let pre = CmarkGFM.preflight(bytes)
        self.preflight = pre
        self.hasBOM = pre.contains(.hasBOM)
        self.lineEnding = SourceModel.detectLineEnding(bytes)
        let spans: [SourceTile] = bytes.withUnsafeBufferPointer { var t = SourceTiler(bytes: $0); return t.scan().map(\.tile) }
        self.tiles = spans
        if pre.contains(.invalidUTF8) {
            self.editability = .readOnly(.notUTF8)
        } else if !SourceModel.covers(spans, count: bytes.count) {
            self.editability = .readOnly(.tilingIncomplete)
        } else {
            self.editability = .editable
        }
    }

    public init(data: Data) { self.init(bytes: [UInt8](data)) }

    public var isReadOnly: Bool { editability != .editable }

    /// Emits each top-level tile's bytes in order. It does not return `bytes` wholesale, so a gap or overlap in
    /// the tiling shows up as a byte difference in the tests. The tile check at the start is a safety net only
    /// (the tiler covers every byte by construction, and the tests prove it): if the tiles ever failed to cover
    /// the bytes, this returns the original bytes instead of trapping on a bad slice.
    public func serialize() -> [UInt8] {
        guard SourceModel.covers(tiles, count: bytes.count) else { return bytes }
        var out = [UInt8]()
        out.reserveCapacity(bytes.count)
        for t in tiles { out.append(contentsOf: bytes[t.start..<t.end]) }
        return out
    }

    public func serializedData() -> Data { Data(serialize()) }

    /// Maps every parser node to source byte offsets. Throws for input the parser refuses (over 2 MiB, too deep).
    public func mapped(includeInlines: Bool = false) throws -> MappedDocument {
        try CmarkGFM.parseMapped(bytes, tiles: tiles, includeInlines: includeInlines)
    }

    static func covers(_ tiles: [SourceTile], count: Int) -> Bool {
        var pos = 0
        for t in tiles {
            guard t.start == pos, t.end >= t.start else { return false }
            pos = t.end
        }
        return pos == count
    }

    /// Classifies line endings. CRLF counts as one ending; a CR or LF alone is its own kind.
    static func detectLineEnding(_ b: [UInt8]) -> LineEnding {
        var lf = 0, crlf = 0, cr = 0
        var i = 0
        while i < b.count {
            if b[i] == 0x0D {
                if i + 1 < b.count, b[i + 1] == 0x0A { crlf += 1; i += 1 } else { cr += 1 }
            } else if b[i] == 0x0A { lf += 1 }
            i += 1
        }
        switch (lf > 0, crlf > 0, cr > 0) {
        case (false, false, false): return .none
        case (true, false, false): return .lf
        case (false, true, false): return .crlf
        case (false, false, true): return .cr
        default: return .mixed
        }
    }
}
