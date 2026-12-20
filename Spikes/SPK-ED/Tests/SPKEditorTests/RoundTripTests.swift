import AppKit
import SPKEditor
import XCTest

/// SPK-ED-02 (editor-surface part): byte-exact source round trip through a TextKit 2 NSTextView.
final class RoundTripTests: XCTestCase {

    /// Every valid UTF-8 file of the M0-18 corpus goes into the editor and comes out byte for byte.
    @MainActor
    func testCorpusRoundTripIsByteExact() throws {
        let files = SpikeFixtures.markdownFiles()
        XCTAssertGreaterThan(files.count, 20, "corpus not found")
        var rows: [[String: Any]] = []
        var exact = 0, mismatched = 0, notUTF8 = 0
        let h = EditorHarness()
        defer { h.close() }
        for (rel, url) in files {
            let data = try Data(contentsOf: url)
            guard let src = SourceCodec.decode(data) else {
                notUTF8 += 1
                rows.append(["file": rel, "bytes": data.count, "result": "not-utf8 (engine path, DR-K4)"])
                continue
            }
            h.load(src.text)
            h.display()
            let out = SourceCodec.encode(h.text, hasBOM: src.hasBOM)
            let ok = out == [UInt8](data)
            if ok { exact += 1 } else { mismatched += 1 }
            XCTAssertTrue(ok, "\(rel): bytes changed by the editor")
            rows.append(["file": rel, "bytes": data.count, "bom": src.hasBOM, "result": ok ? "exact" : "CHANGED"])
        }
        XCTAssertTrue(h.usesTextKit2, "editor fell back to TextKit 1")
        Evidence.write("SPK-ED-02-corpus-round-trip", [
            "files": files.count, "exact": exact, "changed": mismatched, "not_utf8": notUTF8,
            "textkit2": h.usesTextKit2, "rows": rows,
        ])
        XCTAssertEqual(mismatched, 0)
    }

    /// 40 scripted edits per fixture through the typing path. After each edit the bytes must differ from the
    /// previous bytes only inside the edited span. Then undo all (byte-identical to the original) and redo all
    /// (byte-identical to the edited text).
    @MainActor
    func testScriptedEditsStayInsideTheirSpanAndUndoIsByteExact() throws {
        let targets = ["FX-MD-05/tamil.md", "FX-MD-05/nfd.md", "FX-MD-05/emoji.md", "FX-MD-05/scripts.md",
                       "FX-MD-04/crlf.md", "FX-MD-04/mixed-endings.md", "FX-MD-03/unsupported.md",
                       "FX-MD-06/malformed.md", "FX-MD-07/ladder-block.md"]
        let pool = ["x", " ", "\n", "வணக்கம்", "க்ஷ", "ஸ்ரீ", "கொ", "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}",
                    "**b**", "| c |", "`code`", "e\u{0301}", "", "\t", "> ", "```\n"]
        var rows: [[String: Any]] = []
        var totalEdits = 0, spanFailures = 0, undoFailures = 0, redoFailures = 0
        var undoNames = Set<String>()
        for (fi, rel) in targets.enumerated() {
            let data = try SpikeFixtures.load(rel)
            let src = try XCTUnwrap(SourceCodec.decode(data), rel)
            let h = EditorHarness(manualUndoGroups: true)
            defer { h.close() }
            h.load(src.text)
            var rng = SplitMix64(seed: 0xED02 &+ UInt64(fi))
            var failuresHere = 0
            for _ in 0..<40 {
                let before = h.text
                // Grapheme boundaries in UTF-16 offsets, so edits never split a cluster (a real caret cannot).
                var bounds = [0]
                var off = 0
                for ch in before { off += ch.utf16.count; bounds.append(off) }
                let i = Int(rng.next() % UInt64(bounds.count))
                let j = min(bounds.count - 1, i + Int(rng.next() % 3))
                var repl = pool[Int(rng.next() % UInt64(pool.count))]
                if i == j && repl.isEmpty { repl = "x" }
                let range = NSRange(location: bounds[i], length: bounds[j] - bounds[i])
                let ns = before as NSString
                let prefix = ns.substring(to: range.location)
                let suffix = ns.substring(from: NSMaxRange(range))
                h.applyEdit(range: range, replacement: repl)
                h.display()
                totalEdits += 1
                let after = SourceCodec.bytes(h.text)
                let p = SourceCodec.bytes(prefix), s = SourceCodec.bytes(suffix), r = SourceCodec.bytes(repl)
                let ok = after.count == p.count + r.count + s.count
                    && Array(after.prefix(p.count)) == p
                    && Array(after.suffix(s.count)) == s
                    && Array(after[p.count..<(p.count + r.count)]) == r
                if !ok { spanFailures += 1; failuresHere += 1 }
                let name = h.undo.undoActionName
                if !name.isEmpty { undoNames.insert(name) }
            }
            let edited = SourceCodec.bytes(h.text)
            let undoSteps = h.undoAll()
            let undoOK = SourceCodec.encode(h.text, hasBOM: src.hasBOM) == [UInt8](data)
            let redoSteps = h.redoAll()
            let redoOK = SourceCodec.bytes(h.text) == edited
            if !undoOK { undoFailures += 1 }
            if !redoOK { redoFailures += 1 }
            XCTAssertEqual(failuresHere, 0, "\(rel): bytes changed outside an edited span")
            XCTAssertTrue(undoOK, "\(rel): undo all is not byte-identical to the original")
            XCTAssertTrue(redoOK, "\(rel): redo all is not byte-identical to the edited text")
            XCTAssertTrue(h.usesTextKit2, "\(rel): fell back to TextKit 1")
            rows.append(["file": rel, "edits": 40, "span_failures": failuresHere, "undo_steps": undoSteps,
                         "redo_steps": redoSteps, "undo_exact": undoOK, "redo_exact": redoOK,
                         "textkit2": h.usesTextKit2])
        }
        Evidence.write("SPK-ED-02-scripted-edits", [
            "edits": totalEdits, "span_failures": spanFailures, "undo_failures": undoFailures,
            "redo_failures": redoFailures, "undo_action_names": undoNames.sorted(), "rows": rows,
        ])
    }

