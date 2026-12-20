// SPK-MD-05 full position wrapper (DR-K8-PARSER-002 item 2).
//
// Contract (PARSER-AUDIT.md, "Mapping cmark positions back to source bytes"):
//  - cmark gives the node kind and START line/column. We turn the start into an absolute byte offset.
//  - END positions are never taken from cmark. They come from our own tiling spans (`SourceTile`).
//  - Anything we cannot prove becomes `.opaque`: no inline analysis and no INV-5 claim for that node
//    or for anything below it. The tiling layer still owns the bytes, so nothing is lost.
//
// The mapper is read-only, pure and deterministic. It never changes the document.

/// One span from the tiling layer (SPKMD `Span`), in absolute byte offsets of the whole file.
public struct SourceTile: Sendable, Equatable {
    public var start: Int
    public var end: Int
    /// SPKMD `BlockKind.rawValue` (for example "paragraph", "listItem", "bom", "frontMatter").
    public var kind: String
    public var children: [SourceTile]
    public init(start: Int, end: Int, kind: String, children: [SourceTile] = []) {
        self.start = start; self.end = end; self.kind = kind; self.children = children
    }
}

public enum OpaqueReason: String, Sendable, Equatable {
    case noPosition            // cmark reported line 0 (known upstream behaviour for some nodes)
    case negativePosition      // cmark reported a negative column (known upstream defect for inlines)
    case lineOutOfRange        // line is past the last line of the parsed body
    case columnOutOfRange      // column is past the end of the line (after the NUL shift)
    case insideNulReplacement  // column points into the 3-byte U+FFFD that replaced a NUL
    case notCharacterBoundary  // computed offset is a UTF-8 continuation byte
    case noTile                // top-level or list-item node with no tiling span starting on that line
    case tileKindMismatch      // a tile starts there but its kind does not fit the cmark node type
    case endDisagrees          // cmark end line differs from the tile's last line (audit rule 4)
    case startsBeforePrevious  // start is earlier than an already accepted node in document order (positions are wrong)
    case unexpectedStartByte   // the byte at the computed start cannot begin this construct (for example emph not at * or _)
    case inlineAfterLineBreak  // inline after the first soft/hard line break of its block: cmark inline positions are wrong there (measured)
    case ancestorOpaque        // an ancestor is opaque, so nothing below it is claimed
    case literalMismatch       // the source bytes at the computed start do not spell the node's literal (even through escapes and entities)
    case linkRefDefParagraph   // inline of a paragraph whose first lines may be link reference definitions: cmark counts columns in the text left after removal
    case escapedPipeInCell     // table cell on a line with an escaped pipe: cmark shifts later inline columns by -1 per escaped pipe
}

/// Thrown by `parseMapped` when the caller's tiles are not usable (fail closed, never trap).
public enum PositionMapError: Error, Equatable, Sendable {
    case invalidTiles(String)
}

public enum NodeSpan: Sendable, Equatable {
    /// Start and end are both proven: both come from one tiling span that cmark agrees with
    /// (same start line, compatible kind, same last line). `end` is exclusive and includes the line terminator.
    case exact(start: Int, end: Int)
    /// Only the start is known. `lineOnly` means the column was not trusted (indented code and footnote
    /// definitions report a content column), so `start` is the first byte of the line.
    case startOnly(start: Int, lineOnly: Bool)
    case opaque(OpaqueReason)

    public var start: Int? {
        switch self {
        case .exact(let s, _): return s
        case .startOnly(let s, _): return s
        case .opaque: return nil
        }
    }
    public var end: Int? { if case .exact(_, let e) = self { return e } else { return nil } }
}

public struct MappedNode: Sendable, Equatable {
    public let type: String
    public let depth: Int
    public let span: NodeSpan
}

