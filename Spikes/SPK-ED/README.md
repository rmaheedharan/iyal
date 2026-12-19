# SPK-ED: TextKit 2 editor spike (M0-11b / M1-04)

- **Owner:** Aravind. **IDs:** TD-003, SPK-ED-01..03. **Decision:** EDITOR-SPIKE-001 (TextKit 2 only, no new dependency).
- **Time box:** 1 day (2026-12-19). **Status:** IN PROGRESS. Results are filled in from the GitHub macOS runner.

## What this spike checks

| Check | Test | Evidence file |
|---|---|---|
| Byte-exact round trip of every valid UTF-8 file in the M0-18 corpus | `RoundTripTests.testCorpusRoundTripIsByteExact` | `SPK-ED-02-corpus-round-trip.json` |
| 40 scripted edits per fixture change bytes only inside the edited span; undo all and redo all are byte-exact | `RoundTripTests.testScriptedEditsStayInsideTheirSpanAndUndoIsByteExact` | `SPK-ED-02-scripted-edits.json` |
| Findings: Return in a CRLF file, rich-text paste | `RoundTripTests.testReturnInCRLFFileAndRichPasteAreRecorded` | `SPK-ED-02-findings.json` |
| Typing cost and open time on the S/M/L size ladder | `TypingSpeedTests.testTypingSpeedOnSizeLadder` | `SPK-ED-03-typing-speed.json` |
| 80 Tamil compositions (input-method calls) lose nothing; provisional text never reaches the engine view | `TamilInputTests.testEightyTamilCompositionsLoseNothing` | `SPK-ED-03-tamil-compositions.json` |
| Tamil caret, Backspace, font fallback, layout, accessibility value | `TamilInputTests.testTamilClustersFontAndAccessibilityAreRecorded` | `SPK-ED-03-tamil-clusters.json` |

Every check also confirms the view stayed on TextKit 2 (no switch to TextKit 1).

## How to run

On a Mac: `swift test --package-path Spikes/SPK-ED`. In CI: workflow `spike-editor` (not a required check)
uploads the artifact `spk-ed-evidence-<run>-<attempt>`.
