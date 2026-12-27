// PREVIEW-10 (FR-DOC-005, GitHub compatible text): `:tada:` shows as the emoji in the preview and the exports.
//
// Display only: the file is never changed. Code spans are left alone, and a shortcode that is not in the table stays as
// typed. Foundation only, so the tests run on Linux.
import Foundation

enum EmojiShortcodes {
    static let table: [String: String] = [
        "smile": "\u{1F604}", "smiley": "\u{1F603}", "grin": "\u{1F601}", "laughing": "\u{1F606}", "joy": "\u{1F602}",
        "wink": "\u{1F609}", "blush": "\u{1F60A}", "heart_eyes": "\u{1F60D}", "sunglasses": "\u{1F60E}",
        "thinking": "\u{1F914}", "neutral_face": "\u{1F610}", "cry": "\u{1F622}", "sob": "\u{1F62D}",
        "scream": "\u{1F631}", "angry": "\u{1F620}", "sweat_smile": "\u{1F605}", "slightly_smiling_face": "\u{1F642}",
        "+1": "\u{1F44D}", "thumbsup": "\u{1F44D}", "-1": "\u{1F44E}", "thumbsdown": "\u{1F44E}", "clap": "\u{1F44F}",
        "wave": "\u{1F44B}", "pray": "\u{1F64F}", "ok_hand": "\u{1F44C}", "muscle": "\u{1F4AA}", "raised_hands": "\u{1F64C}",
        "eyes": "\u{1F440}", "heart": "\u{2764}\u{FE0F}", "broken_heart": "\u{1F494}", "sparkles": "\u{2728}",
        "star": "\u{2B50}", "fire": "\u{1F525}", "tada": "\u{1F389}", "rocket": "\u{1F680}", "zap": "\u{26A1}",
        "bulb": "\u{1F4A1}", "bug": "\u{1F41B}", "warning": "\u{26A0}\u{FE0F}", "x": "\u{274C}",
        "white_check_mark": "\u{2705}", "heavy_check_mark": "\u{2714}\u{FE0F}", "question": "\u{2753}",
        "exclamation": "\u{2757}", "no_entry": "\u{26D4}", "information_source": "\u{2139}\u{FE0F}",
        "memo": "\u{1F4DD}", "pencil": "\u{1F4DD}", "book": "\u{1F4D6}", "books": "\u{1F4DA}", "bookmark": "\u{1F516}",
        "link": "\u{1F517}", "lock": "\u{1F512}", "key": "\u{1F511}", "mag": "\u{1F50D}", "bell": "\u{1F514}",
        "calendar": "\u{1F4C5}", "clock": "\u{1F570}\u{FE0F}", "hourglass": "\u{231B}", "package": "\u{1F4E6}",
        "wrench": "\u{1F527}", "hammer": "\u{1F528}", "gear": "\u{2699}\u{FE0F}", "computer": "\u{1F4BB}",
        "iphone": "\u{1F4F1}", "email": "\u{1F4E7}", "pushpin": "\u{1F4CC}", "paperclip": "\u{1F4CE}",
        "art": "\u{1F3A8}", "chart_with_upwards_trend": "\u{1F4C8}", "trophy": "\u{1F3C6}", "dart": "\u{1F3AF}",
        "coffee": "\u{2615}", "pizza": "\u{1F355}", "apple": "\u{1F34E}", "cake": "\u{1F370}",
        "sun": "\u{2600}\u{FE0F}", "cloud": "\u{2601}\u{FE0F}", "rainbow": "\u{1F308}", "snowflake": "\u{2744}\u{FE0F}",
        "earth_asia": "\u{1F30F}", "evergreen_tree": "\u{1F332}", "seedling": "\u{1F331}", "flower": "\u{1F33C}",
        "dog": "\u{1F436}", "cat": "\u{1F431}", "bird": "\u{1F426}", "turtle": "\u{1F422}",
        "arrow_right": "\u{27A1}\u{FE0F}", "arrow_left": "\u{2B05}\u{FE0F}", "arrow_up": "\u{2B06}\u{FE0F}",
        "arrow_down": "\u{2B07}\u{FE0F}", "recycle": "\u{267B}\u{FE0F}", "construction": "\u{1F6A7}",
        "100": "\u{1F4AF}",
    ]

    static let maxUnits = 200_000

    /// Inline Markdown with each known `:name:` replaced by its emoji. Text inside code spans is not touched.
    static func replacing(in text: String) -> String {
        guard text.contains(":"), text.utf16.count <= maxUnits else { return text }
        let c = Array(text)
        var out = ""
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch == "`" {
                var run = 0
                while i + run < c.count, c[i + run] == "`" { run += 1 }
                // Copy the span as it is, up to the closing run of the same length (or the rest of the text).
                var j = i + run
                var end = c.count
                while j < c.count {
                    if c[j] == "`" {
                        var r = 0
                        while j + r < c.count, c[j + r] == "`" { r += 1 }
                        if r == run { end = j + r; break }
                        j += r
                    } else { j += 1 }
                }
                out += String(c[i..<end]); i = end; continue
            }
            // A link destination `](...)` and an autolink `<...>` are copied as they are.
            if ch == "]", i + 1 < c.count, c[i + 1] == "(" {
                var depth = 0
                var j = i + 1
                while j < c.count {
                    if c[j] == "\\" { j += 2; continue }
                    if c[j] == "(" { depth += 1 } else if c[j] == ")" { depth -= 1; if depth == 0 { break } }
                    j += 1
                }
                let end = min(j + 1, c.count)
                out += String(c[i..<end]); i = end; continue
            }
            if ch == "<", let close = c[i..<min(i + 2_000, c.count)].firstIndex(of: ">"), !c[i..<close].contains(where: { $0.isWhitespace }) {
                out += String(c[i...close]); i = close + 1; continue
            }
            if ch == "\\", i + 1 < c.count { out.append(ch); out.append(c[i + 1]); i += 2; continue }
            if ch == ":" {
                var j = i + 1
                while j < c.count, j - i <= 40, isNameCharacter(c[j]) { j += 1 }
                if j < c.count, c[j] == ":", j > i + 1, let emoji = table[String(c[(i + 1)..<j]).lowercased()] {
                    out += emoji; i = j + 1; continue
                }
            }
            out.append(ch); i += 1
        }
        return out
    }

    private static func isNameCharacter(_ ch: Character) -> Bool {
        ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "+" || ch == "-")
    }
}
