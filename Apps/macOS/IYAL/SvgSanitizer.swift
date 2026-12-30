// SVG-1 (SVG-ALLOW-001, FR-DIAG-005, AC-SVG-001, AC-SVG-002, SEC-005, SEC-006): the safe allow-list for SVG preview.
// The SVG text is read by a small reader of our own, and a NEW svg text is written from only what is on the list: a
// short list of shapes, text and styles. Scripts, event handlers, links, other files, styles sheets, pictures and
// anything not on the list are left out of the picture. The file on disk is never changed: this only makes the text
// that the preview shows. Entities are never expanded to other text, so a hostile file cannot grow.
// Plain values only (no UI, no files), so it is tested on Linux.
import Foundation

enum SvgSanitizer {
    struct Result: Equatable, Sendable {
        /// The safe SVG text, or nil when the text is not an SVG or is over a limit (then nothing is shown).
        let svg: String?
        /// Names of the parts that were left out (elements as `<name>`, attributes as `name=`), at most `maxReported`.
        let removed: [String]
        /// How many parts were left out in all.
        let removedCount: Int
        /// Why nothing can be shown.
        let refusal: Refusal?
    }

    enum Refusal: Equatable, Sendable { case notSVG, tooBig, tooDeep, tooManyParts }

    static let maxBytes = 2 * 1024 * 1024
    static let maxDepth = 64
    static let maxElements = 20_000
    static let maxReported = 20

    static let elements: Set<String> = [
        "svg", "g", "defs", "title", "desc", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon",
        "text", "tspan", "linearGradient", "radialGradient", "stop", "clipPath",
    ]

    /// Attributes that hold plain numbers, words, lengths, colours, paths or transforms.
    static let attributes: Set<String> = [
        "id", "class", "x", "y", "width", "height", "cx", "cy", "r", "rx", "ry", "x1", "y1", "x2", "y2", "fx", "fy",
        "points", "d", "transform", "viewBox", "preserveAspectRatio", "version", "dx", "dy", "offset",
        "gradientUnits", "gradientTransform", "spreadMethod", "clipPathUnits", "pathLength",
        "fill", "fill-opacity", "fill-rule", "stroke", "stroke-width", "stroke-opacity", "stroke-linecap",
        "stroke-linejoin", "stroke-miterlimit", "stroke-dasharray", "stroke-dashoffset", "opacity",
        "stop-color", "stop-opacity", "clip-path", "clip-rule", "visibility", "display",
        "font-family", "font-size", "font-style", "font-weight", "text-anchor", "dominant-baseline",
        "letter-spacing", "text-decoration", "style", "xml:space",
    ]

    /// What a `style` attribute may set (the same short list of looks).
    static let styleProperties: Set<String> = [
        "fill", "fill-opacity", "fill-rule", "stroke", "stroke-width", "stroke-opacity", "stroke-linecap",
        "stroke-linejoin", "stroke-miterlimit", "stroke-dasharray", "stroke-dashoffset", "opacity",
        "stop-color", "stop-opacity", "font-family", "font-size", "font-style", "font-weight", "text-anchor",
        "dominant-baseline", "letter-spacing", "text-decoration", "visibility", "display",
    ]

    static func sanitize(_ source: String) -> Result {
        guard source.utf8.count <= maxBytes else { return refuse(.tooBig) }
        var reader = Reader(Array(source.unicodeScalars))
        return reader.run()
    }

    /// The one line under a picture when parts were left out (SVG-2); nil when nothing was left out.
    static func caption(for result: Result) -> String? {
        guard result.svg != nil, result.removedCount > 0 else { return nil }
        return "Some parts of this SVG are not shown: scripts, links, other files and anything not on the safe list are left out. The file is not changed."
    }

    /// The words when nothing can be shown.
    static func refusalText(_ why: Refusal) -> String {
        switch why {
        case .notSVG: return "This SVG can\u{2019}t be read."
        case .tooBig: return "This SVG is too big to show."
        case .tooDeep, .tooManyParts: return "This SVG is too complex to show safely."
        }
    }

    private static func refuse(_ why: Refusal) -> Result { Result(svg: nil, removed: [], removedCount: 0, refusal: why) }

    // MARK: values

    /// A value is plain when it holds no control characters, no reference to another place except `url(#name)`, and no
    /// script or data word. Entities are decoded first by the reader, so an escaped trick is seen as it is.
    static func isPlainValue(_ value: String) -> Bool {
        if value.unicodeScalars.contains(where: { $0.value < 32 && $0 != "\t" && $0 != "\n" && $0 != "\r" }) { return false }
        if value.count > 20_000 { return false }
        let lower = value.lowercased()
        for word in ["javascript:", "data:", "vbscript:", "@import", "expression(", "http:", "https:", "file:", "ftp:", "<", "\\", "/*"] where lower.contains(word) {
            return false
        }
        var rest = lower[...]
        while let range = rest.range(of: "url(") {
            let after = rest[range.upperBound...]
            guard let close = after.firstIndex(of: ")") else { return false }
            var inner = after[..<close].trimmingCharacters(in: .whitespaces)
            if (inner.hasPrefix("'") && inner.hasSuffix("'")) || (inner.hasPrefix("\"") && inner.hasSuffix("\"")), inner.count >= 2 {
                inner = String(inner.dropFirst().dropLast())
            }
            guard inner.hasPrefix("#"), inner.count > 1,
                  inner.dropFirst().allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." || $0 == ":" }) else { return false }
            rest = after[after.index(after: close)...]
        }
        return true
    }

