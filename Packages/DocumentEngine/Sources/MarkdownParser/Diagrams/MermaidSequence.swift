// R6-16 (FR-DIAG-001, FR-DIAG-003; AC-DIAG-003, AC-DIAG-005): a read only reader for Mermaid `sequenceDiagram` blocks.
// Supported: `participant A`, `participant A as Alice`, `actor B`, messages with `->>`, `-->>`, `->`, `-->` and a text,
// and notes (`Note right of A: text`, `Note left of A: text`, `Note over A,B: text`). Comments (`%%`) and blank lines are
// fine. Anything else (`loop`, `alt`, `opt`, `par`, `activate`, `autonumber`, `box`, `rect`, ...) makes the WHOLE block
// unsupported: nothing is guessed, and the source is kept as it is. The reader never writes or rewrites source text.
import Foundation

public struct SequenceDiagram: Sendable, Equatable {
    public struct Participant: Sendable, Equatable {
        public let id: String
        public let label: String
        public let isActor: Bool
    }
    public enum Arrow: Sendable, Equatable { case solid, dashed }
    public struct Message: Sendable, Equatable {
        public let from: String
        public let to: String
        public let text: String
        public let arrow: Arrow
        /// True for `->>` and `-->>` (with a head), false for `->` and `-->`.
        public let hasHead: Bool
    }
    public struct Note: Sendable, Equatable {
        public enum Place: Sendable, Equatable { case leftOf, rightOf, over }
        public let place: Place
        public let participants: [String]
        public let text: String
    }

    public let participants: [Participant]
    public let messages: [Message]
    public let notes: [Note]

    public var participantCount: Int { participants.count }
    public var messageCount: Int { messages.count }
    public var noteCount: Int { notes.count }
}

public enum MermaidSequenceResult: Sendable, Equatable {
    case supported(SequenceDiagram)
    /// The whole block stays as source. `line` counts from 1 inside the block.
    case unsupported(reason: String, line: Int)
}

public enum MermaidSequence {
    public static let maxLines = 5_000

    public static func read(_ text: String) -> MermaidSequenceResult {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        guard lines.count <= maxLines else { return .unsupported(reason: "The diagram is too long.", line: 0) }
        var participants: [SequenceDiagram.Participant] = []
        var messages: [SequenceDiagram.Message] = []
        var notes: [SequenceDiagram.Note] = []
        var sawHeader = false

        func declare(_ id: String, label: String? = nil, isActor: Bool = false) {
            if let index = participants.firstIndex(where: { $0.id == id }) {
                if let label, participants[index].label == id {
                    participants[index] = .init(id: id, label: label, isActor: participants[index].isActor || isActor)
                }
            } else {
                participants.append(.init(id: id, label: label ?? id, isActor: isActor))
            }
        }

        for (offset, raw) in lines.enumerated() {
            let number = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if !sawHeader {
                guard line == "sequenceDiagram" else { return .unsupported(reason: "This is not a sequence diagram.", line: number) }
                sawHeader = true
                continue
            }
            if let (kind, rest) = keyword(line, ["participant", "actor"]) {
                let (id, label) = splitAs(rest)
                guard validID(id) else { return .unsupported(reason: "A name is not supported.", line: number) }
                declare(id, label: label, isActor: kind == "actor")
                continue
            }
            if let (_, rest) = keyword(line, ["Note", "note"]) {
                guard let note = parseNote(rest) else { return .unsupported(reason: "This note is not supported.", line: number) }
                for id in note.participants { declare(id) }
                notes.append(note)
                continue
            }
            if let message = parseMessage(line) {
                declare(message.from)
                declare(message.to)
                messages.append(message)
                continue
            }
            let word = line.split(separator: " ").first.map(String.init) ?? line
            return .unsupported(reason: "\u{201C}\(word)\u{201D} is not supported yet.", line: number)
        }
        guard sawHeader else { return .unsupported(reason: "This is not a sequence diagram.", line: 0) }
        return .supported(SequenceDiagram(participants: participants, messages: messages, notes: notes))
    }

    // MARK: Pieces

    private static func keyword(_ line: String, _ words: [String]) -> (String, String)? {
        for word in words where line.hasPrefix(word + " ") {
            return (word, String(line.dropFirst(word.count + 1)).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }

    /// `A as Alice` gives ("A", "Alice").
    private static func splitAs(_ text: String) -> (String, String?) {
        if let range = text.range(of: " as ") {
            let id = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let label = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            return (id, label.isEmpty ? nil : label)
        }
        return (text, nil)
    }

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.unicodeScalars.allSatisfy { $0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "_" || $0 == "-" || $0.properties.generalCategory == .nonspacingMark || $0.properties.generalCategory == .spacingMark || $0.properties.generalCategory == .enclosingMark }
    }

    private static let arrows: [(String, SequenceDiagram.Arrow, Bool)] = [
        ("-->>", .dashed, true), ("->>", .solid, true), ("-->", .dashed, false), ("->", .solid, false),
    ]

    private static func parseMessage(_ line: String) -> SequenceDiagram.Message? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let head = String(line[..<colon])
        let text = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        for (mark, style, hasHead) in arrows {
            if let range = head.range(of: mark) {
                let from = String(head[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let to = String(head[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                guard validID(from), validID(to) else { return nil }
                return .init(from: from, to: to, text: text, arrow: style, hasHead: hasHead)
            }
        }
        return nil
    }

    private static func parseNote(_ rest: String) -> SequenceDiagram.Note? {
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let head = String(rest[..<colon]).trimmingCharacters(in: .whitespaces)
        let text = String(rest[rest.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        let places: [(String, SequenceDiagram.Note.Place)] = [("left of ", .leftOf), ("right of ", .rightOf), ("over ", .over)]
        for (prefix, place) in places where head.hasPrefix(prefix) {
            let ids = head.dropFirst(prefix.count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard !ids.isEmpty, ids.count <= (place == .over ? 2 : 1), ids.allSatisfy(validID) else { return nil }
            return .init(place: place, participants: ids, text: text)
        }
        return nil
    }
}
