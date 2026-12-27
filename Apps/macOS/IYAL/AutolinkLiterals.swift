// PREVIEW-11 (FR-DOC-005, GitHub compatible text): a bare web address in text becomes a link in the preview and exports.
//
// Display only: the file is never changed. `https://example.org/a` and `www.example.org` are turned into `<...>`
// autolinks before the inline text is read. Code spans, link addresses `](...)`, `<...>` autolinks and backslash
// escapes are left alone. Only http and https are linked (`www.` gets `https://`). Foundation only, so the tests run on
// Linux.
import Foundation

enum AutolinkLiterals {
    static let maxUnits = 20_000  // longer text is left unlinked (hostile input cannot make the scans slow)
    static let maxAddressLength = 2_000

    /// Inline Markdown with each bare web address wrapped as `<address>` (or `[www...](https://www...)`).
    static func linking(_ text: String) -> String {
        guard text.utf16.count <= maxUnits, text.contains("://") || text.lowercased().contains("www.") else { return text }
        let c = Array(text)
        var out = ""
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch == "`" {
                var run = 0
                while i + run < c.count, c[i + run] == "`" { run += 1 }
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
            // A whole link `[text](address)` is copied as it is, so an address in its text is not linked twice.
            if ch == "[", let end = linkEnd(c, from: i) {
                out += String(c[i..<end]); i = end; continue
            }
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
            if ch == "<", let close = c[i..<min(i + maxAddressLength, c.count)].firstIndex(of: ">"),
               !c[i..<close].contains(where: { $0.isWhitespace }) {
                out += String(c[i...close]); i = close + 1; continue
            }
            if ch == "\\", i + 1 < c.count { out.append(ch); out.append(c[i + 1]); i += 2; continue }
            if startsAddress(c, at: i), let end = addressEnd(c, from: i) {
                let address = String(c[i..<end])
                let lower = address.lowercased()
                // Always the `<...>` form: no brackets or marks of the address can open a link of their own.
                out += lower.hasPrefix("www.") ? "<https://\(address)>" : "<\(address)>"
                i = end; continue
            }
            out.append(ch); i += 1
        }
        return out
    }

    /// The index after `[text](address)` that starts at `i`, or nil when it is not a link. Looks at most 2,000 characters ahead.
    private static func linkEnd(_ c: [Character], from i: Int) -> Int? {
        let limit = min(c.count, i + maxAddressLength)
        var depth = 0
        var j = i
        while j < limit {
            if c[j] == "\\" { j += 2; continue }
            if c[j] == "[" { depth += 1 } else if c[j] == "]" {
                depth -= 1
                if depth == 0 { break }
            }
            j += 1
        }
        guard j + 1 < limit, c[j] == "]", c[j + 1] == "(" else { return nil }
        var paren = 0
        var k = j + 1
        while k < limit {
            if c[k] == "\\" { k += 2; continue }
            if c[k] == "(" { paren += 1 } else if c[k] == ")" {
                paren -= 1
                if paren == 0 { return k + 1 }
            }
            k += 1
        }
        return nil
    }

    /// True when an address starts here: `http://`, `https://` or `www.`, not in the middle of a word.
    private static func startsAddress(_ c: [Character], at i: Int) -> Bool {
        guard c[i] == "h" || c[i] == "H" || c[i] == "w" || c[i] == "W" else { return false }
        if i > 0 {
            let before = c[i - 1]
            if before.isLetter || before.isNumber || before == "/" || before == "@" || before == "." || before == "=" { return false }
        }
        return hasPrefix(c, at: i, "https://") || hasPrefix(c, at: i, "http://") || hasPrefix(c, at: i, "www.")
    }

    private static func hasPrefix(_ c: [Character], at i: Int, _ prefix: String) -> Bool {
        let p = Array(prefix)
        guard i + p.count < c.count else { return false }
        for k in 0..<p.count where Character(c[i + k].lowercased()) != p[k] { return false }
        return true
    }

    /// The end of the address that starts at `i` (nil when nothing useful follows the scheme).
    private static func addressEnd(_ c: [Character], from i: Int) -> Int? {
        var j = i
        let limit = min(c.count, i + maxAddressLength)
        while j < limit, !c[j].isWhitespace, c[j] != "<", c[j] != ">" { j += 1 }
        if j == limit, j < c.count, !c[j].isWhitespace { return nil }
        // Trailing punctuation belongs to the sentence. A `)` or `]` stays only when the address has its own opener.
        // The brackets are counted once and kept up to date as characters are cut off.
        var opens = 0, closes = 0, squareOpens = 0, squareCloses = 0
        for ch in c[i..<j] {
            switch ch {
            case "(": opens += 1
            case ")": closes += 1
            case "[": squareOpens += 1
            case "]": squareCloses += 1
            default: break
            }
        }
        while j > i {
            let last = c[j - 1]
            if ".,:;!?'\"*_~".contains(last) { j -= 1; continue }
            if last == ")", closes > opens { closes -= 1; j -= 1; continue }
            if last == "]", squareCloses > squareOpens { squareCloses -= 1; j -= 1; continue }
            break
        }
        // Needs a host: at least one character after the scheme (or after `www.`).
        let body = String(c[i..<j])
        let lower = body.lowercased()
        let hostStart = lower.hasPrefix("www.") ? 4 : (lower.hasPrefix("https://") ? 8 : 7)
        guard body.count > hostStart, body.dropFirst(hostStart).first.map({ $0.isLetter || $0.isNumber }) == true else { return nil }
        return j
    }
}