    /// The `style` attribute kept to the allowed properties, each with a plain value. Empty when nothing is left.
    static func cleanStyle(_ style: String) -> (kept: String, droppedAny: Bool) {
        var kept: [String] = []
        var dropped = false
        for declaration in style.split(separator: ";", omittingEmptySubsequences: true) {
            let parts = declaration.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { dropped = true; continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            if styleProperties.contains(name), !value.isEmpty, isPlainValue(value), !value.contains("!") {
                kept.append("\(name):\(value)")
            } else {
                dropped = true
            }
        }
        return (kept.joined(separator: ";"), dropped)
    }

    static func escape(_ text: String, attribute: Bool) -> String {
        var out = ""
        for ch in text.unicodeScalars {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"" where attribute: out += "&quot;"
            default: out.unicodeScalars.append(ch)
            }
        }
        return out
    }

    // MARK: reader

    private struct Reader {
        let s: [Unicode.Scalar]
        var i = 0
        var out = ""
        var removed: [String] = []
        var removedNames = Set<String>()
        var removedCount = 0
        var elementCount = 0
        var stack: [String] = []
        /// Depth of the subtree that is being skipped (0 = not skipping).
        var skipDepth = 0
        var sawRoot = false
        var rootClosed = false

        init(_ scalars: [Unicode.Scalar]) { s = scalars }

        mutating func note(_ name: String) {
            removedCount += 1
            if removedNames.insert(name).inserted, removed.count < SvgSanitizer.maxReported { removed.append(name) }
        }

        func has(_ text: String, at index: Int) -> Bool {
            let t = Array(text.unicodeScalars)
            guard index + t.count <= s.count else { return false }
            for k in 0..<t.count where s[index + k] != t[k] { return false }
            return true
        }

        mutating func skip(to text: String) -> Bool {
            let t = Array(text.unicodeScalars)
            while i + t.count <= s.count {
                if has(text, at: i) { i += t.count; return true }
                i += 1
            }
            i = s.count
            return false
        }

        mutating func run() -> Result {
            while i < s.count {
                if s[i] == "<" {
                    if has("<!--", at: i) { i += 4; _ = skip(to: "-->"); continue }
                    if has("<![CDATA[", at: i) {
                        i += 9
                        let start = i
                        let found = skip(to: "]]>")
                        let end = found ? i - 3 : i
                        if skipDepth == 0, stack.last.map({ ["text", "tspan", "title", "desc"].contains($0) }) == true {
                            out += SvgSanitizer.escape(String(String.UnicodeScalarView(s[start..<end])), attribute: false)
                        }
                        continue
                    }
                    if has("<?", at: i) { i += 2; _ = skip(to: "?>"); continue }
                    if has("<!", at: i) {  // DOCTYPE and entity declarations are never read
                        note("<!DOCTYPE>")
                        skipDeclaration()
                        continue
                    }
                    if has("</", at: i) {
                        if let result = closeTag() { return result }
                        continue
                    }
                    if let result = openTag() { return result }
                } else {
                    let start = i
                    while i < s.count, s[i] != "<" { i += 1 }
                    if skipDepth == 0, let top = stack.last, ["text", "tspan", "title", "desc"].contains(top) {
                        let raw = String(String.UnicodeScalarView(s[start..<i]))
                        out += SvgSanitizer.escape(decodeEntities(raw), attribute: false)
                    }
                }
            }
            guard sawRoot, rootClosed else { return SvgSanitizer.refuse(.notSVG) }
            return Result(svg: out, removed: removed, removedCount: removedCount, refusal: nil)
        }

        /// A `<!DOCTYPE ... [ ... ]>` may hold `>` inside brackets.
        mutating func skipDeclaration() {
            var bracket = 0
            while i < s.count {
                if s[i] == "[" { bracket += 1 } else if s[i] == "]" { bracket = max(0, bracket - 1) } else if s[i] == ">" && bracket == 0 { i += 1; return }
                i += 1
            }
        }

        mutating func readName() -> String {
            let start = i
            while i < s.count, !(s[i] == " " || s[i] == "\t" || s[i] == "\n" || s[i] == "\r" || s[i] == ">" || s[i] == "/" || s[i] == "=") { i += 1 }
            return String(String.UnicodeScalarView(s[start..<i]))
        }

