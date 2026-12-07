import CCmarkGFM

/// One node reported by the parser. Positions are 1-based; columns are byte columns.
public struct ParsedNode: Sendable, Equatable {
    public let type: String
    public let startLine: Int
    public let startColumn: Int
    public let endLine: Int
    public let endColumn: Int
    public let depth: Int
    /// Range of this node's decoded literal inside `ParseResult.literals` (inline text and code nodes, only when
    /// inlines were requested); nil otherwise.
    public let literalRange: Range<Int>?
}

public enum ParseError: Error, Equatable, Sendable {
    case inputTooLarge(Int)
    case tooDeep(Int)
    case internalFailure
}

public struct ParseResult: Sendable {
    public let nodes: [ParsedNode]
    public let totalNodeCount: Int
    public let maxDepth: Int
    /// Copied literals of inline text and code nodes (see `ParsedNode.literalRange`).
    public let literals: [UInt8]
    public func literal(of n: ParsedNode) -> ArraySlice<UInt8>? { n.literalRange.map { literals[$0] } }
}

/// Facts about the raw bytes that make cmark positions unsafe to map back to source bytes.
public struct Preflight: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    /// NUL bytes: cmark replaces each with U+FFFD (3 bytes), so later columns on that line shift.
    public static let containsNul = Preflight(rawValue: 1)
    /// Not valid UTF-8.
    public static let invalidUTF8 = Preflight(rawValue: 2)
    /// Leading UTF-8 BOM.
    public static let hasBOM = Preflight(rawValue: 4)
    /// A CR not followed by LF (a line ending for cmark, easy to miss in a line table).
    public static let hasLoneCR = Preflight(rawValue: 8)
}

public enum CmarkGFM {
    public static let maxInputBytes = Int(IYAL_CMARK_MAX_INPUT_BYTES)
    public static let maxDepth = Int(IYAL_CMARK_MAX_DEPTH)

    /// Registers the GFM extensions once, under a lock (done in C; safe from any thread).
    public static func ensureRegistered() { iyal_cmark_ensure_registered() }

    public static func preflight(_ b: [UInt8]) -> Preflight {
        var r: Preflight = []
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { r.insert(.hasBOM) }
        if b.contains(0) { r.insert(.containsNul) }
        if String(validating: b, as: UTF8.self) == nil { r.insert(.invalidUTF8) }
        for i in b.indices where b[i] == 0x0D && (i + 1 == b.count || b[i + 1] != 0x0A) { r.insert(.hasLoneCR); break }
        return r
    }

    /// Parses UTF-8 bytes and returns node start/end positions in document order.
    /// Throws for input over 2 MiB or nesting deeper than 128 (shim limits).
    public static func parse(_ bytes: [UInt8], includeInlines: Bool = false) throws -> ParseResult {
        var out: UnsafeMutablePointer<iyal_cmark_node>?
        var count = 0
        var maxD: Int32 = 0
        var lits: UnsafeMutablePointer<CChar>?
        var litsLen = 0
        let status: Int32 = bytes.withUnsafeBufferPointer { src in
            src.baseAddress.map { base in
                base.withMemoryRebound(to: CChar.self, capacity: bytes.count) { p in
                    iyal_cmark_parse(p, bytes.count, includeInlines ? 1 : 0, &out, &count, &maxD, &lits, &litsLen)
                }
            } ?? iyal_cmark_parse("", 0, includeInlines ? 1 : 0, &out, &count, &maxD, &lits, &litsLen)
        }
        defer { iyal_cmark_free_nodes(out); iyal_cmark_free_literals(lits) }
        switch Int(status) {
        case Int(IYAL_CMARK_OK): break
        case Int(IYAL_CMARK_INPUT_TOO_LARGE): throw ParseError.inputTooLarge(bytes.count)
        case Int(IYAL_CMARK_TOO_DEEP): throw ParseError.tooDeep(Int(maxD))
        default: throw ParseError.internalFailure
        }
        guard let out else { return ParseResult(nodes: [], totalNodeCount: 0, maxDepth: Int(maxD), literals: []) }
        let nodes = UnsafeBufferPointer(start: out, count: count).map {
            ParsedNode(type: String(cString: $0.type), startLine: Int($0.start_line),
                       startColumn: Int($0.start_column), endLine: Int($0.end_line),
                       endColumn: Int($0.end_column), depth: Int($0.depth),
                       literalRange: $0.literal_offset < 0 ? nil : Int($0.literal_offset)..<(Int($0.literal_offset) + Int($0.literal_length)))
        }
        let pool: [UInt8] = lits.map { Array(UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self), count: litsLen)) } ?? []
        return ParseResult(nodes: nodes, totalNodeCount: count, maxDepth: Int(maxD), literals: pool)
    }

    public static func parse(_ text: String, includeInlines: Bool = false) throws -> ParseResult {
        try parse(Array(text.utf8), includeInlines: includeInlines)
    }
}
