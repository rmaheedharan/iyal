// R6-08 (FR-DOC-005, FR-DOC-007, AC-DOC-004): lists the images of a document that have no alt text (`![](a.png)`), each with its line,
// and a suggested alt text made from the file name, with the edit that would add it. Read only and pure: nothing is changed here; the
// caller may apply an `Edit` as a normal typed edit.
//
// Rules (checked by `ImageAltScannerTests`):
//   - Inline images `![alt](url "title")` and reference images `![alt][ref]` / `![alt][]` / `![alt]` is not listed (no target).
//     An alt that is empty or only blanks counts as missing. Any other alt is fine, whatever the title says.
//   - Not inside front matter, fenced code, indented code or an inline code span; `\![](x)` (an escaped mark) is not an image.
//   - The suggestion comes from the last part of the address: no folders, no query or `#`, no extension, `%20` decoded, `-` and `_`
//     become spaces, blanks are squeezed. `images/My_Photo-1.png` gives `My Photo 1`. An address that gives nothing gives `image`.
//   - A line longer than `maxLineLength` is not read (no image in it is listed), so a hostile line cannot make the scan slow.
//   - Positions are UTF-16 offsets in the whole text (the unit of the editor); lines start at 1.

import Foundation

public enum ImageAltScanner {
    public struct Finding: Sendable, Equatable {
        /// 1-based line of the `![`.
        public let line: Int
        /// The address as written (`a.png`, `<my file.png>` without the angle brackets).
        public let url: String
        /// The alt text to put in.
        public let suggestedAlt: String
        /// Replacing this range (the empty or blank alt, inside the brackets) with `suggestedAlt` fixes the image.
        public let altRange: NSRange
    }

    /// Lines longer than this (UTF-16 units) are not read.
    public static let maxLineLength = 20_000

    public static func scan(_ text: String) -> [Finding] {
        let units = Array(text.utf16)
        var findings: [Finding] = []
        var lineStart = 0
        var lineNumber = 0
        var fence: (char: UInt16, length: Int)?
        var inFrontMatter = false
        var previousBlank = true
        var inList = false
        while lineStart <= units.count {
            var end = lineStart
            while end < units.count, units[end] != 10, units[end] != 13 { end += 1 }
            lineNumber += 1
            let line = Array(units[lineStart..<end])
            let next = (end + 1 < units.count && units[end] == 13 && units[end + 1] == 10) ? end + 2 : end + 1
            let base = lineStart
            defer { lineStart = next }
            let trimmed = String(decoding: line, as: UTF16.self).trimmingCharacters(in: .whitespaces)
            if lineNumber == 1, trimmed == "---" { inFrontMatter = true; if end >= units.count { break }; continue }
            if inFrontMatter {
                if trimmed == "---" || trimmed == "..." { inFrontMatter = false }
                if end >= units.count { break }
                continue
            }
            let indent = line.prefix { $0 == 32 }.count
            if indent <= 3, let marker = fenceMarker(line) {
                if let open = fence {
                    if marker.char == open.char, marker.length >= open.length, marker.rest.allSatisfy({ $0 == 32 || $0 == 9 }) { fence = nil }
                } else {
                    fence = (marker.char, marker.length)
                }
            } else if fence == nil {
                let startsList = isListItem(line)
                let indentedCode = indent >= 4 && !inList && previousBlank
                if !indentedCode { findings += images(in: line, base: base, lineNumber: lineNumber) }
                if startsList { inList = true } else if !trimmed.isEmpty, indent <= 3 { inList = false }
            }
            previousBlank = trimmed.isEmpty
            if end >= units.count { break }
        }
        return findings
    }

    /// The text with every suggested alt put in (all findings at once, from the end so earlier ranges stay right).
    public static func applyingAll(_ findings: [Finding], to text: String) -> String {
        var ns = text as NSString
        for f in findings.sorted(by: { $0.altRange.location > $1.altRange.location }) where NSMaxRange(f.altRange) <= ns.length {
            ns = ns.replacingCharacters(in: f.altRange, with: f.suggestedAlt) as NSString
        }
        return ns as String
    }

