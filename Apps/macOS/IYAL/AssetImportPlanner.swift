// NEXT-06 (FR-DOC-007, AC-DOC-004): the plan for importing dropped or chosen files as project assets.
//
// Plan only. It reads names, never the disk, and never copies anything: the app does the copy after it has the plan,
// with an exclusive create so a name that appears at the last moment is not overwritten. The plan gives, for each file,
// a safe unique file name inside the assets folder, the relative path from the document, and the Markdown to insert.
// Foundation only, so the tests run on Linux.
import Foundation

struct AssetImportSource: Equatable, Sendable {
    /// The file name only (no folders), as the user's file is called.
    let name: String
    let isDirectory: Bool

    init(name: String, isDirectory: Bool = false) {
        self.name = name
        self.isDirectory = isDirectory
    }
}

enum AssetImportRefusal: Equatable, Sendable {
    case folder
    case hiddenFile
    case emptyName
    case tooManyFiles
    /// The assets folder setting has a `..` part or starts with `/`: nothing is planned.
    case badFolder
}

struct AssetImportItem: Equatable, Sendable {
    /// Index in the list that was given.
    let sourceIndex: Int
    /// The new file name inside the assets folder (safe, unique).
    let fileName: String
    /// Path from the workspace folder, for example `assets/photo-2.png`.
    let workspacePath: String
    /// Path from the document's folder, written in the Markdown, for example `../assets/photo-2.png`.
    let relativePath: String
    let isImage: Bool
    /// `![photo 2](../assets/photo-2.png)` for a picture, `[report.pdf](../assets/report.pdf)` for other files.
    let markdown: String
}

struct AssetImportPlan: Equatable, Sendable {
    var items: [AssetImportItem]
    var refused: [(sourceIndex: Int, reason: AssetImportRefusal)]

    static func == (a: AssetImportPlan, b: AssetImportPlan) -> Bool {
        a.items == b.items && a.refused.count == b.refused.count
            && zip(a.refused, b.refused).allSatisfy { $0.sourceIndex == $1.sourceIndex && $0.reason == $1.reason }
    }
}

