// covers: AC-DOC-002
// PREVIEW-8: the code colouring finds comments, strings, numbers and keywords, leaves unknown languages plain and never
// changes the text.
import XCTest
@testable import IYAL

final class CodeHighlighterTests: XCTestCase {
    private func parts(_ code: String, _ language: String?) -> [String] {
        let u = Array(code.utf16)
        return CodeHighlighter.tokens(in: code, language: language).map { token in
            let kind: String
            switch token.kind { case .keyword: kind = "k"; case .string: kind = "s"; case .comment: kind = "c"; case .number: kind = "n" }
            return kind + ":" + String(decoding: u[token.location..<token.location + token.length], as: UTF16.self)
        }
    }

    func testSwiftKeywordsStringsCommentsNumbers() {
        XCTAssertEqual(parts("let x = \"a // b\" // note\nvar y = 0x1F + 2.5 /* c */", "swift"),
                       ["k:let", "s:\"a // b\"", "c:// note", "k:var", "n:0x1F", "n:2.5", "c:/* c */"])
    }

    func testPythonAndShellUseHashComments() {
        XCTAssertEqual(parts("def f(x): # c\n    return \"\"\"doc\nmore\"\"\" or None", "python"),
                       ["k:def", "c:# c", "k:return", "s:\"\"\"doc\nmore\"\"\"", "k:or", "k:None"])
        XCTAssertEqual(parts("if [ -f a ]; then echo 'hi' # x\nfi", "bash"), ["k:if", "k:then", "k:echo", "s:'hi'", "c:# x", "k:fi"])
    }

    func testJsonAndEscapes() {
        XCTAssertEqual(parts("{\"a\": [1, true, null, \"x\\\"y\"]}", "json"), ["s:\"a\"", "n:1", "k:true", "k:null", "s:\"x\\\"y\""])
        XCTAssertEqual(parts("const t = `a\nb`;", "ts"), ["k:const", "s:`a\nb`"])
    }

    func testNumbersInsideWordsAndStringsEndAtLineBreak() {
        XCTAssertEqual(parts("abc123 x1", "swift"), [])
        XCTAssertEqual(parts("\"open\nlet", "swift"), ["s:\"open", "k:let"])
        XCTAssertEqual(parts("/* never closed let", "c"), ["c:/* never closed let"])
    }

    func testUnknownLanguageAndLimitsAreSafe() {
        XCTAssertEqual(parts("let x = 1", nil), [])
        XCTAssertEqual(parts("let x = 1", "klingon"), [])
        XCTAssertEqual(parts("let x = 1", "SWIFT"), ["k:let", "n:1"])
        XCTAssertTrue(CodeHighlighter.tokens(in: String(repeating: "x", count: CodeHighlighter.maxUnits + 1), language: "swift").isEmpty)
        // Tamil and emoji in strings and comments: offsets are UTF-16 and stay inside the text.
        XCTAssertEqual(parts("let s = \"வணக்கம் 😀\" // தமிழ்", "swift"), ["k:let", "s:\"வணக்கம் 😀\"", "c:// தமிழ்"])
        XCTAssertEqual(parts("", "swift"), [])
    }
}
