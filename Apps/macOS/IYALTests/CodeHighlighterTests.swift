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

    // PREVIEW-8-F1

    func testTheCacheGivesTheSameTokensAndScansACodeBlockOnlyOnce() {
        let cache = CodeTokenCache()
        let code = "let x = 42 // note\nprint(\"hi\")\n"
        let first = cache.tokens(in: code, language: "swift")
        let second = cache.tokens(in: code, language: "Swift")
        XCTAssertEqual(first, CodeHighlighter.tokens(in: code, language: "swift"))
        XCTAssertEqual(second, first)
        XCTAssertEqual(cache.misses, 1)
        XCTAssertEqual(cache.hits, 1)
        XCTAssertEqual(cache.count, 1)
    }

    func testTheCacheForgetsTheOldestWhenFullAndSkipsHugeCode() {
        let cache = CodeTokenCache(maxEntries: 2, maxUnits: 50)
        _ = cache.tokens(in: "a = 1", language: "python")
        _ = cache.tokens(in: "b = 2", language: "python")
        _ = cache.tokens(in: "c = 3", language: "python")
        XCTAssertEqual(cache.count, 2)
        _ = cache.tokens(in: "a = 1", language: "python")        // was forgotten: a new scan
        XCTAssertEqual(cache.misses, 4)
        let huge = String(repeating: "x = 1\n", count: 20)
        _ = cache.tokens(in: huge, language: "python")
        _ = cache.tokens(in: huge, language: "python")
        XCTAssertEqual(cache.misses, 6)                          // too big to keep: scanned each time
        XCTAssertLessThanOrEqual(cache.count, 2)
    }

    func testTwoSpellingsOfTheSameLetterAreNotTheSameCacheKey() {
        // Tamil o: one unit (U+0BCA) or two units (U+0BC6 U+0BBE). Swift `==` says the strings are equal, the offsets differ.
        let one = "// \u{0B95}\u{0BCA}\n\"\u{1F600}\"\n"
        let two = "// \u{0B95}\u{0BC6}\u{0BBE}\n\"\u{1F600}\"\n"
        XCTAssertEqual(one, two)                                   // equal as Swift strings
        XCTAssertNotEqual(Array(one.utf16), Array(two.utf16))
        let cache = CodeTokenCache()
        let first = cache.tokens(in: one, language: "swift")
        let second = cache.tokens(in: two, language: "swift")
        XCTAssertEqual(first, CodeHighlighter.tokens(in: one, language: "swift"))
        XCTAssertEqual(second, CodeHighlighter.tokens(in: two, language: "swift"))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(cache.misses, 2)
        XCTAssertEqual(cache.count, 2)
    }

    func testCodeTooLongToBeColouredIsNotStored() {
        let cache = CodeTokenCache()
        let long = String(repeating: "a", count: CodeHighlighter.maxUnits + 1)
        XCTAssertEqual(cache.tokens(in: long, language: "swift"), [])
        XCTAssertEqual(cache.count, 0)
    }
}
