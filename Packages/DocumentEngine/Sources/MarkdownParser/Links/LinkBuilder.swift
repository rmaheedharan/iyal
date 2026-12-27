// FR-DOC-008: builds the text of a link to another file of the workspace, written the way the profile asks for
// (AC-DOC-004): relative, portable, inline `[text](path)`. Pure; no file access.

public enum LinkBuilder {
    /// The relative path from the document at workspace path `document` to the file at workspace path `target`
    /// (both without a leading "/"): `b.md`, `sub/b.md`, `../x/y.md`.
    public static func relativePath(from document: String, to target: String) -> String {
        let from = document.split(separator: "/", omittingEmptySubsequences: true).dropLast().map(String.init)
        let to = target.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var common = 0
        while common < from.count, common < to.count - 1, from[common] == to[common] { common += 1 }
        let ups = Array(repeating: "..", count: from.count - common)
        return (ups + to[common...]).joined(separator: "/")
    }

    /// `[label](destination)`. The destination is percent-encoded only where Markdown needs it (space, parentheses,
    /// angle brackets, `%`, `#`, `?`); other characters, Tamil letters included, stay as they are. The label drops
    /// brackets and line breaks. An empty label becomes the file name without its extension.
    public static func markdownLink(label: String, document: String, target: String, fragment: String? = nil) -> String {
        // Brackets are dropped, a line break becomes a space, and a backslash at the end would escape the closing bracket.
        var text = String(label.map { $0 == "\n" || $0 == "\r" ? " " : $0 }.filter { $0 != "[" && $0 != "]" })
        while text.hasSuffix("\\") { text.removeLast() }
        if text.trimmingASCIISpaces().isEmpty {
            let name = target.split(separator: "/").last.map(String.init) ?? target
            if let dot = name.lastIndex(of: "."), dot != name.startIndex { text = String(name[..<dot]) } else { text = name }
        }
        var path = relativePath(from: document, to: target)
        // A first part with a colon would read as a web scheme (`a:b.md`): `./` keeps it a path.
        if let first = path.split(separator: "/", omittingEmptySubsequences: false).first, first.contains(":") { path = "./" + path }
        var dest = encode(path)
        if let fragment, !fragment.isEmpty { dest += "#" + encode(fragment) }
        return "[\(text)](\(dest))"
    }

    /// Direction marks and zero-width characters can make a name read as another name. They are written as `%XX`.
    /// U+200C and U+200D stay: Tamil and other scripts need them inside words.
    static func isInvisible(_ ch: Unicode.Scalar) -> Bool {
        switch ch.value {
        case 0x200B, 0x200E, 0x200F, 0x202A...0x202E, 0x2060...0x2064, 0x2066...0x2069, 0x061C, 0x180E, 0xFEFF, 0x2028, 0x2029: return true
        default: return false
        }
    }

    static func encode(_ s: String) -> String {
        var out = ""
        for ch in s.unicodeScalars {
            switch ch {
            case " ": out += "%20"
            case "(": out += "%28"
            case ")": out += "%29"
            case "<": out += "%3C"
            case ">": out += "%3E"
            case "%": out += "%25"
            case "&": out += "%26"
            case "\\": out += "%5C"
            case "#": out += "%23"
            case "?": out += "%3F"
            case _ where isInvisible(ch):
                for byte in String(ch).utf8 { out += "%" + String(byte, radix: 16, uppercase: true).leftPadded(2) }
            default:
                if ch.value < 0x20 || ch.value == 0x7F { out += "%" + String(ch.value, radix: 16, uppercase: true).leftPadded(2) } else { out.unicodeScalars.append(ch) }
            }
        }
        return out
    }
}

private extension String {
    func leftPadded(_ n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