        mutating func skipSpace() { while i < s.count, s[i] == " " || s[i] == "\t" || s[i] == "\n" || s[i] == "\r" { i += 1 } }

        mutating func closeTag() -> Result? {
            i += 2
            let name = readName()
            while i < s.count, s[i] != ">" { i += 1 }
            i += 1
            guard let top = stack.last, top == name else { return SvgSanitizer.refuse(.notSVG) }  // not well formed
            stack.removeLast()
            if skipDepth > 0 {
                skipDepth -= 1
            } else {
                out += "</\(name)>"
                if stack.isEmpty { rootClosed = true; i = s.count }
            }
            return nil
        }

        mutating func openTag() -> Result? {
            i += 1
            let name = readName()
            guard !name.isEmpty else { return SvgSanitizer.refuse(.notSVG) }
            var attributes: [(String, String)] = []
            var selfClosing = false
            while true {
                skipSpace()
                guard i < s.count else { return SvgSanitizer.refuse(.notSVG) }
                if s[i] == ">" { i += 1; break }
                if s[i] == "/" { selfClosing = true; i += 1; continue }
                let attrName = readName()
                if attrName.isEmpty { return SvgSanitizer.refuse(.notSVG) }
                skipSpace()
                var value = ""
                if i < s.count, s[i] == "=" {
                    i += 1
                    skipSpace()
                    guard i < s.count, s[i] == "\"" || s[i] == "'" else { return SvgSanitizer.refuse(.notSVG) }
                    let quote = s[i]
                    i += 1
                    let start = i
                    while i < s.count, s[i] != quote { i += 1 }
                    guard i < s.count else { return SvgSanitizer.refuse(.notSVG) }
                    value = decodeEntities(String(String.UnicodeScalarView(s[start..<i])))
                    i += 1
                }
                attributes.append((attrName, value))
            }
            elementCount += 1
            if elementCount > SvgSanitizer.maxElements { return SvgSanitizer.refuse(.tooManyParts) }
            if stack.count >= SvgSanitizer.maxDepth { return SvgSanitizer.refuse(.tooDeep) }
            if rootClosed { return nil }
            if !sawRoot {
                guard name == "svg" else { return SvgSanitizer.refuse(.notSVG) }
                sawRoot = true
            }
            let allowed = skipDepth == 0 && SvgSanitizer.elements.contains(name) && (stack.isEmpty ? name == "svg" : true)
            if skipDepth > 0 {
                if !selfClosing { stack.append(name); skipDepth += 1 }
                return nil
            }
            if !allowed {
                note("<\(name)>")
                if !selfClosing { stack.append(name); skipDepth = 1 }
                return nil
            }
            out += "<\(name)"
            if name == "svg" && stack.isEmpty { out += " xmlns=\"http://www.w3.org/2000/svg\"" }
            for (attr, value) in attributes {
                if attr == "xmlns" || attr.hasPrefix("xmlns:") { continue }  // the namespace is written by us
                guard SvgSanitizer.attributes.contains(attr) else { note("\(attr)="); continue }
                if attr == "style" {
                    let cleaned = SvgSanitizer.cleanStyle(value)
                    if cleaned.droppedAny { note("style=") }
                    if !cleaned.kept.isEmpty { out += " style=\"\(SvgSanitizer.escape(cleaned.kept, attribute: true))\"" }
                    continue
                }
                guard SvgSanitizer.isPlainValue(value) else { note("\(attr)="); continue }
                out += " \(attr)=\"\(SvgSanitizer.escape(value, attribute: true))\""
            }
            if selfClosing {
                out += "/>"
                if stack.isEmpty { rootClosed = true; i = s.count }
            } else {
                out += ">"
                stack.append(name)
            }
            return nil
        }

        /// The five named entities and numeric references; any other name is left out (never looked up).
        func decodeEntities(_ text: String) -> String {
            guard text.contains("&") else { return text }
            var out = String.UnicodeScalarView()
            let scalars = Array(text.unicodeScalars)
            var k = 0
            while k < scalars.count {
                if scalars[k] == "&", let semi = scalars[k...].prefix(12).firstIndex(of: ";") {
                    let name = String(String.UnicodeScalarView(scalars[(k + 1)..<semi]))
                    var replacement: Unicode.Scalar?
                    switch name {
                    case "amp": replacement = "&"
                    case "lt": replacement = "<"
                    case "gt": replacement = ">"
                    case "quot": replacement = "\""
                    case "apos": replacement = "'"
                    default:
                        if name.hasPrefix("#x") || name.hasPrefix("#X"), let v = UInt32(name.dropFirst(2), radix: 16) { replacement = Unicode.Scalar(v) }
                        else if name.hasPrefix("#"), let v = UInt32(name.dropFirst()) { replacement = Unicode.Scalar(v) }
                    }
                    if let replacement { out.append(replacement) }
                    k = semi + 1
                    continue
                }
                out.append(scalars[k])
                k += 1
            }
            return String(out)
        }
    }
}
