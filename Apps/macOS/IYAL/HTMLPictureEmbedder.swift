// EXPORT-2 (FR-EXP-003, decision EXPORT-IMG-001): the HTML export may write local pictures into the page as data.
//
// Pure logic, Foundation only, so the tests run on Linux. The reading of a file is given by the caller (`read`), which
// on the Mac is the safe reader of the preview (inside the open folder only, no links followed, size limited).
// Rules:
// - Only png, jpeg, gif, webp and svg. The kind is decided by the first bytes of the file, not by its name.
// - SVG goes through `SvgSanitizer` first (SVG-ALLOW-001); the safe text is what is written. Nothing is written for a
//   file the sanitizer refuses.
// - No remote picture is loaded or fetched. A web, `data:` or `file:` source stays as the alt text.
// - Size limits: one picture, all pictures together, and the number of pictures. A picture over a limit stays as its alt
//   text and the page says so once at the end.
// - The page rule stays tight: `img-src data:` is added to the Content-Security-Policy only when a picture was written.
import Foundation

final class HTMLPictureEmbedder {
    struct Limits: Equatable, Sendable {
        /// One picture, in bytes (the same as the SVG limit).
        var maxPictureBytes = 2 * 1024 * 1024
        /// All pictures of one page together, in bytes of the files (the page is about a third larger in base64).
        var maxTotalBytes = 8 * 1024 * 1024
        var maxPictures = 50
    }

    enum Skip: Error, Equatable, Sendable {
        case notLocal        // a web, data: or file: address
        case unreadable      // missing, outside the open folder, a link, or the reader refused it
        case unsupported     // not png, jpeg, gif, webp or svg, or the bytes do not match
        case tooBig          // over the limit for one picture
        case pageFull        // the total size or the number of pictures would pass the limit
        case unsafeSVG       // the SVG sanitizer refused the file
    }

    /// What the reader gives for a source address: the file bytes, or nil.
    typealias Reader = (_ source: String) -> Data?

    let limits: Limits
    private let read: Reader
    private(set) var embedded = 0
    private(set) var totalBytes = 0
    private(set) var skipped: [Skip] = []

    init(limits: Limits = Limits(), read: @escaping Reader) {
        self.limits = limits
        self.read = read
    }

    /// The `data:` address for the picture at `source`, or the reason it is not written. Counts the page budget.
    func dataURI(for source: String) -> Result<String, Skip> {
        let outcome = makeDataURI(source)
        switch outcome {
        case .success: embedded += 1
        case .failure(let why): skipped.append(why)
        }
        return outcome
    }

    private func makeDataURI(_ source: String) -> Result<String, Skip> {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.isEmpty || lower.hasPrefix("//") || lower.contains("://") || lower.hasPrefix("data:")
            || lower.hasPrefix("file:") || lower.hasPrefix("javascript:") || lower.hasPrefix("blob:") {
            return .failure(.notLocal)
        }
        if embedded >= limits.maxPictures { return .failure(.pageFull) }
        guard let bytes = read(trimmed) else { return .failure(.unreadable) }
        if bytes.count > limits.maxPictureBytes { return .failure(.tooBig) }
        guard let kind = Self.kind(of: bytes) else { return .failure(.unsupported) }
        var payload = bytes
        var mime = kind.mime
        if kind == .svg {
            let safe = SvgSanitizer.sanitize(String(decoding: bytes, as: UTF8.self))
            guard let text = safe.svg else { return .failure(.unsafeSVG) }
            payload = Data(text.utf8)
            mime = "image/svg+xml"
            if payload.count > limits.maxPictureBytes { return .failure(.tooBig) }
        }
        if totalBytes + payload.count > limits.maxTotalBytes { return .failure(.pageFull) }
        totalBytes += payload.count
        return .success("data:\(mime);base64,\(payload.base64EncodedString())")
    }

    enum Kind: Equatable, Sendable {
        case png, jpeg, gif, webp, svg
        var mime: String {
            switch self {
            case .png: return "image/png"
            case .jpeg: return "image/jpeg"
            case .gif: return "image/gif"
            case .webp: return "image/webp"
            case .svg: return "image/svg+xml"
            }
        }
    }

    /// The kind of picture, from the first bytes. SVG is text: it must start (after a byte order mark, spaces, an XML
    /// line or a comment) with `<svg`. Anything else is nil.
    static func kind(of data: Data) -> Kind? {
        let b = [UInt8](data.prefix(16))
        if b.count >= 8, Array(b[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] { return .png }
        if b.count >= 3, b[0] == 0xFF, b[1] == 0xD8, b[2] == 0xFF { return .jpeg }
        if b.count >= 6, Array(b[0..<4]) == [0x47, 0x49, 0x46, 0x38], b[4] == 0x39 || b[4] == 0x37, b[5] == 0x61 { return .gif }
        if b.count >= 12, Array(b[0..<4]) == [0x52, 0x49, 0x46, 0x46], Array(b[8..<12]) == [0x57, 0x45, 0x42, 0x50] { return .webp }
        return looksLikeSVG(data) ? .svg : nil
    }

    private static func looksLikeSVG(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(2048), as: UTF8.self).drop { $0 == "\u{FEFF}" || $0.isWhitespace }
        var rest = Substring(head)
        // Skip `<?xml ...?>`, `<!-- ... -->` and `<!DOCTYPE ...>` lines before the root element.
        while rest.hasPrefix("<?") || rest.hasPrefix("<!") {
            guard let close = rest.firstIndex(of: ">") else { return false }
            rest = rest[rest.index(after: close)...].drop { $0.isWhitespace }
        }
        return rest.lowercased().hasPrefix("<svg")
    }

    /// The one line at the end of the page when some pictures stayed as text, or nil when none did.
    var summaryNote: String? {
        let real = skipped.filter { $0 != .notLocal }
        guard !real.isEmpty else { return nil }
        let n = real.count
        return n == 1
            ? "One picture is shown as text: it is missing, too big, not a supported type, or over the page limit."
            : "\(n) pictures are shown as text: they are missing, too big, not a supported type, or over the page limit."
    }
}