public struct MappedDocument: Sendable {
    public let nodes: [MappedNode]
    /// Offset of the first byte handed to cmark (after a BOM tile and a front-matter tile).
    public let bodyOffset: Int
    public let totalNodeCount: Int
    public let maxDepth: Int
}

/// Line starts for cmark's line rule: CR, LF and CRLF each end a line (a lone CR is a line ending),
/// a NUL does not end a line. The table has one entry per line cmark counts: a final terminator
/// does not open an extra empty line.
struct LineTable {
    private(set) var starts: [Int] = []
    private(set) var contentEnds: [Int] = []
    private(set) var nulls: [Int] = []

    init(_ b: ArraySlice<UInt8>) {
        let n = b.endIndex
        var i = b.startIndex
        var s = i
        while i < n {
            let c = b[i]
            if c == 0 { nulls.append(i - b.startIndex); i += 1 }
            else if c == 0x0A { starts.append(s - b.startIndex); contentEnds.append(i - b.startIndex); i += 1; s = i }
            else if c == 0x0D {
                starts.append(s - b.startIndex); contentEnds.append(i - b.startIndex)
                i += (i + 1 < n && b[i + 1] == 0x0A) ? 2 : 1
                s = i
            } else { i += 1 }
        }
        if s < n { starts.append(s - b.startIndex); contentEnds.append(n - b.startIndex) }
    }

    var lineCount: Int { starts.count }

    /// Index range inside `nulls` for NUL bytes with offset in [lo, hi).
    private func nulRange(_ lo: Int, _ hi: Int) -> Range<Int> {
        func lowerBound(_ x: Int) -> Int {
            var a = 0, z = nulls.count
            while a < z { let m = (a + z) / 2; if nulls[m] < x { a = m + 1 } else { z = m } }
            return a
        }
        return lowerBound(lo)..<lowerBound(hi)
    }

    enum Resolved: Equatable { case offset(Int), outOfRange, insideNul }

    /// cmark (line, column), both 1-based, to a body-relative byte offset.
    /// cmark replaces each NUL by the 3 bytes U+FFFD before it counts columns, so a column on a line
    /// with NULs is shifted by +2 per NUL that lies before it.
    func resolve(line: Int, column: Int) -> Resolved {
        guard line >= 1, line <= starts.count, column >= 1 else { return .outOfRange }
        let ls = starts[line - 1], le = contentEnds[line - 1]
        let t = column - 1                      // offset inside cmark's (replaced) line
        let r = nulRange(ls, le)
        // f(k) = relative position of k-th NUL in the replaced line = (nulls[r.lo+k] - ls) + 2k. Strictly increasing by >= 3.
        var lo = 0, hi = r.count                // find j = number of NULs whose replacement ends at or before t
        while lo < hi {
            let m = (lo + hi) / 2
            let f = nulls[r.lowerBound + m] - ls + 2 * m
            if f + 3 <= t { lo = m + 1 } else { hi = m }
        }
        let j = lo
        if j < r.count {
            let f = nulls[r.lowerBound + j] - ls + 2 * j
            if f == t { return .offset(nulls[r.lowerBound + j]) }   // the node starts at the NUL byte itself
            if f < t && t < f + 3 { return .insideNul }
        }
        let rel = t - 2 * j
        if rel < 0 || ls + rel > le { return .outOfRange }
        return .offset(ls + rel)
    }
}

private let compatibleTiles: [String: Set<String>] = [
    "heading": ["atxHeading", "setextHeading"],
    "paragraph": ["paragraph"],
    "code_block": ["fencedCode", "indentedCode"],
    "block_quote": ["blockQuote"],
    "list": ["list"],
    "item": ["listItem"],
    "thematic_break": ["thematicBreak"],
    "html_block": ["htmlBlock"],
    "table": ["table"],
    "footnote_definition": ["footnoteDefinition"],
]

/// Node types whose cmark column is not the start of the construct (measured: indented code reports the
/// column after the indentation, a footnote definition reports the content column).
private let columnNotTrusted: Set<String> = ["code_block", "footnote_definition"]

