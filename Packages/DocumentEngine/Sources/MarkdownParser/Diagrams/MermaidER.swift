// R7-16 (FR-DIAG-004, FR-DIAG-003; AC-DIAG-003): a read only reader for `erDiagram` blocks.
// Supported: entity blocks `NAME { type name PK "comment" }`, a bare entity name, and relations
// `A ||--o{ B : label` (also `..` for non-identifying). An unknown relation mark, an unknown key, a block that
// never closes or any other line makes the WHOLE block unsupported. The source is never rewritten.
import Foundation

public struct ERDiagram: Sendable, Equatable {
    public struct Attribute: Sendable, Equatable {
        public let type: String
        public let name: String
        public let keys: [String]
        public let comment: String?
    }
    public struct Entity: Sendable, Equatable {
        public let name: String
        public let attributes: [Attribute]
    }
    public struct Relation: Sendable, Equatable {
        public let left: String
        public let leftMark: String
        public let right: String
        public let rightMark: String
        public let identifying: Bool
        public let label: String
    }
    public let entities: [Entity]
    public let relations: [Relation]

    public var entityCount: Int { entities.count }
    public var relationCount: Int { relations.count }
}

public enum MermaidERResult: Sendable, Equatable {
    case supported(ERDiagram)
    case unsupported(reason: String, line: Int)
}

public enum MermaidER {
    static let leftMarks: Set<String> = ["||", "|o", "}|", "}o"]
    static let rightMarks: Set<String> = ["||", "o|", "|{", "o{"]
    static let keyNames: Set<String> = ["PK", "FK", "UK"]
    public static let maxLines = 5_000

    public static func read(_ text: String) -> MermaidERResult {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        guard lines.count <= maxLines else { return .unsupported(reason: "The diagram is too long.", line: 0) }
        var order: [String] = []
        var attributes: [String: [ERDiagram.Attribute]] = [:]
        var relations: [ERDiagram.Relation] = []
        var open: String?
        var sawHeader = false

        func declare(_ name: String) { if attributes[name] == nil { attributes[name] = []; order.append(name) } }

        for (offset, raw) in lines.enumerated() {
            let number = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if !sawHeader {
                guard line == "erDiagram" else { return .unsupported(reason: "This is not an ER diagram.", line: number) }
                sawHeader = true
                continue
            }
            if let entity = open {
                if line == "}" { open = nil; continue }
                guard let attribute = parseAttribute(line) else { return .unsupported(reason: "This attribute is not supported.", line: number) }
                attributes[entity, default: []].append(attribute)
                continue
            }
            if line.hasSuffix("{") {
                let name = String(line.dropLast()).trimmingCharacters(in: .whitespaces)
                guard MermaidSequence.validID(name) else { return .unsupported(reason: "An entity name is not supported.", line: number) }
                declare(name)
                open = name
                continue
            }
            if MermaidSequence.validID(line) { declare(line); continue }
            guard let relation = parseRelation(line) else {
                return .unsupported(reason: "This line is not supported.", line: number)
            }
            declare(relation.left)
            declare(relation.right)
            relations.append(relation)
        }
        guard sawHeader else { return .unsupported(reason: "This is not an ER diagram.", line: 0) }
        if open != nil { return .unsupported(reason: "An entity block is not closed.", line: lines.count) }
        let entities = order.map { ERDiagram.Entity(name: $0, attributes: attributes[$0] ?? []) }
        return .supported(ERDiagram(entities: entities, relations: relations))
    }

    /// `type name [PK, FK] ["comment"]`
    static func parseAttribute(_ line: String) -> ERDiagram.Attribute? {
        var rest = line
        var comment: String?
        if let quote = rest.firstIndex(of: "\"") {
            guard rest.hasSuffix("\""), rest.index(after: quote) < rest.endIndex else { return nil }
            let inner = rest[rest.index(after: quote)..<rest.index(before: rest.endIndex)]
            guard !inner.contains("\"") else { return nil }
            comment = String(inner)
            rest = String(rest[..<quote]).trimmingCharacters(in: .whitespaces)
        }
        let parts = rest.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard parts.count >= 2, MermaidSequence.validID(parts[0].replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "").replacingOccurrences(of: ",", with: "")),
              MermaidSequence.validID(parts[1]) else { return nil }
        let keys = parts.dropFirst(2).joined(separator: " ").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard keys.allSatisfy({ keyNames.contains($0) }) else { return nil }
        return .init(type: parts[0], name: parts[1], keys: keys, comment: comment)
    }

    /// `A ||--o{ B : label`
    static func parseRelation(_ line: String) -> ERDiagram.Relation? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        var label = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if label.hasPrefix("\""), label.hasSuffix("\""), label.count >= 2 { label = String(label.dropFirst().dropLast()) }
        guard !label.isEmpty else { return nil }
        let words = line[..<colon].split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard words.count == 3, MermaidSequence.validID(words[0]), MermaidSequence.validID(words[2]) else { return nil }
        let mark = words[1]
        guard mark.count == 6 else { return nil }
        let chars = Array(mark)
        let leftMark = String(chars[0..<2]), line2 = String(chars[2..<4]), rightMark = String(chars[4..<6])
        guard leftMarks.contains(leftMark), rightMarks.contains(rightMark), line2 == "--" || line2 == ".." else { return nil }
        return .init(left: words[0], leftMark: leftMark, right: words[2], rightMark: rightMark, identifying: line2 == "--", label: label)
    }
}
