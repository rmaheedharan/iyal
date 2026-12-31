// covers: AC-DOC-005
import XCTest
@testable import IYAL

/// R5-14: which block of the preview shows the caret's section.
final class PreviewSyncTests: XCTestCase {
    private func index(_ text: String, caretAt marker: String) -> Int? {
        let caret = (text as NSString).range(of: marker).location
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        return PreviewSync.blockIndex(caret: caret, text: text, blocks: blocks)
    }

    func testTheCaretInASectionShowsThatHeading() {
        let text = "# One\n\nfirst words\n\n## Two\n\nsecond words\n\n## Three\n\nthird words\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        XCTAssertEqual(index(text, caretAt: "first"), blocks.firstIndex { if case .heading(_, "One") = $0 { true } else { false } })
        XCTAssertEqual(index(text, caretAt: "second"), blocks.firstIndex { if case .heading(_, "Two") = $0 { true } else { false } })
        XCTAssertEqual(index(text, caretAt: "third"), blocks.firstIndex { if case .heading(_, "Three") = $0 { true } else { false } })
    }

    func testBeforeTheFirstHeadingShowsTheTop() {
        XCTAssertEqual(index("intro words\n\n# One\n", caretAt: "intro"), 0)
    }

    func testARepeatedTitleGetsItsOwnBlock() {
        let text = "# Notes\n\na\n\n# Notes\n\nb\n"
        let first = index(text, caretAt: "a\n")
        let second = index(text, caretAt: "b\n")
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(first, second)
    }

    func testAHeadingInsideCodeIsNotASection() {
        let text = "# Real\n\n```\n# not a heading\ncode\n```\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        XCTAssertEqual(index(text, caretAt: "code\n"), blocks.firstIndex { if case .heading(_, "Real") = $0 { true } else { false } })
    }

    func testTamilHeadingsAreFound() {
        let text = "# இயல்\n\nஉரை\n\n## பகுதி\n\nமேலும்\n"
        let blocks = MarkdownPreviewModel.document(from: text).blocks
        XCTAssertEqual(index(text, caretAt: "மேலும்"), blocks.firstIndex { if case .heading(_, "பகுதி") = $0 { true } else { false } })
    }

    func testAnEmptyDocumentHasNoTarget() {
        XCTAssertNil(PreviewSync.blockIndex(caret: 0, text: "", blocks: []))
    }

    func testFollowingStopsWhileTheUserScrollsOrTheSettingIsOff() {
        XCTAssertTrue(PreviewSync.shouldFollow(settingOn: true, userIsScrolling: false))
        XCTAssertFalse(PreviewSync.shouldFollow(settingOn: true, userIsScrolling: true))
        XCTAssertFalse(PreviewSync.shouldFollow(settingOn: false, userIsScrolling: false))
    }
}
