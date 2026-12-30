// covers: AC-DOC-007
// covers: AC-IO-003
// The words of the status bar for the encoding and the line ending (STATUS-ENC, FR-DOC-004).
import Foundation
import Testing
@testable import MarkdownParser

@Suite struct FileFormatLabelTests {
    func label(_ bytes: [UInt8]) -> String { SourceModel(bytes: bytes).formatLabel }
    let bom: [UInt8] = [0xEF, 0xBB, 0xBF]

    @Test func eachCaseHasItsWords() {
        #expect(label(Array("a\nb\n".utf8)) == "UTF-8, LF")
        #expect(label(Array("a\r\nb\r\n".utf8)) == "UTF-8, CRLF")
        #expect(label(Array("a\rb\r".utf8)) == "UTF-8, CR")
        #expect(label(Array("a\nb\r\n".utf8)) == "UTF-8, mixed line endings")
        #expect(label(Array("a\nb\rc".utf8)) == "UTF-8, mixed line endings")
        #expect(label(Array("one line".utf8)) == "UTF-8")
        #expect(label([]) == "UTF-8")
        #expect(label(bom + Array("a\r\nb\r\n".utf8)) == "UTF-8 with BOM, CRLF")
        #expect(label(bom + Array("a\n".utf8)) == "UTF-8 with BOM, LF")
        #expect(label(Array("தமிழ்\n".utf8)) == "UTF-8, LF")
    }

    @Test func aFileThatIsNotUTF8IsReadOnly() {
        #expect(label([0x61, 0xFF, 0xFE, 0x0A]) == "Read only: not UTF-8")
        #expect(label(bom + [0xC3]) == "Read only: not UTF-8")  // a cut character
        // UTF-16 text is not UTF-8 either.
        #expect(label([0xFF, 0xFE, 0x61, 0x00, 0x0A, 0x00]) == "Read only: not UTF-8")
    }

    @Test func theLabelDoesNotChangeTheBytes() {
        let bytes = bom + Array("a\r\nb\n".utf8)
        let model = SourceModel(bytes: bytes)
        _ = model.formatLabel
        #expect(model.bytes == bytes)
    }
}
