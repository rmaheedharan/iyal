# SPK-ED: TextKit 2 editor spike (M0-11b / M1-04)

- **Owner:** Aravind. **IDs:** TD-003, SPK-ED-01..03. **Decision:** EDITOR-SPIKE-001 (TextKit 2 only, no new dependency).
- **Time box:** 1 day (2026-12-19). **Status:** DONE for the three asked checks. TD-003 ADR draft below (PROPOSED; the owner decides TD-003).
- **Evidence:** workflow `spike-editor`, job `spk-ed-textkit2`, run [50473514696](https://github.com/rmaheedharan/iyal/actions/runs/50473514696) on commit 299e43b: 6 tests, 0 failures. Repeat run [50475070658](https://github.com/rmaheedharan/iyal/actions/runs/50475070658) on 7c6c5b1 (after review fix B1): 6 tests, 0 failures, same correctness results, typing p95 6.8 to 7.1 ms. macOS 26.7.3 (25G342), Xcode 26.6, GitHub-hosted `macos-26` (arm64, virtual, no real GPU). The JSON files are in the artifact `spk-ed-evidence-<run>-<attempt>`.

## Setup under test

One `NSTextView(usingTextLayoutManager: true)` in a real window and scroll view, plain text (`isRichText = false`),
system font 14 pt, all automatic text changes off (quotes, dashes, replacement, spelling, links, data detectors,
completion, smart insert/delete), one `UndoManager` from the delegate. Edits go through `insertText(_:replacementRange:)`,
the same call a key press or input method uses. The UTF-8 BOM stays outside the editor text. Each test checks that
the view never switched to TextKit 1 (`willSwitchToNSLayoutManagerNotification`); it never did.

## Results

| Check | Gate | Result |
|---|---|---|
| Round trip of the M0-18 corpus | byte-exact | **21/21 valid UTF-8 files exact** (BOM, CRLF, mixed endings, no final newline, empty, NFD, ZWJ emoji, RTL, U+2028/2029, NUL, Tamil, malformed). 3 non-UTF-8 files are the engine's job (DR-K4) and never reach the editor. |
| 40 scripted edits per fixture, 9 fixtures (360 edits) | 0 bytes changed outside the edited span | **0 span failures** |
| Undo all / redo all after the 40 edits | byte-exact, one stack | **9/9 exact both ways**; 40 undo steps each; Edit menu name "Typing" |
| Typing, size M (10,000 lines, 275 KB) | p95 <= 33 ms | **p95 9.06 ms**, Latin p50 3.1 ms, max 26.9 ms |
| Typing, size L (50,000 lines, 1.4 MB) | p95 <= 50 ms, no stall > 100 ms | **p95 9.15 ms**, max 28.7 ms |
| Typing, size S (1,000 lines) | p95 <= 33 ms | p95 9.03 ms, max 23.2 ms |
| Open (load + first visible layout + draw) | S 300 ms, M 1 s, L 3 s | S 5.8 ms, M 12.0 ms, L 14.4 ms |
| Tamil, 80 compositions (20 words x paragraph, heading, list, table cell) | 0 lost or duplicated characters | **0 lost, 0 duplicated**; marked text shown 100%; 2 cancels left nothing; Tamil99-style direct keys OK |
| Change notifications during marked (provisional) text | recorded | `NSText.didChangeNotification` fired **0 times** while text was marked (188 for commits); now asserted. `NSTextStorage` edit notifications fired **368 times** while text was marked (190 committed): a storage-level hook sees provisional text. |
| Tamil font and layout | glyphs present | fallback font `.SFTamil-Regular`, all glyphs covered; 23 layout fragments for `tamil.md` |
| Accessibility value | equals the text | `AXTextArea`, value byte-exact for `tamil.md` |

Typing numbers measure main-thread work per key (insertText, viewport layout, `displayIfNeeded`), 300 Latin and
300 Tamil keys in the middle of the document. They are not keydown-to-photon latency. Tamil p95 was 9.2 to 10.7 ms.
The typing gates are **recorded, not asserted** (a shared virtual runner is not a stable timing host): a green test run
cannot show a speed regression. Read `all_pass` in `SPK-ED-03-typing-speed.json` as the gate result (true in both runs).

### Findings (for the engine and the editor contract)

1. **Return in a CRLF file inserts LF (0x0A).** Without a fix, typing in a CRLF file makes mixed endings. The editor
   must map Return to the file's line ending (or the engine must, on the edit intent). Not a TextKit 2 blocker.
2. **Rich paste becomes plain text** (RTF with bold gives `Bold தமிழ்`, no styling). This is what a source editor needs.
3. **Backspace on Tamil removes one code point, not the whole cluster:** after `கொ` it leaves `க`; after `க்ஷ` it leaves `க்`.
   This is the normal macOS behaviour for Indic scripts. Right Arrow moves by whole clusters (`க்ஷ` and `ஸ்ரீ` are one stop each).
   Nila to confirm this is the wanted UX.
4. **Open time is low because TextKit 2 lays out only the visible part.** Scroll bar height is estimated; fast scroll on L
   is not yet measured.
5. **Marked text reaches the text storage.** Only `didChangeNotification` stays silent during an input-method
   composition; `NSTextStorage` edits fire for every provisional step. The edit-intent hook must check `hasMarkedText()`
   and hold marked edits until commit (ADR condition 6).
6. **Automatic text changes must be off by default** in the source editor, or typing can change the user's bytes
   (smart quotes, dashes, autocorrect). This needs a UX and owner default (see conditions).

### Not covered in this time box (honest limits)

- A real input method (Tamil Anjal / Tamil99 keyboards, Japanese, Chinese, Korean, emoji picker): the test sends the
  same NSTextInputClient calls an input method sends, but a person typing with the real keyboards is a Mac check.
- VoiceOver script, keyboard-only scenarios (SPK-ED-01), real frame latency in Instruments, scroll, typing while
  background parsing runs, 50 open/close memory cycles.
- Undo with AppKit event grouping (the tests use one manual undo group per edit), and undo after an external reload.
- Paste through the full Cmd-V `paste:` path (the test uses `readSelection(from:)`).
- Rendering of block visuals (tables, Mermaid, images) and the projection through DocumentEngine edit intents
  (needs the engine stub; SPK-ED-02 full).
- L fixture is 1.4 MB, not 2.5 MB as planned (shorter lines); typing cost did not grow from S to L, so this is unlikely to change the result.

## ADR draft: TD-003 editor surface (PROPOSED)

- **Status:** ACCEPTED by the owner, 2026-12-19 (EDITOR-TK2-001), with conditions 1 and 3 to 7. Condition 2 is replaced by TEXTSUBST-001. Proposed by Aravind, 2026-12-19.
- **Context:** IYAL must keep user Markdown byte-exact (AC-DOC-006/007/008), type fast on large files (AC-NFR-001), and
  work with input methods including Tamil. EDITOR-SPIKE-001 limited the spike to TextKit 2 with no new dependency.
- **Decision (proposed):** The M1 editor surface is a native AppKit `NSTextView` on TextKit 2 (`NSTextLayoutManager`),
  editing Markdown source text. DocumentEngine owns the bytes, BOM and line endings; the editor emits edits from
  `insertText`/`shouldChangeText` as edit intents. The editor sends no marked (provisional) text to the engine: this
  is a rule for the edit hook (condition 6), not something AppKit gives for free.
  The view must never switch to TextKit 1; a test fails if it does.
- **Evidence:** this note and runs 50473514696 and 50475070658 (byte-exact round trip 21/21, 360 edits 0 span
  failures, undo/redo exact, typing p95 7 to 9 ms on M and L, 80 Tamil compositions with 0 lost characters).
  The evidence supports a PROPOSED decision. It is **not** a full pass of the M0-03 plan gates: these stay open:
  typing gates recorded not asserted, real input methods, VoiceOver and keyboard-only, scroll, memory over open/close
  cycles, typing while background parsing runs, real frame latency, block visuals.
- **Conditions before M1 editor work is called done:**
  1. Return and paste insert the file's own line ending (finding 1), with a test.
  2. ~~Source-editor defaults: automatic quote, dash, text replacement and spelling correction OFF.~~ Replaced 2026-12-19 by TEXTSUBST-001: these are ON by default, as in other Mac apps; a guard for Markdown-breaking places is task M1-33.
  3. Manual Mac check with real Tamil, Japanese, Chinese, Korean input sources and the emoji picker (Mac runner queue entry
     only if a GitHub runner cannot do it).
  4. VoiceOver and keyboard-only script (AC-UX-001/002, AC-DOC-009) on the real editor.
  5. Block visuals (tables, code, Mermaid, images) as TextKit 2 layout fragments or attachment views get their own small spike
     when M1 reaches them, with the same "no TextKit 1 fallback" test.
  6. The edit-intent hook checks `hasMarkedText()` and ignores or holds marked edits until commit, with a test at the
     hook's own level (text storage edits do fire during marked text, finding 5).
  7. Undo with the product's real grouping, undo after an external reload, and Cmd-V paste with RTF plus plain text are
     tested in M1.
- **Consequences:** No web view or third-party editor. Native IME, spell check, Services and Writing Tools come from AppKit.
  The rich block look must be built in TextKit 2 ourselves; that is the main remaining risk, and it is limited to the
  editor surface (hold point fallback per D-21; M1 scope unchanged).

## How to run

On a Mac: `swift test --package-path Spikes/SPK-ED`. In CI: workflow `spike-editor` (not a required check)
runs on PRs that change `Spikes/SPK-ED/**` or the workflow, and uploads the artifact `spk-ed-evidence-<run>-<attempt>`.

| Test | Evidence file |
|---|---|
| `RoundTripTests.testCorpusRoundTripIsByteExact` | `SPK-ED-02-corpus-round-trip.json` |
| `RoundTripTests.testScriptedEditsStayInsideTheirSpanAndUndoIsByteExact` | `SPK-ED-02-scripted-edits.json` |
| `RoundTripTests.testReturnInCRLFFileAndRichPasteAreRecorded` | `SPK-ED-02-findings.json` |
| `TypingSpeedTests.testTypingSpeedOnSizeLadder` | `SPK-ED-03-typing-speed.json` |
| `TamilInputTests.testEightyTamilCompositionsLoseNothing` | `SPK-ED-03-tamil-compositions.json` |
| `TamilInputTests.testTamilClustersFontAndAccessibilityAreRecorded` | `SPK-ED-03-tamil-clusters.json` |
