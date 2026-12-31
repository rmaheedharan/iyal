// FR-DIAG-002, AC-DIAG-003, AC-DIAG-005, AC-DIAG-006 (MMD-1): writes a `FlowchartModel` as standard Mermaid.
//
// Two ways:
//   `preserving`: every line that was not changed (`isDirty == false`) is written exactly as it was read, with its own
//     indent and line ending; a changed line is written from the model. A model that was only read is written back byte
//     for byte (UXC-DIAG-01 DIAG-G03, S02).
//   `canonical`: one stable style: the header, then one statement per line with two spaces of indent, `\n` endings, links
//     as `-->|label|`. Lines that are not understood stay as they were written, in their place (AC-DIAG-006). Writing a
//     canonical text again after reading it changes nothing.
// No application-specific syntax is ever written (AC-DIAG-003).

import Foundation

public enum FlowchartSerializer {
    public static func preserving(_ model: FlowchartModel) -> String {
        var out = ""
        for statement in model.statements {
            if statement.isDirty, let text = text(of: statement, model: model) {
                out += statement.indent + text + statement.ending
            } else {
                out += statement.indent + statement.source + statement.ending
            }
        }
        return out
    }

    public static func canonical(_ model: FlowchartModel) -> String {
        var out = ""
        var wroteHeader = false
        for (i, statement) in model.statements.enumerated() {
            let last = i == model.statements.count - 1
            let ending = last ? statement.ending : (statement.ending.isEmpty ? "\n" : statement.ending)
            switch statement.kind {
            case .header:
                out += "flowchart \(model.direction.rawValue)" + normalized(ending)
                wroteHeader = true
            case .chain:
                out += "  " + (text(of: statement, model: model) ?? statement.source) + normalized(ending)
            case .unsupported:
                out += statement.indent + statement.source + ending
            }
        }
        if !wroteHeader { out = "flowchart \(model.direction.rawValue)\n" + out }
        return out
    }

    private static func normalized(_ ending: String) -> String { ending.isEmpty ? "" : "\n" }

    /// The text of one understood statement, written from the model (the header too, with the model's direction).
    static func text(of statement: FlowStatement, model: FlowchartModel) -> String? {
        switch statement.kind {
        case .header: return "\(model.keyword) \(model.direction.rawValue)"
        case .unsupported: return nil
        case .chain(let first, let steps):
            var s = node(first)
            for step in steps { s += " " + link(step.link) + " " + node(step.node) }
            return s
        }
    }

    static func node(_ ref: FlowNodeRef) -> String {
        guard let shape = ref.shape else { return ref.id }
        let marks = shape.marks
        return ref.id + marks.open + label(ref.label ?? ref.id) + marks.close
    }

    static func link(_ link: FlowLink) -> String {
        let token: String
        switch (link.style, link.head) {
        case (.solid, .arrow): token = "-->"
        case (.solid, .none): token = "---"
        case (.dotted, .arrow): token = "-.->"
        case (.dotted, .none): token = "-.-"
        case (.thick, .arrow): token = "==>"
        case (.thick, .none): token = "==="
        }
        guard let text = link.label else { return token }
        return token + "|" + label(text) + "|"
    }

    /// Plain text when it is safe in Mermaid, else in double quotes (a quote inside is written as `#quot;`).
    static func label(_ text: String) -> String {
        // Text that holds an entity as plain text (`#quot;`, `#35;`) is written in quotes with its `#` escaped, so it is read back as it was.
        let holdsEntity = text.contains("#quot;") || text.contains("#35;")
        let plain = !holdsEntity && !text.isEmpty && text.first != " " && text.last != " " && text.unicodeScalars.allSatisfy { scalar in
            if scalar.value > 0x7F { return !isInvisible(scalar) }
            switch scalar {
            case "a"..."z", "A"..."Z", "0"..."9", " ", "_", "-", ".", ",", ":", "!", "?", "'", "+", "*", "/", "%", "&", "=", "~", "@", "$", "^", "#": return true
            default: return false
            }
        }
        if plain { return text }
        let escaped = holdsEntity ? text.replacingOccurrences(of: "#", with: "#35;") : text
        return "\"" + escaped.replacingOccurrences(of: "\"", with: "#quot;") + "\""
    }

    /// Control, bidirectional and invisible characters are not left bare in a label.
    private static func isInvisible(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x80...0x9F, 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2064, 0x2066...0x2069, 0x061C, 0x180E, 0xFEFF, 0x2028, 0x2029: return true
        default: return false
        }
    }
}
