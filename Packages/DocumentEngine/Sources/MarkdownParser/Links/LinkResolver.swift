// FR-DOC-008: turns a link destination into what it points at, using workspace-relative paths only.
// No file system access: the caller says which files exist. Paths use "/" and have no leading "/".

/// What a link destination points at.
public enum LinkTarget: Sendable, Equatable {
    /// A web address, mail address or any other scheme; not checked.
    case external
    /// A heading or anchor in the same document (`#name`). The name is percent-decoded.
    case anchor(String)
    /// A workspace path (normalised, no `.` or `..`), with an optional percent-decoded `#fragment`.
    case path(String, fragment: String?)
    /// A relative path that climbs above the workspace root.
    case outsideWorkspace
    /// Nothing to check (empty destination).
    case empty
}

public enum LinkResolver {
    /// Resolves `destination` as written in the document at workspace path `document` (for example `notes/a.md`).
    /// A leading "/" means the workspace root, as on GitHub. Query strings are dropped.
    public static func resolve(_ destination: String, from document: String) -> LinkTarget {
        let dest = destination.trimmingASCIISpaces()
        if dest.isEmpty { return .empty }
        if hasScheme(dest) || dest.hasPrefix("//") { return .external }
        var path = dest
        var fragment: String?
        if let hash = path.firstIndex(of: "#") {
            fragment = decode(String(path[path.index(after: hash)...]))
            path = String(path[..<hash])
        }
        if let q = path.firstIndex(of: "?") { path = String(path[..<q]) }
        if path.isEmpty { return fragment.map { .anchor($0) } ?? .empty }
        path = decode(path)
        var parts: [Substring] = []
        if !path.hasPrefix("/") {
            parts = document.split(separator: "/", omittingEmptySubsequences: true).dropLast()
        }
        for piece in path.split(separator: "/", omittingEmptySubsequences: true) {
            if piece == "." { continue }
            if piece == ".." {
                if parts.isEmpty { return .outsideWorkspace }
                parts.removeLast()
            } else { parts.append(piece) }
        }
        if parts.isEmpty { return fragment.map { .anchor($0) } ?? .empty }
        return .path(parts.joined(separator: "/"), fragment: fragment)
    }

    /// `scheme:` with a scheme of letters, digits, `+`, `-`, `.` that starts with a letter, at least 2 characters long
    /// (so `C:\\` style drive letters and `a:b` stay out of the way only when 1 letter long).
    static func hasScheme(_ s: String) -> Bool {
        var count = 0
        for c in s.utf8 {
            if c == 0x3A { return count >= 2 }
            let letter = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)
            let other = (c >= 0x30 && c <= 0x39) || c == 0x2B || c == 0x2D || c == 0x2E
            if count == 0 ? !letter : !(letter || other) { return false }
            count += 1
        }
        return false
    }

    /// Percent-decoding; text that is not valid UTF-8 after decoding stays as written.
    static func decode(_ s: String) -> String {
        var bytes: [UInt8] = []
        let u = Array(s.utf8)
        var i = 0
        while i < u.count {
            if u[i] == 0x25, i + 2 < u.count + 0, let h = hex(u[i + 1]), let l = hex(u[i + 2]) {
                bytes.append(h << 4 | l); i += 3
            } else { bytes.append(u[i]); i += 1 }
        }
        return String(validating: bytes, as: UTF8.self) ?? s
    }

    private static func hex(_ c: UInt8) -> UInt8? {
        switch c {
        case 0x30...0x39: return c - 0x30
        case 0x41...0x46: return c - 0x41 + 10
        case 0x61...0x66: return c - 0x61 + 10
        default: return nil
        }
    }
}

/// Heading anchors as GitHub makes them (FR-EXP-002 profile): lower case, letters, marks, numbers, `-` and `_` kept,
/// spaces become `-`, other characters go; a repeated heading gets `-1`, `-2`.
public enum HeadingAnchors {
    /// The anchors of the document: ATX headings outside front matter and code, and `id=""` / `name=""` of HTML anchors.
    public static func anchors(in source: [UInt8]) -> Set<String> {
        let masked = LinkScanner.mask(source, codeSpans: false)
        var seen: [String: Int] = [:]
        var result = Set<String>()
        func add(_ heading: String) {
            let base = slug(plainText(heading.trimmingASCIISpaces()))
            let n = seen[base, default: 0]
            seen[base] = n + 1
            result.insert(n == 0 ? base : "\(base)-\(n)")
        }
        let lines: [[UInt8]] = masked.split(separator: 0x0A, omittingEmptySubsequences: false).map { raw in
            var l = Array(raw)
            while let last = l.last, last == 0x0D || last == 0x20 || last == 0x09 { l.removeLast() }
            return l
        }
        var paragraph: [String] = []   // the lines of the plain paragraph that may turn out to be a setext title
        for original in lines {
            let line = stripContainers(original)
            var i = 0
            while i < line.count, line[i] == 0x20, i < 3 { i += 1 }
            var hashes = 0
            while i + hashes < line.count, line[i + hashes] == 0x23 { hashes += 1 }
            if (1...6).contains(hashes), i + hashes == line.count || (i + hashes < line.count && (line[i + hashes] == 0x20 || line[i + hashes] == 0x09)) {
                var body = Array(line[(i + hashes)...])
                while let l = body.last, l == 0x23 || l == 0x20 { body.removeLast() }  // closing hashes
                add(String(decoding: body, as: UTF8.self))
                paragraph.removeAll(keepingCapacity: true)
            } else if line.isEmpty {
                paragraph.removeAll(keepingCapacity: true)
            } else if !paragraph.isEmpty, isSetextUnderline(line) {
                // A title over `====` or `----`; the title may take several lines (LINKS-F8): they are one text.
                add(paragraph.joined(separator: " "))
                paragraph.removeAll(keepingCapacity: true)
            } else if isListOrRule(line) || (paragraph.isEmpty && original.prefix(while: { $0 == 0x20 }).count >= 4) {
                paragraph.removeAll(keepingCapacity: true)
            } else {
                paragraph.append(String(decoding: line, as: UTF8.self).trimmingASCIISpaces())
            }
            collectHTMLAnchors(original, into: &result)
        }
        return result
    }

