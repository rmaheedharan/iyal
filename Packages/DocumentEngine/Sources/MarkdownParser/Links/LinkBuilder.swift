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
        var text = label.filter { $0 != "[" && $0 != "]" && $0 != "\n" && $0 != "\r" }
        if text.trimmingASCIISpaces().isEmpty {
            let name = target.split(separator: "/").last.map(String.init) ?? target
            if let dot = name.lastIndex(of: "."), dot != name.startIndex { text = String(name[..<dot]) } else { text = name }
        }
        var dest = encode(relativePath(from: document, to: target))
        if let fragment, !fragment.isEmpty { dest += "#" + encode(fragment) }
        return "[\(text)](\(dest))"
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
            case "#": out += "%23"
            case "?": out += "%3F"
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
