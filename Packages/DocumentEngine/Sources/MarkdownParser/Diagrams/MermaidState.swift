// R7-14 (FR-DIAG-004, FR-DIAG-003; AC-DIAG-003): a read only reader for `stateDiagram-v2` blocks.
// Supported: states named in transitions `A --> B` or `A --> B : label`, with `[*]` as start (left) or end (right).
// Composite states (`state X {`), forks, notes, `direction`, descriptions and anything else make the WHOLE block
// unsupported. The source is never rewritten.
import Foundation

public struct StateDiagram: Sendable, Equatable {
    public struct Transition: Sendable, Equatable {
        public let from: String
        public let to: String
        public let label: String?
    }
    public let states: [String]
    public let transitions: [Transition]
    /// The states that `[*] --> X` starts.
    public let starts: [String]
    /// The states that `X --> [*]` ends.
    public let ends: [String]

    public var stateCount: Int { states.count }
    public var transitionCount: Int { transitions.count }
}

public enum MermaidStateResult: Sendable, Equatable {
    case supported(StateDiagram)
    case unsupported(reason: String, line: Int)
}

public enum MermaidState {
    public static let maxTransitions = 5_000

    public static func read(_ text: String) -> MermaidStateResult {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
        var states: [String] = []
        var transitions: [StateDiagram.Transition] = []
        var starts: [String] = []
        var ends: [String] = []
        var sawHeader = false

        func note(_ id: String) { if !states.contains(id) { states.append(id) } }

        for (offset, raw) in lines.enumerated() {
            let number = offset + 1
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            if !sawHeader {
                guard line == "stateDiagram-v2" || line == "stateDiagram" else {
                    return .unsupported(reason: "This is not a state diagram.", line: number)
                }
                sawHeader = true
                continue
            }
            guard let arrow = line.range(of: "-->") else {
                let word = line.split(separator: " ").first.map(String.init) ?? line
                return .unsupported(reason: "\u{201C}\(word)\u{201D} is not supported yet.", line: number)
            }
            let left = String(line[..<arrow.lowerBound]).trimmingCharacters(in: .whitespaces)
            var right = String(line[arrow.upperBound...]).trimmingCharacters(in: .whitespaces)
            var label: String?
            if let colon = right.firstIndex(of: ":") {
                let text = String(right[right.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                label = text.isEmpty ? nil : text
                right = String(right[..<colon]).trimmingCharacters(in: .whitespaces)
            }
            guard (left == "[*]" || MermaidSequence.validID(left)), (right == "[*]" || MermaidSequence.validID(right)),
                  !(left == "[*]" && right == "[*]") else {
                return .unsupported(reason: "This transition is not supported.", line: number)
            }
            guard transitions.count < maxTransitions else { return .unsupported(reason: "The diagram is too long.", line: number) }
            if left == "[*]" { if !starts.contains(right) { starts.append(right) } } else { note(left) }
            if right == "[*]" { if !ends.contains(left) { ends.append(left) } } else { note(right) }
            transitions.append(.init(from: left, to: right, label: label))
        }
        guard sawHeader else { return .unsupported(reason: "This is not a state diagram.", line: 0) }
        return .supported(StateDiagram(states: states, transitions: transitions, starts: starts, ends: ends))
    }
}