enum AssetImportPlanner {
    static let maxFiles = 100
    static let maxStemBytes = 100
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "tif", "bmp", "svg"]
    /// Names that some systems do not allow as a file name; they get a suffix.
    private static let reservedStems: Set<String> = Set(["con", "prn", "aux", "nul"] + (1...9).flatMap { ["com\($0)", "lpt\($0)"] })

    /// - Parameters:
    ///   - sources: the dropped or chosen files, in order.
    ///   - assetsFolder: folder for assets, relative to the workspace folder (default `assets`). No `..`, no leading `/`.
    ///   - documentFolder: the folder of the open document, relative to the workspace folder (`""` for the top).
    ///   - existingNames: file names already in the assets folder (any case; compared ignoring case and Unicode form).
    static func plan(sources: [AssetImportSource], assetsFolder: String = "assets", documentFolder: String = "",
                     existingNames: Set<String> = []) -> AssetImportPlan {
        var plan = AssetImportPlan(items: [], refused: [])
        if !isAcceptableFolder(assetsFolder) || !isAcceptableFolder(documentFolder) {
            plan.refused = sources.indices.map { ($0, .badFolder) }
            return plan
        }
        let folderParts = cleanFolder(assetsFolder)
        let documentParts = cleanFolder(documentFolder)
        var taken = Set(existingNames.map(fold))
        for (index, source) in sources.enumerated() {
            if index >= maxFiles { plan.refused.append((index, .tooManyFiles)); continue }
            if source.isDirectory { plan.refused.append((index, .folder)); continue }
            let raw = lastComponent(source.name)
            if raw.trimmingCharacters(in: .whitespaces).isEmpty { plan.refused.append((index, .emptyName)); continue }
            if raw.hasPrefix(".") { plan.refused.append((index, .hiddenFile)); continue }
            let (stem, ext) = safeParts(raw)
            let name = uniqueName(stem: stem, ext: ext, taken: taken)
            taken.insert(fold(name))
            let workspacePath = (folderParts + [name]).joined(separator: "/")
            let relative = relativePath(from: documentParts, to: folderParts + [name])
            let isImage = imageExtensions.contains(ext)
            let markdown: String
            if isImage {
                markdown = "![\(altText(stem))](\(relative))"
            } else {
                markdown = "[\(escapeLabel(name))](\(relative))"
            }
            plan.items.append(AssetImportItem(sourceIndex: index, fileName: name, workspacePath: workspacePath,
                                              relativePath: relative, isImage: isImage, markdown: markdown))
        }
        return plan
    }

    // MARK: Names

    /// The name for comparing: Unicode form C, lower case.
    static func fold(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func lastComponent(_ name: String) -> String {
        String(name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last ?? "")
    }

    /// A safe stem and a lower case extension. Tamil and other letters stay. Control characters and `/ \ : * ? " < > |`
    /// become `-`; runs of spaces become one `-`; a stem is cut to `maxStemBytes` UTF-8 bytes at a character boundary.
    static func safeParts(_ raw: String) -> (stem: String, ext: String) {
        let normal = raw.precomposedStringWithCanonicalMapping
        var stemPart = normal
        var ext = ""
        if let dot = normal.lastIndex(of: "."), dot != normal.startIndex {
            let candidate = String(normal[normal.index(after: dot)...])
            if !candidate.isEmpty, candidate.count <= 10, candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                ext = candidate.lowercased()
                stemPart = String(normal[..<dot])
            }
        }
        var stem = ""
        var lastWasDash = false
        for scalar in stemPart.unicodeScalars {
            var piece: Character? = Character(scalar)
            if scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .format
                || scalar.properties.generalCategory == .lineSeparator || scalar.properties.generalCategory == .paragraphSeparator
                || "/\\:*?\"<>|".unicodeScalars.contains(scalar) || scalar.properties.isWhitespace {
                piece = "-"
            }
            guard let ch = piece else { continue }
            if ch == "-" {
                if lastWasDash { continue }
                lastWasDash = true
            } else { lastWasDash = false }
            stem.append(ch)
        }
        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: "-. "))
        stem = cut(stem, toBytes: maxStemBytes)
        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: "-. "))
        if stem.isEmpty { stem = "file" }
        if reservedStems.contains(stem.lowercased()) { stem += "-file" }
        return (stem, ext)
    }

    private static func cut(_ text: String, toBytes limit: Int) -> String {
        var out = ""
        var bytes = 0
        for ch in text {
            let n = String(ch).utf8.count
            if bytes + n > limit { break }
            out.append(ch); bytes += n
        }
        return out
    }

    private static func uniqueName(stem: String, ext: String, taken: Set<String>) -> String {
        let suffix = ext.isEmpty ? "" : "." + ext
        var candidate = stem + suffix
        var number = 2
        while taken.contains(fold(candidate)) {
            candidate = "\(stem)-\(number)\(suffix)"
            number += 1
        }
        return candidate
    }

    // MARK: Paths

    /// A folder setting must stay inside the workspace: no `..` part and no leading `/`.
    static func isAcceptableFolder(_ path: String) -> Bool {
        if path.hasPrefix("/") || path.contains("\\") || path.contains("\0") { return false }
        return !path.split(separator: "/", omittingEmptySubsequences: true).contains("..")
    }

    /// Folder parts without empty, `.` or `..` parts (a folder that leaves the workspace is not possible).
    private static func cleanFolder(_ path: String) -> [String] {
        path.split(separator: "/").map(String.init).filter { $0 != "." && $0 != ".." && !$0.isEmpty }
    }

    private static func relativePath(from document: [String], to target: [String]) -> String {
        let up = document.map { _ in ".." }
        return (up + target).map(encode).joined(separator: "/")
    }

    /// Percent codes for the characters that break a Markdown link address. Letters of every language stay readable.
    private static func encode(_ part: String) -> String {
        if part == ".." { return part }
        var out = ""
        for scalar in part.unicodeScalars {
            if " ()[]<>%#?&\"\\`".unicodeScalars.contains(scalar) || scalar.properties.generalCategory == .control {
                for byte in String(scalar).utf8 { out += String(format: "%%%02X", byte) }
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    // MARK: Markdown

    private static func altText(_ stem: String) -> String {
        let words = stem.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            .split(separator: " ").joined(separator: " ")
        return escapeLabel(words)
    }

    private static func escapeLabel(_ text: String) -> String {
        var out = ""
        for ch in text {
            if "[]()\\*_`<>".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        return out
    }
}
