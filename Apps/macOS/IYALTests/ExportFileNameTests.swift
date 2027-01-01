// covers: AC-IO-004
// covers: AC-IO-005
import XCTest
@testable import IYAL

final class ExportFileNameTests: XCTestCase {
    private func name(_ document: String, _ format: ExportFileName.Format = .pdf, taken: Set<String> = []) -> String {
        ExportFileName.suggested(for: document, format: format, taken: taken)
    }

    func testTamilLettersAreKeptAndTheExtensionFollowsTheFormat() {
        XCTAssertEqual(name("தமிழ் குறிப்பு.md"), "தமிழ் குறிப்பு.pdf")
        XCTAssertEqual(name("notes.md", .html), "notes.html")
        XCTAssertEqual(name("notes.markdown", .docx), "notes.docx")
        XCTAssertEqual(name("notes.MD"), "notes.pdf")
    }

    func testSlashAndColonBecomeDashes() {
        XCTAssertEqual(name("a/b:c.md"), "a-b-c.pdf")
        XCTAssertEqual(name("docs/a.md"), "docs-a.pdf")
    }

    func testOnlyAMarkdownExtensionIsRemoved() {
        XCTAssertEqual(name("v1.2 plan.md"), "v1.2 plan.pdf")
        XCTAssertEqual(name("report.txt"), "report.txt.pdf")
        XCTAssertEqual(name("archive.tar.md"), "archive.tar.pdf")
    }

    func testEmptyAndUnsafeNamesGiveUntitledOrASafeName() {
        XCTAssertEqual(name(""), "Untitled.pdf")
        XCTAssertEqual(name("   "), "Untitled.pdf")
        XCTAssertEqual(name(".md"), "md.pdf", "a name that is only a dot and md is a name, not an extension")
        XCTAssertEqual(name("..hidden.md"), "hidden.pdf", "the export is never a hidden file")
        XCTAssertEqual(name("a\u{0}b\nc.md"), "abc.pdf", "control characters are removed")
        XCTAssertEqual(name("///.md"), "---.pdf")
        XCTAssertEqual(name("...md"), "Untitled.pdf", "nothing is left after the extension and the dots")
    }

    func testATakenNameGetsANumberAndTheNumberCounts() {
        XCTAssertEqual(name("a.md", taken: ["a.pdf"]), "a 2.pdf")
        XCTAssertEqual(name("a.md", taken: ["a.pdf", "a 2.pdf"]), "a 3.pdf")
        XCTAssertEqual(name("a.md", taken: ["a.html"]), "a.pdf", "another format does not clash")
        XCTAssertEqual(name("a.md", taken: ["A.PDF"]), "a 2.pdf", "the Mac ignores case")
        let combined = "\u{0B95}\u{0BCA}.md"          // கொ as one letter
        let split = "\u{0B95}\u{0BC6}\u{0BBE}.pdf"      // க + ெ + ா, written in parts
        XCTAssertEqual(name(combined, taken: [split]), "\u{0B95}\u{0BCA} 2.pdf", "the same spelling in two forms is the same name")
    }

    func testALongNameIsCutBetweenCharactersAndFits255Bytes() {
        let tamil = String(repeating: "\u{0B95}\u{0BCA}", count: 200) + ".md"   // 6 bytes per syllable
        let result = name(tamil, taken: [name(tamil)])
        XCTAssertLessThanOrEqual(result.utf8.count, 255)
        XCTAssertTrue(result.hasSuffix(" 2.pdf"))
        let base = String(result.dropLast(" 2.pdf".count))
        XCTAssertEqual(base.count, base.utf8.count / 6, "only whole syllables stay")
        XCTAssertEqual(base, String(repeating: "\u{0B95}\u{0BCA}", count: base.count))
        let emoji = String(repeating: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}", count: 40)
        XCTAssertEqual(String(ExportFileName.baseName(from: emoji).unicodeScalars.suffix(1)), "\u{1F467}", "no family emoji is cut in the middle")
    }
}