    /// Takes off block-quote marks and one list marker at the start of a line, so a heading inside them is found.
    static func stripContainers(_ line: [UInt8]) -> [UInt8] {
        var i = 0
        func skipSpaces() { while i < line.count, line[i] == 0x20 { i += 1 } }
        skipSpaces()
        while i < line.count, line[i] == 0x3E { i += 1; skipSpaces() }
        let afterQuote = i
        if i < line.count, line[i] == 0x2D || line[i] == 0x2A || line[i] == 0x2B, i + 1 < line.count, line[i + 1] == 0x20 {
            i += 2
        } else {
            var d = i
            while d < line.count, line[d] >= 0x30, line[d] <= 0x39 { d += 1 }
            if d > i, d - i <= 9, d + 1 < line.count, line[d] == 0x2E || line[d] == 0x29, line[d + 1] == 0x20 { i = d + 2 }
        }
        if i == afterQuote && afterQuote == 0 { return line }
        return Array(line[i...])
    }

    private static func isSetextUnderline(_ l: [UInt8]) -> Bool {
        var s = l[...]
        while let f = s.first, f == 0x20 { s = s.dropFirst() }
        guard let c = s.first, c == 0x3D || c == 0x2D else { return false }
        return s.allSatisfy { $0 == c }
    }

    /// A list item or a rule (`---`, `***`) is not the first line of a setext heading.
    private static func isListOrRule(_ l: [UInt8]) -> Bool {
        guard let f = l.first(where: { $0 != 0x20 }) else { return true }
        if f == 0x2D || f == 0x2A || f == 0x2B || f == 0x5F { return true }
        return false
    }

    /// GitHub's slug of heading text.
    public static func slug(_ text: String) -> String {
        var out = ""
        for ch in text.lowercased().unicodeScalars {
            switch ch.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .nonspacingMark, .spacingMark, .enclosingMark, .decimalNumber, .letterNumber, .otherNumber, .connectorPunctuation:
                out.unicodeScalars.append(ch)
            case .dashPunctuation where ch == "-": out.unicodeScalars.append(ch)
            default:
                if ch == " " { out.append("-") }
            }
        }
        return out
    }

    /// Drops emphasis marks and code ticks and shows only the text of links and images.
    static func plainText(_ s: String) -> String {
        var out = ""
        var chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "[" || c == "!" && i + 1 < chars.count && chars[i + 1] == "[" {
                // Keep the label, drop `(destination)`.
                if c == "!" { i += 1 }
                if let close = chars[i...].firstIndex(of: "]"), close + 1 < chars.count, chars[close + 1] == "(",
                   let end = chars[close...].firstIndex(of: ")") {
                    out += String(chars[(i + 1)..<close])
                    i = end + 1
                    continue
                }
            }
            if c == "*" || c == "`" || c == "~" { i += 1; continue }
            if c == "_" {
                // An underscore at the edge of a word is an emphasis mark; inside a word (snake_case) it stays.
                let before = i > 0 ? chars[i - 1] : " ", after = i + 1 < chars.count ? chars[i + 1] : " "
                if !(before.isLetter || before.isNumber) || !(after.isLetter || after.isNumber) { i += 1; continue }
            }
            if c == "\\" , i + 1 < chars.count { out.append(chars[i + 1]); i += 2; continue }
            out.append(c)
            i += 1
        }
        chars.removeAll()
        return out
    }

    private static func collectHTMLAnchors(_ line: [UInt8], into set: inout Set<String>) {
        for key in [Array(" id=\"".utf8), Array(" name=\"".utf8)] {
            var i = 0
            while i + key.count < line.count {
                if line[i..<(i + key.count)].elementsEqual(key) {
                    var j = i + key.count
                    let s = j
                    while j < line.count, line[j] != 0x22 { j += 1 }
                    if j < line.count, j > s { set.insert(String(decoding: line[s..<j], as: UTF8.self)) }
                    i = j
                } else { i += 1 }
            }
        }
    }
}

extension String {
    func trimmingASCIISpaces() -> String {
        var u = Substring(self)
        while let f = u.first, f == " " || f == "\t" || f == "\n" || f == "\r" { u = u.dropFirst() }
        while let l = u.last, l == " " || l == "\t" || l == "\n" || l == "\r" { u = u.dropLast() }
        return String(u)
    }
}
