// covers: AC-IO-005
// The zip writer behind DOCX export: a standard unzip tool reads it, and the bytes are the same every time.
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct ZipWriterTests {
    /// A small reader of our own: walks the central directory and returns name, stored bytes and the stored CRC.
    private func read(_ zip: [UInt8]) -> [(name: String, data: [UInt8], crc: UInt32)]? {
        func u16(_ i: Int) -> Int { Int(zip[i]) | Int(zip[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard zip.count >= 22, u32(zip.count - 22) == 0x0605_4B50 else { return nil }
        let count = u16(zip.count - 22 + 10)
        var at = u32(zip.count - 22 + 16)
        var out: [(String, [UInt8], UInt32)] = []
        for _ in 0..<count {
            guard u32(at) == 0x0201_4B50 else { return nil }
            let crc = UInt32(u32(at + 16)), size = u32(at + 24), nameLen = u16(at + 28)
            let local = u32(at + 42)
            let name = String(decoding: zip[(at + 46)..<(at + 46 + nameLen)], as: UTF8.self)
            guard u32(local) == 0x0403_4B50 else { return nil }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            out.append((name, Array(zip[start..<(start + size)]), crc))
            at += 46 + nameLen + u16(at + 30) + u16(at + 32)
        }
        return out
    }

    @Test func crc32MatchesTheKnownValue() {
        #expect(ZipWriter.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
        #expect(ZipWriter.crc32([]) == 0)
    }

    @Test func entriesComeBackWithTheirBytesAndChecksums() throws {
        var z = ZipWriter()
        try z.add("[Content_Types].xml", text: "<a/>")
        try z.add("word/ta\u{0BAE}il.xml", text: "\u{0B95}\u{0BCA}")
        try z.add("word/media/empty.bin", [])
        let items = try #require(read(try z.finished()))
        #expect(items.map(\.name) == ["[Content_Types].xml", "word/ta\u{0BAE}il.xml", "word/media/empty.bin"])
        #expect(items[0].data == Array("<a/>".utf8))
        #expect(items[1].data == Array("\u{0B95}\u{0BCA}".utf8))
        #expect(items[2].data.isEmpty)
        for i in items { #expect(ZipWriter.crc32(i.data) == i.crc) }
    }

    @Test func theSameInputGivesTheSameBytes() throws {
        func build() throws -> [UInt8] { var z = ZipWriter(); try z.add("a.txt", text: "one"); try z.add("b/c.txt", text: "two"); return try z.finished() }
        #expect(try build() == build())
    }

    @Test func badAndRepeatedNamesAreRefused() throws {
        var z = ZipWriter()
        for bad in ["", "/a", "a/", "../a", "a/../b", "a//b", "a\\b", "a\u{0}b", "./a"] {
            var copy = z
            do { try copy.add(bad, text: "x"); Issue.record("\(bad) accepted") } catch { #expect(error as? ZipWriter.ZipError == .invalidName) }
        }
        try z.add("a", text: "x")
        var copy = z
        do { try copy.add("a", text: "y"); Issue.record("duplicate accepted") } catch { #expect(error as? ZipWriter.ZipError == .duplicateName) }
    }

    @Test func aStandardUnzipToolReadsTheFile() throws {
        #if os(Linux)
        guard let unzip = ["/usr/bin/unzip", "/usr/local/bin/unzip"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return }
        var z = ZipWriter()
        try z.add("[Content_Types].xml", text: "<a/>")
        try z.add("word/document.xml", text: String(repeating: "x", count: 100_000))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-zip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("t.zip")
        try Data(try z.finished()).write(to: file)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: unzip)
        p.arguments = ["-tq", file.path]
        p.standardOutput = Pipe(); p.standardError = Pipe()
        try p.run(); p.waitUntilExit()
        #expect(p.terminationStatus == 0)
        #endif
    }
}