extension CmarkGFM {
    /// Parses and maps every node to absolute byte offsets of `bytes` (the whole file).
    /// `tiles` are the top-level tiling spans of the same bytes.
    public static func parseMapped(_ bytes: [UInt8], tiles: [SourceTile], includeInlines: Bool = false) throws -> MappedDocument {
        try validateTiles(tiles, byteCount: bytes.count)
        // BOM and YAML front matter are tiling-layer constructs; cmark never sees them.
        var bodyOffset = 0
        for t in tiles {
            guard t.start == bodyOffset, t.kind == "bom" || t.kind == "frontMatter" else { break }
            bodyOffset = t.end
        }
        bodyOffset = min(bodyOffset, bytes.count)
        let body = Array(bytes[bodyOffset...])
        let parsed = try parse(body, includeInlines: includeInlines)
        let table = LineTable(body[...])
        let mapped = map(parsed.nodes, literals: parsed.literals, bytes: bytes, table: table, tiles: tiles, bodyOffset: bodyOffset)
        return MappedDocument(nodes: mapped, bodyOffset: bodyOffset, totalNodeCount: parsed.totalNodeCount, maxDepth: parsed.maxDepth)
    }

    /// Tiles must satisfy 0 <= start <= end <= bytes.count, be sorted and not overlap, and children must lie inside their parent.
    static func validateTiles(_ tiles: [SourceTile], byteCount: Int) throws {
        func check(_ ts: [SourceTile], lo: Int, hi: Int, path: String) throws {
            var prevEnd = lo
            for (i, t) in ts.enumerated() {
                guard t.start >= prevEnd, t.start <= t.end, t.end <= hi else {
                    throw PositionMapError.invalidTiles("tile \(path)\(i) [\(t.start), \(t.end)) kind \(t.kind) is out of order, overlapping or outside [\(lo), \(hi)]")
                }
                prevEnd = t.end
                try check(t.children, lo: t.start, hi: t.end, path: "\(path)\(i)/")
            }
        }
        try check(tiles, lo: 0, hi: byteCount, path: "")
    }

