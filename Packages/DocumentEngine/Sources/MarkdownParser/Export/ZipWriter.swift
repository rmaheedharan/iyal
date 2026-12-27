import Foundation

/// A plain zip file writer for the DOCX export (TD018-DOCX-001: no new dependency). Entries are stored, not
/// compressed, so the writer is small and the bytes are the same for the same input: every entry has the fixed
/// time stamp 1980-01-01 00:00. No zip64: more than 65,535 entries or 4 GiB is refused.
public struct ZipWriter: Sendable {
    public enum ZipError: Error, Equatable, Sendable {
        case invalidName
        case duplicateName
        case tooBig
    }

    public static let maxEntries = 65_535
    public static let maxBytes = 0xFFFF_FFFF

    private struct Entry { let name: [UInt8]; let crc: UInt32; let size: Int; let offset: Int }
    private var body = [UInt8]()
    private var entries = [Entry]()
    private var names = Set<String>()

    public init() {}

    /// Adds a file. Names are relative paths with "/" (no "..", no leading "/", no control characters, no backslash).
    public mutating func add(_ name: String, _ data: [UInt8]) throws {
        guard Self.isValid(name) else { throw ZipError.invalidName }
        guard !names.contains(name) else { throw ZipError.duplicateName }
        let nameBytes = Array(name.utf8)
        guard entries.count < Self.maxEntries, body.count + data.count + 30 + nameBytes.count <= Self.maxBytes - 64 * 1024 else { throw ZipError.tooBig }
        let crc = Self.crc32(data)
        let offset = body.count
        body += Self.le32(0x0403_4B50)
        body += Self.le16(20)            // version needed
        body += Self.le16(0x0800)        // flags: names are UTF-8
        body += Self.le16(0)             // stored
        body += Self.le16(0) + Self.le16(0x0021)   // 1980-01-01 00:00
        body += Self.le32(crc) + Self.le32(UInt32(data.count)) + Self.le32(UInt32(data.count))
        body += Self.le16(UInt16(nameBytes.count)) + Self.le16(0)
        body += nameBytes
        body += data
        entries.append(Entry(name: nameBytes, crc: crc, size: data.count, offset: offset))
        names.insert(name)
    }

    public mutating func add(_ name: String, text: String) throws { try add(name, Array(text.utf8)) }

    /// The finished zip file.
    public func finished() throws -> [UInt8] {
        var out = body
        let directoryStart = out.count
        for e in entries {
            out += Self.le32(0x0201_4B50)
            out += Self.le16(20) + Self.le16(20)
            out += Self.le16(0x0800) + Self.le16(0)
            out += Self.le16(0) + Self.le16(0x0021)
            out += Self.le32(e.crc) + Self.le32(UInt32(e.size)) + Self.le32(UInt32(e.size))
            out += Self.le16(UInt16(e.name.count)) + Self.le16(0) + Self.le16(0)
            out += Self.le16(0) + Self.le16(0) + Self.le32(0)   // disk, internal and external attributes
            out += Self.le32(UInt32(e.offset))
            out += e.name
        }
        let directorySize = out.count - directoryStart
        guard out.count + 22 <= Self.maxBytes else { throw ZipError.tooBig }
        out += Self.le32(0x0605_4B50)
        out += Self.le16(0) + Self.le16(0)
        out += Self.le16(UInt16(entries.count)) + Self.le16(UInt16(entries.count))
        out += Self.le32(UInt32(directorySize)) + Self.le32(UInt32(directoryStart))
        out += Self.le16(0)
        return out
    }

    static func isValid(_ name: String) -> Bool {
        guard !name.isEmpty, name.utf8.count <= 1024, !name.hasPrefix("/"), !name.hasSuffix("/") else { return false }
        for s in name.unicodeScalars where s.value < 0x20 || s.value == 0x7F || s == "\\" { return false }
        return !name.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    private static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    private static func le32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8(v >> 24)] }

    private static let table: [UInt32] = (0..<256).map { n in
        var c = UInt32(n)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    /// The CRC-32 of the zip format (the same as zlib's).
    public static func crc32(_ data: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in data { c = table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}
