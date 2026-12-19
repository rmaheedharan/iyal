import AppKit
import CoreText
import SPKEditor
import XCTest

/// SPK-ED-03 (Tamil input part). A GitHub runner cannot drive a real input method, so this test sends the
/// same NSTextInputClient calls an input method sends: setMarkedText for each provisional step, then
/// insertText to commit (or an empty marked text plus unmarkText to cancel). Tamil99-style keyboards send
/// insertText per key with no marked text; that path is covered too. A manual check with the real macOS
/// Tamil input sources stays on the Mac list in the note.
final class TamilInputTests: XCTestCase {

    struct Composition {
        let marked: [String]   // provisional steps (empty for direct keys)
        let commit: String?    // committed text; nil = cancelled
        let direct: [String]   // Tamil99-style keys sent with insertText, no marked text
        init(_ marked: [String], _ commit: String?) { self.marked = marked; self.commit = commit; direct = [] }
        init(direct: [String]) { marked = []; commit = nil; self.direct = direct }
        var result: String { direct.isEmpty ? (commit ?? "") : direct.joined() }
    }

    static let words: [Composition] = [
        Composition(["வ", "வண", "வணக்", "வணக்க", "வணக்கம்"], "வணக்கம்"),
        Composition(["த", "தமி", "தமிழ்"], "தமிழ்"),
        Composition(["க்ஷ", "க்ஷே"], "க்ஷேத்திரம்"),                // candidate replaces the provisional text
        Composition(["ஸ", "ஸ்ர", "ஸ்ரீ"], "ஸ்ரீ"),
        Composition(["க", "கொ", "கொடு"], "கொடு"),                   // two-part vowel sign
        Composition(["ஃ"], "ஃ"),                                     // aytham
        Composition(["௧", "௧௨", "௧௨௩"], "௧௨௩"),                    // Tamil digits
        Composition(["ப", "பள்"], nil),                              // cancelled
        Composition(["எ", "எழு", "எழுத்", "எழுத்து"], "எழுத்து"),
        Composition(["ப", "பூ"], "பூ"),
        Composition(["க", "கை"], "கை"),
        Composition(["ஔ", "ஔவை"], "ஔவை"),
        Composition(["ம", "மொ", "மொழி"], "மொழி"),
        Composition(["ந", "நன்", "நன்றி"], "நன்றி"),
        Composition(direct: ["க", "ொ"]),                              // Tamil99: consonant then vowel sign
        Composition(direct: ["ச", "ி", "ந", "்", "த", "ன", "ை"]),
        Composition(["அ"], nil),                                     // cancelled
        Composition(["காதல"], "காதல்"),
        Composition(["இ", "இய", "இயல்"], "இயல்"),
        Composition(["பா", "பாடல்"], "பாடல்"),
    ]

    /// 20 compositions in each of 4 places (paragraph, heading, list item, table cell) = 80 compositions.
    @MainActor
    func testEightyTamilCompositionsLoseNothing() throws {
        let original = "# Tamil input\n\n"
        let h = EditorHarness()
        defer { h.close() }
        h.load(original)
        h.textView.setSelectedRange(NSRange(location: (original as NSString).length, length: 0))
        var expected = original
        var compositions = 0, bad = 0, markedVisibleFailures = 0, leakedProvisional = 0
        var badRows: [String] = []
        let contexts: [(String, String, String)] = [("paragraph", "", "\n"), ("heading", "## ", "\n"),
                                                    ("list", "- ", "\n"), ("table", "| ", " |\n")]
        for (name, head, tail) in contexts {
            h.type(head); expected += head
            for (n, c) in Self.words.enumerated() {
                let committedBefore = h.lastCommittedText
                if c.direct.isEmpty {
                    for m in c.marked {
                        h.textView.setMarkedText(m, selectedRange: NSRange(location: (m as NSString).length, length: 0),
                                                 replacementRange: NSRange(location: NSNotFound, length: 0))
                        h.display()
                        if !h.textView.hasMarkedText() || h.textView.markedRange().length != (m as NSString).length {
                            markedVisibleFailures += 1
                        }
                        // The "engine" view must not move while text is provisional.
                        if SourceCodec.bytes(h.lastCommittedText) != SourceCodec.bytes(committedBefore) {
                            leakedProvisional += 1
                        }
                    }
                    if let commit = c.commit {
                        h.type(commit)
                    } else {
                        h.textView.setMarkedText("", selectedRange: NSRange(location: 0, length: 0),
                                                 replacementRange: NSRange(location: NSNotFound, length: 0))
                        h.textView.unmarkText()
                    }
                } else {
                    for k in c.direct { h.type(k) }
                }
                h.display()
                compositions += 1
                expected += c.result
                let separator = n == Self.words.count - 1 ? "" : " "
                h.type(separator); expected += separator
                let ok = !h.textView.hasMarkedText() && SourceCodec.bytes(h.text) == SourceCodec.bytes(expected)
                    && SourceCodec.bytes(h.lastCommittedText) == SourceCodec.bytes(expected)
                if !ok {
                    bad += 1
                    badRows.append("\(name) #\(n + 1)")
                    expected = h.text  // keep counting the next compositions independently
                }
            }
            h.type(tail); expected += tail
        }
        let finalExact = SourceCodec.bytes(h.text) == SourceCodec.bytes(expected)
        let undoSteps = h.undoAll()
        let undoExact = SourceCodec.bytes(h.text) == SourceCodec.bytes(original)
        XCTAssertEqual(compositions, 80)
        XCTAssertEqual(bad, 0, "lost or duplicated characters in: \(badRows)")
        XCTAssertEqual(markedVisibleFailures, 0)
        XCTAssertEqual(leakedProvisional, 0)
        // Vignesh B1: the check above only holds because didChangeNotification does not fire while text is
        // marked. Assert that fact, so a macOS change turns this test red. Storage-level edits are recorded only.
        XCTAssertEqual(h.changesWhileMarked, 0, "didChangeNotification fired while text was marked")
        XCTAssertTrue(h.usesTextKit2)
        Evidence.write("SPK-ED-03-tamil-compositions", [
            "compositions": compositions, "lost_or_duplicated": bad, "bad": badRows,
            "marked_text_not_visible": markedVisibleFailures, "provisional_text_seen_by_engine": leakedProvisional,
            "change_notifications_while_marked": h.changesWhileMarked,
            "change_notifications_committed": h.changesCommitted,
            "storage_edits_while_marked": h.storageEditsWhileMarked,
            "storage_edits_committed": h.storageEditsCommitted,
            "final_exact": finalExact, "undo_steps": undoSteps, "undo_all_exact": undoExact,
            "textkit2": h.usesTextKit2,
        ])
    }