    static func map(_ nodes: [ParsedNode], literals: [UInt8], bytes: [UInt8], table: LineTable, tiles: [SourceTile], bodyOffset: Int) -> [MappedNode] {
        var tileByStart: [Int: SourceTile] = [:]
        for t in tiles where t.kind != "bom" && t.kind != "frontMatter" && t.kind != "blank" { tileByStart[t.start] = t }
        // Per-depth context: children tiles available to nodes at depth+1 (only list -> items).
        var childTiles: [Int: [Int: SourceTile]] = [:]
        var opaqueFromDepth: Int? = nil     // while set, nodes deeper than this depth are opaque (ancestor)
        var out: [MappedNode] = []
        out.reserveCapacity(nodes.count)
        var lastStart = 0
        // Inline trust window: cmark inline columns are only right on the first line of the block that holds them.
        // After the first softbreak/linebreak they are relative to the joined paragraph text, or the container
        // offset of a lazy line (measured: "- a\nb *c*" and "a\\\nb *c*"), and can land on a valid but wrong byte.
        var inlineBlockDepth: Int? = nil
        var inlineBroken = false
        var holderReason: OpaqueReason? = nil     // set when the inline holder (paragraph) makes all its inline columns untrustworthy
        let inlineTypes: Set<String> = ["text", "softbreak", "linebreak", "code", "html_inline", "emph", "strong", "link", "image", "strikethrough", "footnote_reference", "custom_inline"]
        let inlineHolders: Set<String> = ["paragraph", "heading", "table_cell"]

        func isBlankByte(_ c: UInt8) -> Bool { c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D }
        /// Tile end without trailing blank lines (the scanner keeps the blank line between two list items inside the first item).
        func trimmedEnd(_ t: SourceTile) -> Int {
            var e = min(t.end, bytes.count)
            while e > t.start {
                var ls = e - 1                       // start of the last line before e
                if ls > t.start, bytes[ls] == 0x0A, bytes[ls - 1] == 0x0D { ls -= 1 }
                while ls > t.start, bytes[ls - 1] != 0x0A, bytes[ls - 1] != 0x0D { ls -= 1 }
                // ls is the first byte of the last line; blank if every byte of [ls, e) is blank
                if bytes[ls..<e].allSatisfy(isBlankByte) && ls > t.start { e = ls } else { break }
            }
            return e
        }
        func startByteFits(_ type: String, _ c: UInt8) -> Bool {
            switch type {
            case "emph", "strong": return c == 0x2A || c == 0x5F
            case "strikethrough": return c == 0x7E
            case "image": return c == 0x21
            case "link": return c == 0x5B || c == 0x3C     // GFM extended autolinks (www., http://, e-mail) start on a plain byte: opaque
            case "code": return c == 0x60
            case "html_inline": return c == 0x3C
            case "footnote_reference": return c == 0x5B
            case "block_quote": return c == 0x3E
            case "list", "item": return c == 0x2D || c == 0x2A || c == 0x2B || (c >= 0x30 && c <= 0x39)
            default: return true
            }
        }

        func lineHasEscapedPipe(_ line: Int) -> Bool {
            guard line >= 1, line <= table.lineCount else { return true }
            let a = bodyOffset + table.starts[line - 1], b = bodyOffset + table.contentEnds[line - 1]
            var i = a
            while i + 1 < b { if bytes[i] == 0x5C, bytes[i + 1] == 0x7C { return true }; i += 1 }
            return false
        }
        /// cmark keeps the paragraph's FIRST line as its start but counts inline columns in the text left after link
        /// reference definitions were removed. A paragraph that starts with "[" and might be (or begin with) a definition is opaque.
        func paragraphMayStartWithLinkRefDef(_ n: ParsedNode) -> OpaqueReason? {
            guard n.startLine >= 1, n.startColumn >= 1, n.startLine <= table.lineCount else { return .linkRefDefParagraph }
            guard case .offset(let o) = table.resolve(line: n.startLine, column: n.startColumn) else { return .linkRefDefParagraph }
            let a = bodyOffset + o, end = bodyOffset + table.contentEnds[n.startLine - 1]
            guard a < bytes.count else { return .linkRefDefParagraph }
            guard bytes[a] == 0x5B else { return nil }
            var sawClose = false, i = a + 1
            while i < end {
                if bytes[i] == 0x5D { sawClose = true; if i + 1 < end, bytes[i + 1] == 0x3A { return .linkRefDefParagraph } }
                i += 1
            }
            return sawClose ? nil : .linkRefDefParagraph     // a label may continue on the next line
        }

        func tileLastLine(_ end: Int, _ start: Int) -> Int? {
            // line (in cmark numbering) holding the last byte of the tile
            guard end > start else { return nil }
            let rel = end - 1 - bodyOffset
            var lo = 0, hi = table.lineCount
            while lo < hi { let m = (lo + hi) / 2; if table.starts[m] <= rel { lo = m + 1 } else { hi = m } }
            return lo >= 1 ? lo : nil
        }

        for n in nodes {
            childTiles[n.depth + 1] = nil
            if let od = opaqueFromDepth {
                if n.depth > od { out.append(MappedNode(type: n.type, depth: n.depth, span: .opaque(.ancestorOpaque))); continue }
                opaqueFromDepth = nil
            }
            // cmark moves footnote definitions to the end of the document, so document order is not source order
            // across top-level blocks. Order is only checked inside one top-level block.
            if n.depth == 1 { lastStart = 0 }
            if let d = inlineBlockDepth, n.depth <= d { inlineBlockDepth = nil }
            if inlineHolders.contains(n.type) {
                inlineBlockDepth = n.depth; inlineBroken = false
                holderReason = n.type != "table_cell" ? paragraphMayStartWithLinkRefDef(n) : nil   // paragraph, and setext heading (a definition can precede it)
            }
            var span: NodeSpan
            if inlineBlockDepth != nil, let r = holderReason, inlineTypes.contains(n.type) {
                span = .opaque(r)
            } else if inlineBlockDepth != nil, inlineBroken, inlineTypes.contains(n.type) {
                span = .opaque(.inlineAfterLineBreak)
            } else if n.depth == 0 {
                span = .exact(start: 0, end: bytes.count)
            } else if n.startLine < 1 {
                span = .opaque(.noPosition)
            } else if n.startColumn < 1 {
                span = .opaque(n.startColumn < 0 ? .negativePosition : .noPosition)
            } else if n.startLine > table.lineCount {
                span = .opaque(.lineOutOfRange)
            } else if n.type == "table_cell", lineHasEscapedPipe(n.startLine) {
                span = .opaque(.escapedPipeInCell)
            } else {
                let lineStart = bodyOffset + table.starts[n.startLine - 1]
                let candidate: SourceTile?
                if n.depth == 1 { candidate = tileByStart[lineStart] }
                else if n.type == "item" { candidate = childTiles[n.depth]?[lineStart] }
                else { candidate = nil }
                let wantsTile = n.depth == 1 || (n.type == "item" && childTiles[n.depth] != nil)
                if wantsTile {
                    if let t = candidate {
                        if !(compatibleTiles[n.type]?.contains(t.kind) ?? false) { span = .opaque(.tileKindMismatch) }
                        else {
                            let e = trimmedEnd(t)
                            // Measured: cmark ends several blocks (thematic break, setext heading, indented code, lists) at
                            // column 0 of the NEXT line, for example 5:1-6:0. That means "after the terminator of line 5".
                            let cmarkLast = n.endColumn == 0 ? n.endLine - 1 : n.endLine
                            // Fail closed: no end line from cmark, or an empty tile, means the end cannot be checked.
                            if n.endLine < 1 { span = .opaque(.endDisagrees) }
                            else if let last = tileLastLine(e, t.start) { span = cmarkLast != last ? .opaque(.endDisagrees) : .exact(start: t.start, end: e) }
                            else { span = .opaque(.endDisagrees) }
                        }
                    } else { span = .opaque(.noTile) }
                } else if columnNotTrusted.contains(n.type) {
                    span = .startOnly(start: lineStart, lineOnly: true)
                } else {
                    switch table.resolve(line: n.startLine, column: n.startColumn) {
                    case .offset(let o): span = .startOnly(start: bodyOffset + o, lineOnly: false)
                    case .outOfRange: span = .opaque(.columnOutOfRange)
                    case .insideNul: span = .opaque(.insideNulReplacement)
                    }
                }
                if case .startOnly(let s, false) = span, n.type == "text" || n.type == "code" {
                    // Content check: the source bytes at the start must spell the node's literal.
                    let lit = n.literalRange.map { literals[$0] }
                    if s >= bytes.count || bytes[s] & 0xC0 == 0x80 { span = .opaque(.notCharacterBoundary) }
                    else if let lit, n.type == "text" { if !textLiteralMatches(bytes, at: s, lit) { span = .opaque(.literalMismatch) } }
                    else if let lit, n.type == "code" {
                        // cmark reports a code span at its CONTENT column; the span starts at the opening backtick run.
                        if let r = codeSpanStart(bytes, contentStart: s, lit) { span = .startOnly(start: r, lineOnly: false) } else { span = .opaque(.literalMismatch) }
                    } else { span = .opaque(.literalMismatch) }
                }
                if case .startOnly(let s, false) = span {
                    if s < bytes.count, bytes[s] & 0xC0 == 0x80 { span = .opaque(.notCharacterBoundary) }
                    else if s < bytes.count, !startByteFits(n.type, bytes[s]) { span = .opaque(.unexpectedStartByte) }
                }
                if let st = span.start, case .startOnly(_, false) = span, st < lastStart { span = .opaque(.startsBeforePrevious) }
                if n.type == "list", case .exact = span, let t = candidate { childTiles[n.depth + 1] = Dictionary(t.children.map { ($0.start, $0) }, uniquingKeysWith: { a, _ in a }) }
            }
            // Fail closed: a text node that fails the literal check shows the holder's columns are off,
            // so every later inline of the same holder is opaque.
            if inlineBlockDepth != nil, holderReason == nil, n.type == "text", case .opaque(.literalMismatch) = span { holderReason = .literalMismatch }
            if inlineBlockDepth != nil, n.type == "softbreak" || n.type == "linebreak" { inlineBroken = true }
            if case .opaque = span { opaqueFromDepth = n.depth } else if let st = span.start { lastStart = max(lastStart, st) }
            out.append(MappedNode(type: n.type, depth: n.depth, span: span))
        }
        return out
    }
}

