// R5-14 (FR-DOC-002, AC-DOC-005): the preview follows the editor caret. This file is the pure part: from the caret place
// and the text, which block of the preview to show. The block is the heading of the section the caret is in, found by
// the same anchors the preview and its `#section` links use, so a repeated title gets its own block. Before the first
// heading the answer is the top of the preview. Foundation only; it changes nothing.
import Foundation

enum PreviewSync {
    /// The index in `blocks` of the heading of the section that holds `caret` (UTF-16 offset in `text`), or 0 before the
    /// first heading. nil when the heading cannot be found in the preview (for example a heading the preview left out).
    static func blockIndex(caret: Int, text: String, blocks: [PreviewBlock]) -> Int? {
        let items = DocumentOutline.items(in: text)
        guard let current = items.lastIndex(where: { $0.location <= caret }) else { return blocks.isEmpty ? nil : 0 }
        // The anchor the preview gives this heading: the plain title as a slug, with `-1`, `-2` for a repeated title.
        let slug = PreviewAnchors.slug(PreviewAnchors.stripInlineMarks(items[current].title))
        let repeats = items[..<current].filter { PreviewAnchors.slug(PreviewAnchors.stripInlineMarks($0.title)) == slug }.count
        let anchor = repeats == 0 ? slug : "\(slug)-\(repeats)"
        return PreviewAnchors.index(of: blocks)[anchor]
    }

    /// Whether to scroll: not while the user scrolls the preview by hand, and not when the setting is off.
    static func shouldFollow(settingOn: Bool, userIsScrolling: Bool) -> Bool { settingOn && !userIsScrolling }
}
