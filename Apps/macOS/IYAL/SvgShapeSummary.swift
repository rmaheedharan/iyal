// R6-17 (FR-DIAG-005, AC-SVG-001): the list of simple shapes for the SVG inspector, one row per shape in file order:
// "Rectangle 40 x 20 at 10, 10". Read only. A `path` is listed as "Path (not editable)". A number with `px` is shown as
// the number; any other unit (`%`, `em`, `mm`) is shown as written. Built from the element inventory (R3-VIS-5).
import Foundation

enum SvgShapeSummary {
    struct Row: Equatable, Sendable {
        let index: Int
        let text: String
        let isEditable: Bool
    }

    static func rows(from source: String) -> [Row] {
        SvgInventory.read(source).items.compactMap { item in
            func value(_ name: String, default missing: String = "?") -> String { show(item.attributes[name], missing: missing) }
            switch item.name {
            case "rect":
                let rounded = item.attributes["rx"] != nil || item.attributes["ry"] != nil
                let corners = rounded ? ", rounded corners" : ""
                return Row(index: item.index, text: "Rectangle \(value("width")) x \(value("height")) at \(value("x", default: "0")), \(value("y", default: "0"))\(corners)", isEditable: true)
            case "circle":
                return Row(index: item.index, text: "Circle radius \(value("r")) at \(value("cx", default: "0")), \(value("cy", default: "0"))", isEditable: true)
            case "ellipse":
                return Row(index: item.index, text: "Ellipse \(value("rx")) x \(value("ry")) at \(value("cx", default: "0")), \(value("cy", default: "0"))", isEditable: true)
            case "line":
                return Row(index: item.index, text: "Line from \(value("x1", default: "0")), \(value("y1", default: "0")) to \(value("x2", default: "0")), \(value("y2", default: "0"))", isEditable: true)
            case "text":
                return Row(index: item.index, text: "Text at \(value("x", default: "0")), \(value("y", default: "0"))", isEditable: true)
            case "path":
                return Row(index: item.index, text: "Path (not editable)", isEditable: false)
            default:
                return nil
            }
        }
    }

    /// `40px` gives `40`; `50%` stays `50%`; a missing value gives `missing`.
    static func show(_ raw: String?, missing: String) -> String {
        guard let raw else { return missing }
        let text = raw.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return missing }
        if text.hasSuffix("px"), Double(text.dropLast(2).trimmingCharacters(in: .whitespaces)) != nil {
            return String(text.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        return text
    }
}
