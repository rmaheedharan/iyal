// R7-11 (FR-EXP-002, FR-DOC-003, AC-IO-004): the plan for "folder as one document": the Markdown files of a folder joined in name order
// into one Markdown text. Pure and read only: the caller reads the files and decides what to do with the text. Links are not rewritten.
//
// Rules (checked by `FolderJoinTests`):
//   - Only `.md`, `.markdown` and `.mdown` files are used (any case). Other files and files below a hidden folder are skipped.
//   - Order is the natural order of the whole path, so `2.md` comes before `10.md`, and a folder's files stay together.
//   - Front matter at the top of a file is left out (it would sit in the middle of the joined text).
//   - Every part starts with a heading. If the file's first line is already a heading it is kept as it is; if not, `# name` is put
//     before it, where name is the file name without its extension.
//   - Parts are separated by one blank line; the text ends with one line break. No files means an empty text and no files used.

import Foundation

public enum FolderJoin {
    public struct Input: Sendable, Equatable {
        /// Path inside the folder, with `/`.
        public let path: String
        public let text: String
        public init(path: String, text: String) { self.path = path; self.text = text }
    }

    public struct Result: Sendable, Equatable {
        public let text: String
        /// The paths used, in order.
        public let files: [String]
    }

    private static let extensions: Set<String> = ["md", "markdown", "mdown"]

    public static func join(_ inputs: [Input]) -> Result {
        let used = inputs.filter(isMarkdown).sorted { naturalLess($0.path, $1.path) }
        var parts: [String] = []
        for file in used {
            parts.append(part(for: file))
        }
        guard !parts.isEmpty else { return Result(text: "", files: []) }
        return Result(text: parts.joined(separator: "\n\n") + "\n", files: used.map(\.path))
    }

    private static func isMarkdown(_ input: Input) -> Bool {
        let segments = input.path.split(separator: "/", omittingEmptySubsequences: true)
        guard let last = segments.last, !segments.contains(where: { $0.hasPrefix(".") }) else { return false }
        return extensions.contains((String(last) as NSString).pathExtension.lowercased())
    }

    private static func naturalLess(_ a: String, _ b: String) -> Bool {
        let order = a.localizedStandardCompare(b)
        return order == .orderedSame ? a < b : order == .orderedAscending
    }

    private static func part(for file: Input) -> String {
        var lines = MarkdownBlocks.lines(of: file.text)
        if let first = lines.first, first.hasPrefix("\u{FEFF}") { lines[0] = String(first.dropFirst()) }
        let skip = MarkdownBlocks.frontMatterLineCount(lines)
        var body = Array(lines.dropFirst(skip))
        while let first = body.first, first.trimmingCharacters(in: .whitespaces).isEmpty { body.removeFirst() }
        while let last = body.last, last.trimmingCharacters(in: .whitespaces).isEmpty { body.removeLast() }
        let name = ((file.path as NSString).lastPathComponent as NSString).deletingPathExtension
        if let first = body.first, isHeading(first) { return body.joined(separator: "\n") }
        return (["# " + name] + (body.isEmpty ? [] : [""] + body)).joined(separator: "\n")
    }

    private static func isHeading(_ line: String) -> Bool {
        let indent = line.prefix { $0 == " " }.count
        guard indent <= 3 else { return false }
        let rest = line.dropFirst(indent)
        let hashes = rest.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return false }
        let after = rest.dropFirst(hashes)
        return after.isEmpty || after.first == " " || after.first == "\t"
    }
}
