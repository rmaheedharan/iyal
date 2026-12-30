// covers: AC-DOC-009
// FR-DOC-002: Edit > Transformations changes the case of the selected text and keeps it selected.
import XCTest
@testable import IYAL

final class TextTransformerTests: XCTestCase {
    private func run(_ marked: String, _ transform: TextTransformer.Transform) -> String? {
        var text = ""
        var start = 0, end = 0
        for scalar in marked.unicodeScalars {
            switch scalar {
            case "⟦": start = text.utf16.count
            case "⟧": end = text.utf16.count
            default: text.unicodeScalars.append(scalar)
            }
        }
        guard let edit = TextTransformer.edit(in: text as NSString, selection: NSRange(location: start, length: end - start),
                                              transform: transform) else { return nil }
        let out = (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement) as NSString
        return out.substring(to: edit.selection.location) + "⟦" + out.substring(with: edit.selection) + "⟧"
            + out.substring(from: edit.selection.location + edit.selection.length)
    }

    func testUpperAndLowerCase() {
        XCTAssertEqual(run("a ⟦Hello world⟧ b", .upperCase), "a ⟦HELLO WORLD⟧ b")
        XCTAssertEqual(run("a ⟦Hello World⟧ b", .lowerCase), "a ⟦hello world⟧ b")
    }

    func testCapitalizeWordsLowersTheRest() {
        XCTAssertEqual(run("⟦hELLO wORLD, it's me⟧", .capitalizeWords), "⟦Hello World, It's Me⟧")
    }

    func testTheSelectionFollowsAChangeOfLength() {
        // A German sharp s becomes two letters in upper case: the new text is selected in full.
        XCTAssertEqual(run("x ⟦straße⟧ y", .upperCase), "x ⟦STRASSE⟧ y")
    }

    func testTamilLettersAreLeftAsTheyAre() {
        XCTAssertNil(run("⟦\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD}⟧", .upperCase))
        XCTAssertEqual(run("⟦\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD} abc⟧", .upperCase), "⟦\u{0BA4}\u{0BAE}\u{0BBF}\u{0BB4}\u{0BCD} ABC⟧")
    }

    func testNothingSelectedOrNothingChangedDoesNothing() {
        XCTAssertNil(TextTransformer.edit(in: "abc" as NSString, selection: NSRange(location: 1, length: 0), transform: .upperCase))
        XCTAssertNil(run("⟦ABC⟧", .upperCase))
        XCTAssertNil(TextTransformer.edit(in: "abc" as NSString, selection: NSRange(location: 2, length: 5), transform: .upperCase))
    }

    func testTurkishLocaleDoesNotChangeTheResult() {
        XCTAssertEqual(run("⟦i\u{0131}⟧", .upperCase), "⟦II⟧")   // dotless i upper-cases to I in every setting
    }
}