    /// The suggested alt text for an address.
    public static func suggestedAlt(forURL url: String) -> String {
        let lower = url.trimmingCharacters(in: .whitespaces).lowercased()
        if ["data:", "javascript:", "blob:"].contains(where: lower.hasPrefix) { return "image" }  // no file name in it, only content
        var name = url
        if let cut = name.firstIndex(where: { $0 == "?" || $0 == "#" }) { name = String(name[..<cut]) }
        name = String(name.split(separator: "/", omittingEmptySubsequences: true).last ?? "")
        name = name.removingPercentEncoding ?? name
        if let dot = name.lastIndex(of: "."), dot != name.startIndex { name = String(name[..<dot]) }
        name = name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        // The alt goes inside `![ ]`, so nothing in it may end or change the image: no brackets, backslash, angle brackets, backtick,
        // and no control character (a decoded `%0A` is a line break). Each becomes a space, and the spaces are squeezed.
        let unsafe: Set<Unicode.Scalar> = ["[", "]", "\\", "<", ">", "`", "\u{2028}", "\u{2029}"]
        var safe = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            let bad = unsafe.contains(scalar) || scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .format
            safe.append(bad || scalar == "\t" ? " " : scalar)
        }
        let squeezed = String(String(safe).split(separator: " ").joined(separator: " ").prefix(80))
        return squeezed.isEmpty ? "image" : squeezed
    }

    // MARK: one line

    private static func images(in line: [UInt16], base: Int, lineNumber: Int) -> [Finding] {
        // A line this long is not prose (minified data, pasted blobs). Reading it could take quadratic time, so it is left out.
        guard line.count <= maxLineLength else { return [] }
        var found: [Finding] = []
        var i = 0
        while i < line.count {
            let c = line[i]
            if c == 92 { i += 2; continue }  // a backslash escapes the next character
            if c == 96 {  // an inline code span
                var n = 0
                while i + n < line.count, line[i + n] == 96 { n += 1 }
                if let close = closingBackticks(line, from: i + n, count: n) { i = close + n } else { i += n }
                continue
            }
            guard c == 33, i + 1 < line.count, line[i + 1] == 91 else { i += 1; continue }
            // `![` … matching `]`
            let altStart = i + 2
            guard let altEnd = matchingBracket(line, from: altStart) else { i += 2; continue }
            let altIsBlank = String(decoding: line[altStart..<altEnd], as: UTF16.self).trimmingCharacters(in: .whitespaces).isEmpty
            let after = altEnd + 1
            if after < line.count, line[after] == 40, let (url, close) = destination(line, from: after + 1) {
                if altIsBlank, !url.isEmpty {
                    found.append(Finding(line: lineNumber, url: url, suggestedAlt: suggestedAlt(forURL: url),
                                         altRange: NSRange(location: base + altStart, length: altEnd - altStart)))
                }
                i = close + 1
            } else if after < line.count, line[after] == 91, let refEnd = matchingBracket(line, from: after + 1) {
                if altIsBlank {
                    let label = String(decoding: line[(after + 1)..<refEnd], as: UTF16.self).trimmingCharacters(in: .whitespaces)
                    // A reference image has no address in the line; the label is the best name there is.
                    found.append(Finding(line: lineNumber, url: label, suggestedAlt: suggestedAlt(forURL: label),
                                         altRange: NSRange(location: base + altStart, length: altEnd - altStart)))
                }
                i = refEnd + 1
            } else {
                i = altEnd + 1
            }
        }
        return found
    }

    private static func closingBackticks(_ line: [UInt16], from: Int, count: Int) -> Int? {
        var k = from
        while k < line.count {
            if line[k] == 96 {
                var m = 0
                while k + m < line.count, line[k + m] == 96 { m += 1 }
                if m == count { return k }
                k += m
            } else { k += 1 }
        }
        return nil
    }

    /// The index of the `]` that closes the bracket opened just before `from` (brackets inside nest; a backslash escapes).
    private static func matchingBracket(_ line: [UInt16], from: Int) -> Int? {
        var depth = 1
        var i = from
        while i < line.count {
            if line[i] == 92 { i += 2; continue }
            if line[i] == 91 { depth += 1 } else if line[i] == 93 { depth -= 1; if depth == 0 { return i } }
            i += 1
        }
        return nil
    }

    /// Reads `url`, `<url with spaces>` and an optional title up to the closing `)`. Returns the address and the index of `)`.
    private static func destination(_ line: [UInt16], from: Int) -> (String, Int)? {
        var i = from
        while i < line.count, line[i] == 32 || line[i] == 9 { i += 1 }
        var url: [UInt16] = []
        if i < line.count, line[i] == 60 {  // <...>
            i += 1
            while i < line.count, line[i] != 62 { url.append(line[i]); i += 1 }
            guard i < line.count else { return nil }
            i += 1
        } else {
            var depth = 0
            while i < line.count {
                let c = line[i]
                if c == 92, i + 1 < line.count { url.append(line[i + 1]); i += 2; continue }
                if c == 32 || c == 9 { break }
                if c == 40 { depth += 1 } else if c == 41 { if depth == 0 { break }; depth -= 1 }
                url.append(c)
                i += 1
            }
        }
        // An optional title, then `)`.
        while i < line.count, line[i] == 32 || line[i] == 9 { i += 1 }
        if i < line.count, line[i] == 34 || line[i] == 39 || line[i] == 40 {
            let open = line[i]
            let closer: UInt16 = open == 40 ? 41 : open
            i += 1
            while i < line.count, line[i] != closer { if line[i] == 92 { i += 1 }; i += 1 }
            guard i < line.count else { return nil }
            i += 1
            while i < line.count, line[i] == 32 || line[i] == 9 { i += 1 }
        }
        guard i < line.count, line[i] == 41 else { return nil }
        return (String(decoding: url, as: UTF16.self), i)
    }

    private static func isListItem(_ line: [UInt16]) -> Bool {
        var i = 0
        while i < line.count, line[i] == 32 { i += 1 }
        guard i < line.count else { return false }
        if line[i] == 45 || line[i] == 42 || line[i] == 43 { return i + 1 < line.count && (line[i + 1] == 32 || line[i + 1] == 9) }
        var digits = 0
        while i < line.count, line[i] >= 48, line[i] <= 57 { i += 1; digits += 1 }
        return digits > 0 && digits <= 9 && i + 1 < line.count && (line[i] == 46 || line[i] == 41) && (line[i + 1] == 32 || line[i + 1] == 9)
    }

    private static func fenceMarker(_ line: [UInt16]) -> (char: UInt16, length: Int, rest: ArraySlice<UInt16>)? {
        var start = 0
        while start < line.count, line[start] == 32 { start += 1 }
        guard start < line.count, line[start] == 96 || line[start] == 126 else { return nil }
        let char = line[start]
        var n = start
        while n < line.count, line[n] == char { n += 1 }
        guard n - start >= 3 else { return nil }
        if char == 96, line[n...].contains(96) { return nil }
        return (char, n - start, line[n...])
    }
}