    /// Tamil shaping, caret and delete behaviour, font fallback and accessibility value (recorded).
    @MainActor
    func testTamilClustersFontAndAccessibilityAreRecorded() throws {
        let h = EditorHarness()
        defer { h.close() }
        let sample = "கொ க்ஷ ஸ்ரீ தமிழ்"
        h.load(sample)
        h.display()

        // Caret: where does Right Arrow stop? (UTF-16 offsets)
        h.textView.setSelectedRange(NSRange(location: 0, length: 0))
        var stops: [Int] = []
        for _ in 0..<8 { h.textView.moveRight(nil); stops.append(h.textView.selectedRange().location) }

        // Delete: what does one Backspace remove after "கொ" and after "க்ஷ"?
        func afterBackspace(_ s: String) -> [String] {
            h.load(s)
            h.textView.setSelectedRange(NSRange(location: (s as NSString).length, length: 0))
            h.textView.deleteBackward(nil)
            return h.text.unicodeScalars.map { String(format: "U+%04X", $0.value) }
        }
        let delKo = afterBackspace("கொ")
        let delKsha = afterBackspace("க்ஷ")

        // Font fallback for Tamil from the system font, and glyph coverage.
        let base = NSFont.systemFont(ofSize: 14) as CTFont
        let word = "தமிழ் க்ஷ ஸ்ரீ ௧௨௩ ஃ"
        let fallback = CTFontCreateForString(base, word as CFString, CFRange(location: 0, length: (word as NSString).length))
        let fallbackName = CTFontCopyPostScriptName(fallback) as String
        var chars = Array(word.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        let covered = CTFontGetGlyphsForCharacters(fallback, &chars, &glyphs, chars.count)

        // Layout of a Tamil paragraph through TextKit 2.
        let para = try XCTUnwrap(SourceCodec.decode(try SpikeFixtures.load("FX-MD-05/tamil.md"))).text
        h.load(para)
        var fragments = 0, lineFragments = 0
        if let tlm = h.textView.textLayoutManager {
            tlm.ensureLayout(for: tlm.documentRange)
            _ = tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { f in
                fragments += 1
                lineFragments += f.textLineFragments.count
                return true
            }
        }
        h.display()
        let axValue = h.textView.accessibilityValue() as? String
        let axExact = axValue.map { SourceCodec.bytes($0) == SourceCodec.bytes(para) } ?? false

        XCTAssertTrue(covered, "no glyphs for Tamil in the fallback font \(fallbackName)")
        XCTAssertGreaterThan(fragments, 0)
        XCTAssertTrue(h.usesTextKit2)
        Evidence.write("SPK-ED-03-tamil-clusters", [
            "sample": sample, "right_arrow_stops_utf16": stops,
            "backspace_after_ko_leaves": delKo, "backspace_after_ksha_leaves": delKsha,
            "fallback_font": fallbackName, "glyphs_covered": covered,
            "layout_fragments": fragments, "line_fragments": lineFragments,
            "accessibility_role": h.textView.accessibilityRole()?.rawValue ?? "",
            "accessibility_value_exact": axExact,
            "textkit2": h.usesTextKit2,
        ])
    }
}