// MARK: content check helpers (Vignesh 1 and 2)

private func isASCIIPunct(_ c: UInt8) -> Bool { (c >= 0x21 && c <= 0x2F) || (c >= 0x3A && c <= 0x40) || (c >= 0x5B && c <= 0x60) || (c >= 0x7B && c <= 0x7E) }

private let fffd: [UInt8] = [0xEF, 0xBF, 0xBD]

private func utf8Encode(_ cp: UInt32) -> [UInt8] {
    guard cp != 0, cp < 0x110000, !(0xD800...0xDFFF).contains(cp), let u = Unicode.Scalar(cp) else { return fffd }
    return Array(String(Character(u)).utf8)
}

private let namedEntities: [String: UInt32] = ["amp": 0x26, "lt": 0x3C, "gt": 0x3E, "quot": 0x22, "apos": 0x27, "nbsp": 0xA0, "copy": 0xA9,
                                                "reg": 0xAE, "hellip": 0x2026, "mdash": 0x2014, "ndash": 0x2013]

private enum EntityResult { case notEntity, unknownNamed, entity([UInt8], Int) }

/// `&...;` at `i`. Numeric entities are decoded; a small table of named entities is decoded; any other named entity
/// is "unknown" and the caller treats the node as unprovable (opaque).
private func parseEntity(_ b: [UInt8], _ i: Int) -> EntityResult {
    let n = b.count
    var j = i + 1
    guard j < n else { return .notEntity }
    if b[j] == 0x23 {
        j += 1
        var hex = false
        if j < n, b[j] == 0x78 || b[j] == 0x58 { hex = true; j += 1 }
        var v: UInt32 = 0, digits = 0
        while j < n, digits < 8 {
            let c = b[j]
            let d: UInt32
            if c >= 0x30 && c <= 0x39 { d = UInt32(c - 0x30) }
            else if hex, c >= 0x61 && c <= 0x66 { d = UInt32(c - 0x61 + 10) }
            else if hex, c >= 0x41 && c <= 0x46 { d = UInt32(c - 0x41 + 10) }
            else { break }
            v = min(v &* (hex ? 16 : 10) &+ d, 0x200000); digits += 1; j += 1
        }
        guard digits >= 1, digits <= (hex ? 6 : 7), j < n, b[j] == 0x3B else { return .notEntity }
        return .entity(utf8Encode(v), j + 1 - i)
    }
    var name: [UInt8] = []
    while j < n, name.count < 33, (b[j] >= 0x30 && b[j] <= 0x39) || (b[j] >= 0x41 && b[j] <= 0x5A) || (b[j] >= 0x61 && b[j] <= 0x7A) { name.append(b[j]); j += 1 }
    guard !name.isEmpty, j < n, b[j] == 0x3B else { return .notEntity }
    if let cp = namedEntities[String(decoding: name, as: UTF8.self)] { return .entity(utf8Encode(cp), j + 1 - i) }
    return .unknownNamed
}

