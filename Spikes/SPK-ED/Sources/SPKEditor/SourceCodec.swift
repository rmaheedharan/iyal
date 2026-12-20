import Foundation

/// The file bytes as the editor sees them. In the product, DocumentEngine owns the bytes; the editor gets text
/// only. The UTF-8 byte order mark stays outside the editor text and is written back unchanged.
public struct DecodedSource: Sendable {
    public let hasBOM: Bool
    public let text: String
}

public enum SourceCodec {
    static let bom: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// Returns nil when the bytes are not valid UTF-8. Such files are the engine's job (DR-K4), never the editor's.
    public static func decode(_ data: Data) -> DecodedSource? {
        var bytes = [UInt8](data)
        var hasBOM = false
        if bytes.starts(with: bom) {
            hasBOM = true
            bytes.removeFirst(bom.count)
        }
        let text = String(decoding: bytes, as: UTF8.self)
        // String(decoding:) repairs bad input with U+FFFD; a repaired string does not re-encode to the same bytes.
        guard Array(text.utf8) == bytes else { return nil }
        return DecodedSource(hasBOM: hasBOM, text: text)
    }

    public static func encode(_ text: String, hasBOM: Bool) -> [UInt8] {
        (hasBOM ? bom : []) + Array(text.utf8)
    }

    /// Byte view of a string. Swift `==` on String uses canonical equivalence (NFC == NFD), so every
    /// check in this spike compares bytes, never strings.
    public static func bytes(_ s: String) -> [UInt8] { Array(s.utf8) }
}