    /// Findings the engine must handle (recorded, not pass/fail): what Return inserts in a CRLF file, and
    /// what a rich-text paste puts into the plain-text source.
    @MainActor
    func testReturnInCRLFFileAndRichPasteAreRecorded() throws {
        let src = try XCTUnwrap(SourceCodec.decode(try SpikeFixtures.load("FX-MD-04/crlf.md")))
        let h = EditorHarness(manualUndoGroups: true)
        defer { h.close() }
        h.load(src.text)
        let firstLineEnd = (src.text as NSString).range(of: "\r\n").location
        XCTAssertNotEqual(firstLineEnd, NSNotFound, "crlf.md has no CRLF")
        let byteStart = SourceCodec.bytes((src.text as NSString).substring(to: firstLineEnd)).count
        h.textView.setSelectedRange(NSRange(location: firstLineEnd, length: 0))
        let before = SourceCodec.bytes(h.text)
        h.undo.beginUndoGrouping()
        h.textView.insertNewline(nil)
        h.undo.endUndoGrouping()
        let after = SourceCodec.bytes(h.text)
        let inserted = after.count > before.count ? Array(after[byteStart..<(byteStart + after.count - before.count)]) : []

        // Rich paste: RTF with bold plus a plain-text flavour on a private pasteboard.
        let pb = NSPasteboard(name: NSPasteboard.Name("org.iyal.spk-ed.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        pb.clearContents()
        let rich = NSAttributedString(string: "Bold தமிழ்", attributes: [.font: NSFont.boldSystemFont(ofSize: 20)])
        let rtf = try XCTUnwrap(rich.rtf(from: NSRange(location: 0, length: rich.length), documentAttributes: [:]))
        pb.declareTypes([.rtf, .string], owner: nil)
        pb.setData(rtf, forType: .rtf)
        pb.setString("Bold தமிழ்", forType: .string)
        h.load("A\n")
        h.textView.setSelectedRange(NSRange(location: 1, length: 0))
        h.undo.beginUndoGrouping()
        let pasted = h.textView.readSelection(from: pb)
        h.undo.endUndoGrouping()
        let pastedText = h.text

        Evidence.write("SPK-ED-02-findings", [
            "return_in_crlf_file_inserts_hex": inserted.map { String(format: "%02X", $0) },
            "rich_paste_read": pasted,
            "rich_paste_result_is_plain": SourceCodec.bytes(pastedText) == SourceCodec.bytes("ABold தமிழ்\n"),
            "rich_paste_result": pastedText,
        ])
        XCTAssertTrue(h.usesTextKit2)
    }
}
