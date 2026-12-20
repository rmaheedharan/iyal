// covers: AC-DOC-007 (no-op open and save keeps every byte; unknown constructs kept)
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct SourceModelTests {
    func roundTrips(_ b: [UInt8], sourceLocation: SourceLocation = #_sourceLocation) {
        let m = SourceModel(bytes: b)
        #expect(m.serialize() == b, "no-op save changed bytes", sourceLocation: sourceLocation)
        #expect(m.tiles.first.map { $0.start } ?? 0 == 0, sourceLocation: sourceLocation)
    }

    @Test func emptyAndTinyInputs() {
        for s in ["", "\n", "\r\n", "\r", "a", "a\n", "\n\n\n", "#", "---", "```"] { roundTrips(Array(s.utf8)) }
        #expect(SourceModel(bytes: []).editability == .editable)
        #expect(SourceModel(bytes: []).lineEnding == .none)
    }

    @Test func bomAndLineEndingsAreRecordedAndKept() {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        let crlf = bom + Array("# T\r\n\r\ntext\r\n".utf8)
        let m = SourceModel(bytes: crlf)
        #expect(m.hasBOM); #expect(m.lineEnding == .crlf); #expect(m.serialize() == crlf)
        let mixed = Array("a\nb\r\nc\rd".utf8)
        #expect(SourceModel(bytes: mixed).lineEnding == .mixed); roundTrips(mixed)
        #expect(SourceModel(bytes: Array("a\rb\r".utf8)).lineEnding == .cr)
        #expect(SourceModel(bytes: Array("a\nb".utf8)).lineEnding == .lf)
        #expect(!SourceModel(bytes: Array("x".utf8)).hasBOM)
        roundTrips(bom); roundTrips(bom + Array("\n".utf8))
    }

    @Test func unknownConstructsAndControlBytesAreKept() {
        let src = "---\ntitle: x\n---\n\n:::note\nunknown {#id .c}\n:::\n\n$$ x^2 $$\n\n[^1]: note\n\n<div>\nraw\n</div>\n\n| a | b |\n|---|---|\n| 1 | 2 |\n"
        roundTrips(Array(src.utf8))
        roundTrips([0x61, 0x00, 0x62, 0x0A, 0x01, 0x7F, 0x0A])   // NUL and control bytes
        #expect(SourceModel(bytes: [0x61, 0x00]).preflight.contains(.containsNul))
    }

    @Test func nonUTF8IsReadOnlyAndStillKeptByteForByte() {
        let b: [UInt8] = Array("caf".utf8) + [0xE9, 0x0A] + [0xFF, 0xFE, 0x0A]
        let m = SourceModel(bytes: b)
        #expect(m.editability == .readOnly(.notUTF8)); #expect(m.isReadOnly)
        #expect(m.serialize() == b)
        // UTF-16 with BOM is not UTF-8 either.
        let u16: [UInt8] = [0xFF, 0xFE, 0x61, 0x00, 0x0A, 0x00]
        #expect(SourceModel(bytes: u16).editability == .readOnly(.notUTF8))
        #expect(SourceModel(bytes: Array("தமிழ்\n".utf8)).editability == .editable)
    }

    @Test func spikeFixturesRoundTrip() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../Spikes/SPK-MD/Fixtures").standardized
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".md") }.sorted()
        try #require(files.count >= 30, "fixtures missing at \(dir.path)")
        for f in files {
            let b = [UInt8](try Data(contentsOf: dir.appendingPathComponent(f)))
            let m = SourceModel(bytes: b)
            #expect(m.serialize() == b, "\(f) changed")
            #expect(SourceModel.covers(m.tiles, count: b.count), "\(f) tiling gap")
            if f.hasPrefix("19-invalid-utf8") { #expect(m.isReadOnly) }
        }
    }

    @Test func randomBytesAlwaysTileExactly() {
        var rng = SplitMix64(seed: 20261220)
        let alphabet: [UInt8] = Array("#-*>`~|:[]()<>! \t\n\r0123456789.ab".utf8) + [0x00, 0xEF, 0xBB, 0xBF, 0xC3, 0xA9, 0xFF]
        for _ in 0..<500 {
            let n = Int(rng.next() % 300)
            let b = (0..<n).map { _ in alphabet[Int(rng.next() % UInt64(alphabet.count))] }
            let m = SourceModel(bytes: b)
            #expect(m.serialize() == b)
            #expect(m.editability != .readOnly(.tilingIncomplete), "tiling gap for \(b)")
        }
    }

    @Test func mappedPositionsUseTheModelTiles() throws {
        let b = Array("# Title\n\nSome *text*.\n".utf8)
        let md = try SourceModel(bytes: b).mapped()
        #expect(md.nodes.first?.span == .exact(start: 0, end: b.count))
    }
}
