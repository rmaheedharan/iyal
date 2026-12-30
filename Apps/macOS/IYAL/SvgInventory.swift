// R3-VIS-5 (AC-SVG-004): a list of the elements of an SVG file, each one marked "editable" (the editor may change it) or
// "kept, not editable" (the editor must keep it exactly as written). Used later by the SVG editor so that an unrelated edit
// never deletes something it does not understand. It reads the text only and never changes a byte. Foundation only.
import Foundation

struct SvgInventory: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        /// The element name as written (`rect`, `svg:rect`, `inkscape:foo`).
        let name: String
        let isEditable: Bool
        /// The place among all the start tags, counting from 0.
        let index: Int
    }

    /// The elements the editor can change.
    static let editableNames: Set<String> = ["rect", "circle", "ellipse", "line", "path", "text", "g"]
    static let maxElements = 20_000

    let items: [Item]
    /// True when the list stopped at `maxElements`.
    let isTruncated: Bool

    var editableCount: Int { items.filter(\.isEditable).count }
    var keptCount: Int { items.count - editableCount }

    /// How many elements of each name, sorted by name (so the same text always gives the same list).
    var counts: [(name: String, count: Int)] {
        var table: [String: Int] = [:]
        for item in items { table[item.name, default: 0] += 1 }
        return table.keys.sorted().map { ($0, table[$0] ?? 0) }
    }

    static func == (lhs: SvgInventory, rhs: SvgInventory) -> Bool { lhs.items == rhs.items && lhs.isTruncated == rhs.isTruncated }

    static func read(_ source: String) -> SvgInventory {
        let s = Array(source.unicodeScalars)
        var items: [Item] = []
        var i = 0
        var truncated = false

        // The markers are made once. (Made again for every position they made a big comment very slow.)
        func has(_ t: [Unicode.Scalar], at index: Int) -> Bool {
            guard index + t.count <= s.count else { return false }
            for k in 0..<t.count where s[index + k] != t[k] { return false }
            return true
        }
        func skip(past marker: [Unicode.Scalar], from index: Int) -> Int {
            var k = index
            while k < s.count {
                if has(marker, at: k) { return k + marker.count }
                k += 1
            }
            return s.count
        }
        let commentOpen = Array("<!--".unicodeScalars), commentClose = Array("-->".unicodeScalars)
        let cdataOpen = Array("<![CDATA[".unicodeScalars), cdataClose = Array("]]>".unicodeScalars)
        let piOpen = Array("<?".unicodeScalars), piClose = Array("?>".unicodeScalars)
        let declOpen = Array("<!".unicodeScalars), closeTagOpen = Array("</".unicodeScalars), gt = Array(">".unicodeScalars)

        while i < s.count {
            guard s[i] == "<" else { i += 1; continue }
            if has(commentOpen, at: i) { i = skip(past: commentClose, from: i + 4); continue }
            if has(cdataOpen, at: i) { i = skip(past: cdataClose, from: i + 9); continue }
            if has(piOpen, at: i) { i = skip(past: piClose, from: i + 2); continue }
            if has(declOpen, at: i) { i = skip(past: gt, from: i + 2); continue }
            if has(closeTagOpen, at: i) { i = skip(past: gt, from: i + 2); continue }
            // A start tag: read the name.
            var k = i + 1
            var name = ""
            while k < s.count, s[k] != ">", s[k] != "/", !(s[k].properties.isWhitespace) {
                name.unicodeScalars.append(s[k])
                k += 1
            }
            guard !name.isEmpty else { i += 1; continue }
            if items.count >= maxElements { truncated = true; break }
            items.append(Item(name: name, isEditable: editableNames.contains(name), index: items.count))
            // Skip the attributes, keeping quoted values whole (a `>` inside quotes does not end the tag).
            var quote: Unicode.Scalar?
            while k < s.count {
                let c = s[k]
                if let q = quote {
                    if c == q { quote = nil }
                } else if c == "\"" || c == "'" {
                    quote = c
                } else if c == ">" {
                    k += 1
                    break
                }
                k += 1
            }
            i = k
            // The text of a script or style element is not markup: skip to its end tag.
            let lower = name.lowercased()
            if lower == "script" || lower == "style", !(k >= 2 && s[k - 2] == "/") {
                var end = k
                let endTag = Array("</\(name)".unicodeScalars)
                while end < s.count, !has(endTag, at: end) { end += 1 }
                i = end
            }
        }
        return SvgInventory(items: items, isTruncated: truncated)
    }
}
