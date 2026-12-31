// R3-WS-1 (FR-WS family, AC-WORK-005): which pictures and other files of a workspace no Markdown file links to. Pure and read
// only: the caller gives the links of every document (`DocumentLinks`) and the list of files; nothing is read or deleted here.
//
// Rules (checked by `AssetUsageTests`):
//   - A file is used when any link, image or reference definition of any document resolves to it (`LinkResolver`: `%20`, `./`,
//     `../` and a leading `/` work). Names are compared as on APFS: canonical Unicode form, any letter case.
//   - A link to a folder counts every file inside it as used, so the list never calls a file unused only because the link is a folder.
//   - A link to a file that is not there is ignored. A link that climbs out of the workspace is ignored.
//   - Hidden files and files in hidden folders are never listed. Markdown files are documents, not assets.
//   - A document that was too big to scan makes the answer `incomplete`: the files it might use cannot be known.
//   - Known limit: links written as raw HTML other than `<a href>` (for example `<img src>`) are not read, so the list is a
//     suggestion for the person to check, never a list to delete from.

import Foundation

public struct AssetUsageResult: Sendable, Equatable {
    /// Workspace paths of the assets nothing links to, sorted.
    public let unused: [String]
    /// True when a document could not be scanned; `unused` may then hold files that are in use.
    public let incomplete: Bool
}

public enum AssetUsage {
    /// What counts as an asset when the caller gives no list: pictures, documents to read and media.
    public static let defaultExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "svg", "heic", "tiff", "tif", "bmp", "avif", "pdf", "mp3", "m4a", "wav", "mp4", "mov",
    ]

    private static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]

    /// `summaries`: the links of every Markdown document. `files`: every file path of the workspace (no folders).
    public static func unused(summaries: [DocumentLinks], files: [String], extensions: Set<String> = AssetUsage.defaultExtensions) -> AssetUsageResult {
        var linked = Set<String>()
        var incomplete = false
        for doc in summaries {
            if doc.skipped { incomplete = true; continue }
            for reference in doc.references {
                if case .path(let target, _) = LinkResolver.resolve(reference.destination, from: doc.path) { linked.insert(fold(target)) }
            }
        }
        var out: [String] = []
        for path in Set(files) {
            let parts = path.split(separator: "/", omittingEmptySubsequences: true)
            guard let name = parts.last, !parts.contains(where: { $0.hasPrefix(".") }) else { continue }
            let ext = (name.split(separator: ".", omittingEmptySubsequences: true).dropFirst().last).map { $0.lowercased() } ?? ""
            guard !markdownExtensions.contains(ext), extensions.contains(ext) else { continue }
            if isLinked(fold(path), in: linked) { continue }
            out.append(path)
        }
        return AssetUsageResult(unused: out.sorted(), incomplete: incomplete)
    }

    /// The file itself, or any folder above it, is the target of a link.
    private static func isLinked(_ folded: String, in linked: Set<String>) -> Bool {
        if linked.contains(folded) { return true }
        var parts = folded.split(separator: "/").map(String.init)
        while parts.count > 1 {
            parts.removeLast()
            if linked.contains(parts.joined(separator: "/")) { return true }
        }
        return false
    }

    private static func fold(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
}