/// nil: not an entity (plain "&"). .some(nil): a named entity we cannot decode. .some(x): decoded bytes and source length.
private func entityOrPlain(_ b: [UInt8], _ i: Int) -> (([UInt8], Int))?? {
    switch parseEntity(b, i) {
    case .notEntity: return nil
    case .unknownNamed: return .some(nil)
    case .entity(let e, let l): return .some((e, l))
    }
}

/// Length of a valid UTF-8 sequence starting at `i` (lead byte >= 0x80), or 0.
private func validUTF8Length(_ b: [UInt8], _ i: Int) -> Int {
    let c = b[i]
    let len = c >= 0xF0 && c <= 0xF4 ? 4 : c >= 0xE0 ? (c <= 0xEF ? 3 : 0) : c >= 0xC2 ? (c <= 0xDF ? 2 : 0) : 0
    guard len > 0, i + len <= b.count else { return 0 }
    let seq = Array(b[i..<(i + len)])
    return String(validating: seq, as: UTF8.self) == nil ? 0 : len
}

/// True when the source at `s` spells `lit` (cmark's decoded text), reading backslash escapes, entities, NUL and
/// invalid bytes (both become U+FFFD) the way cmark decodes them. Anything not provable returns false.
func textLiteralMatches(_ b: [UInt8], at s: Int, _ lit: ArraySlice<UInt8>) -> Bool {
    func eq(_ li: Int, _ x: [UInt8]) -> Bool { li + x.count <= lit.endIndex && lit[li..<(li + x.count)].elementsEqual(x) }
    var si = s, li = lit.startIndex
    let n = b.count
    while li < lit.endIndex {
        guard si < n else { return false }
        let c = b[si]
        if c == 0x5C, si + 1 < n, isASCIIPunct(b[si + 1]) {
            guard lit[li] == b[si + 1] else { return false }
            si += 2; li += 1
        } else if c == 0x26, let ent = entityOrPlain(b, si) {
            guard let (enc, len) = ent, eq(li, enc) else { return false }   // nil: unknown named entity, not provable
            si += len; li += enc.count
        } else if c == 0 {
            guard eq(li, fffd) else { return false }
            si += 1; li += 3
        } else if c >= 0x80 {
            let l = validUTF8Length(b, si)
            if l > 0 { guard eq(li, Array(b[si..<(si + l)])) else { return false }; si += l; li += l }
            else if lit[li] == c { si += 1; li += 1 }                       // measured: an invalid byte stays one raw byte
            else { guard eq(li, fffd) else { return false }; si += 1; li += 3 }
        } else {
            guard lit[li] == c else { return false }
            si += 1; li += 1
        }
    }
    return true
}

/// cmark reports a code span at its content column. Returns the offset of the opening backtick run when the source at
/// `contentStart` spells the literal (up to the first line ending) and a backtick run (optionally followed by one
/// space) sits right before it; nil otherwise.
func codeSpanStart(_ b: [UInt8], contentStart cs: Int, _ lit: ArraySlice<UInt8>) -> Int? {
    guard cs >= 1, cs < b.count, !lit.isEmpty else { return nil }
    var k = 0
    for l in lit {
        guard cs + k < b.count else { return nil }
        let c = b[cs + k]
        if c == l { k += 1; continue }
        if (c == 0x0A || c == 0x0D) && l == 0x20 { break }
        return nil
    }
    guard k > 0 else { return nil }
    var q = cs
    if b[q - 1] != 0x60, b[q - 1] == 0x20, q >= 2 { q -= 1 }
    guard q >= 1, b[q - 1] == 0x60 else { return nil }
    var r = q - 1
    while r > 0, b[r - 1] == 0x60 { r -= 1 }
    return r
}
