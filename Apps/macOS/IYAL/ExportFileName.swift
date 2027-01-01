// R4-UI-2 (FR-EXP-003, FR-EXP-004, AC-IO-004, AC-IO-005): the file name suggested in the Save panel for PDF, HTML and DOCX export.
// Pure: it builds a name and reads no file. The user can still change it in the panel.
//
// Rules:
//   - The name starts from the document's file name without its Markdown extension (.md, .markdown, .mdown, .mkd).
//   - "/" and ":" become "-" (they cannot be in a Mac file name), control characters are removed, blanks at the ends are cut, and
//     leading dots are removed so the export is not a hidden file. Tamil letters, emoji and other text stay as they are.
//   - Nothing left gives "Untitled". A very long name is cut between characters (never inside a Tamil syllable or an emoji) so the
//     whole file name stays within 255 bytes.
//   - A name that is already taken (compared the way the Mac does: ignoring case and spelling of accents and Tamil vowel signs) gets " 2", " 3", ...
import Foundation

enum ExportFileName {
    enum Format: String, Sendable, CaseIterable {
        case pdf, html, docx
        var fileExtension: String { rawValue }
    }

    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]
    /// Bytes kept for the name itself: 255 for the whole file name, less the extension, " 99" and a margin.
    static let maxBaseBytes = 200

    /// The suggested file name, with extension. `taken` holds the names of the files already in the folder.
    static func suggested(for documentName: String, format: Format, taken: Set<String> = []) -> String {
        let base = baseName(from: documentName)
        let ext = "." + format.fileExtension
        let used = Set(taken.map(key))
        var candidate = base + ext
        var number = 2
        while used.contains(key(candidate)) {
            candidate = "\(base) \(number)\(ext)"
            number += 1
        }
        return candidate
    }

    /// The name without extension, made safe. Never empty.
    static func baseName(from documentName: String) -> String {
        var name = documentName
        // A path is not a name: only the last part counts for the extension, but "/" inside a name still becomes "-" below.
        if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            let ext = name[name.index(after: dot)...].lowercased()
            if markdownExtensions.contains(ext) { name = String(name[..<dot]) }
        }
        name = name.map { character -> String in
            character == "/" || character == ":" ? "-" : String(character)
        }.joined()
        name = String(name.unicodeScalars.filter { !($0.properties.generalCategory == .control) })
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        name = cut(name, toBytes: maxBaseBytes)
        return name.isEmpty ? "Untitled" : name
    }

    /// Cuts between characters so that at most `bytes` UTF-8 bytes stay.
    static func cut(_ text: String, toBytes bytes: Int) -> String {
        guard text.utf8.count > bytes else { return text }
        var result = ""
        var size = 0
        for character in text {
            let add = String(character).utf8.count
            if size + add > bytes { break }
            result.append(character)
            size += add
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How the Mac compares names: no difference for case, and the same spelling of accents and Tamil vowel signs.
    private static func key(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }
}
