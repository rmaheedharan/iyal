// R4-UI-3 (FR-DOC-006, AC-DOC-011): the Markdown text of a table of contents, built from a document's headings. Pure: it reads text and
// gives text; it changes nothing. The menu command that types it at the caret is a follow-up.
//
// Rules:
//   - Headings of levels 2 to 4 are listed (level 1 is the title). Headings in code fences and in front matter are not headings.
//   - Each line is a link `[Title](#anchor)`. The anchors are the ones the preview and the HTML export use (`PreviewAnchors`): the
//     same title twice gives `#setup` and `#setup-1`. Every heading of the document is numbered, also the levels that are not listed,
//     so the anchors match what the preview shows.
//   - A level below another is indented by two spaces. The shallowest level that is listed is the top of the list.
//   - The title is plain text: marks like `*` and `` ` `` are removed, and brackets are escaped so they cannot break the link.
//   - A heading whose anchor would be empty (only a symbol) is listed as plain text, not as a broken link.
//   - No headings in range gives an empty string.
import Foundation

enum TableOfContentsBuilder {
    static let defaultLevels = 2...4

    static func build(from text: String, levels: ClosedRange<Int> = defaultLevels) -> String {
        let items = DocumentOutline.items(in: text)
        guard !items.isEmpty else { return "" }
        let anchors = anchorList(for: items)
        let listed = zip(items, anchors).filter { levels.contains($0.0.level) }
        guard let top = listed.map({ $0.0.level }).min() else { return "" }
        var lines: [String] = []
        for (item, anchor) in listed {
            let title = escaped(PreviewAnchors.stripInlineMarks(item.title).trimmingCharacters(in: .whitespacesAndNewlines))
            let indent = String(repeating: "  ", count: item.level - top)
            let label = title.isEmpty ? "(untitled)" : title
            lines.append(anchor.isEmpty ? "\(indent)- \(label)" : "\(indent)- [\(label)](#\(anchor))")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The anchor of every heading in order: a repeated title gets `-1`, `-2` ... and a generated name that is taken is numbered on.
    static func anchorList(for items: [OutlineItem]) -> [String] {
        var seen: [String: Int] = [:]
        var used = Set<String>()
        var result: [String] = []
        for item in items {
            let base = PreviewAnchors.slug(PreviewAnchors.stripInlineMarks(item.title))
            var count = seen[base, default: 0]
            var key = count == 0 ? base : "\(base)-\(count)"
            while used.contains(key) { count += 1; key = "\(base)-\(count)" }
            seen[base] = count + 1
            used.insert(key)
            result.append(key)
        }
        return result
    }

    private static func escaped(_ title: String) -> String {
        var out = ""
        for ch in title {
            if ch == "[" || ch == "]" || ch == "\\" { out.append("\\") }
            out.append(ch)
        }
        return out
    }
}
