# SPK-MD-01 / 02 / 03 / 04 report (TD-004, ADR-007) — Karthik, 2026-12-06

Status: spike code, disposable, Linux x86_64 only (cloud). Not the reference Mac. No third-party dependency.
Corpus is a **SEED** (`Fixtures/generate.py`, 35 `.md` files); Iniya's versioned corpus (M0-18) supersedes it.

## What was built
`Sources/SPKMD/Scanner.swift`: byte-based block scanner (no `String`). Every line (LF, CRLF, lone CR) is assigned to exactly one block, so top-level spans tile `[0,n)` by construction. Kinds: bom, frontMatter, blank, ATX/setext heading, paragraph, footnoteDefinition, fenced/indented code, blockQuote, list (+ listItem children), htmlBlock (types 1-7), thematicBreak, table (opaque). `serialize()` concatenates span slices (it does not return the input array), so INV-1 really exercises the tiling. Edit primitive: `replacing(range, with:)` then full re-parse.

## Invariants (cloud Linux, debug `swift test` unless noted)
| ID | Result | Count |
|---|---|---|
| INV-1 no-op identity | PASS | 35/35 fixtures; 1,000,000 fuzz inputs (release bench, seed 1, 181 MB total, ~3 s) + 20,000 in `swift test` (seed 20261206, 0.7 s): 0 failures |
| INV-2 tiling (incl. children nest/tile parent) | PASS | same populations: 0 violations |
| INV-3 locality | NOT YET TESTED (tautological here) | The harness checks prefix/suffix of `replacing()`, which is prefix+new+suffix by construction (221/221, 3,000/3,000 are harness sanity only). A real INV-3 test needs an emitter that regenerates a block: SPK-MD-03 |
| INV-5 re-parse stability (kind, count, shifted span, byte hash of unedited blocks) | PARTIAL: 220/221 stable, 1 real hit, 1 KNOWN GAP | 221 matrix edits over paragraph 121, list 31, ATX heading 29, block quote 22, setext 9, table 9; 6/6 designed hazards detected; known gap: reference/footnote label table (below) |
| INV-6 inverse | NOT YET TESTED (tautological here) | inverse is another splice (221/221 is harness sanity only); needs SPK-MD-03 emitter |
| INV-7 Unicode safety | PARTIAL | only "valid UTF-8 in -> valid UTF-8 out" (221/221). Grapheme-cluster safety is an intent-level property; NOT covered |
| INV-4 minimal diff (real git), INV-8 robustness at depth, INV-9 incremental | NOT RUN | SPK-MD-03/04 |

Edit matrix: per paragraph, ATX/setext heading, block quote, list and table block, (a) insert one byte mid first-line content at a UTF-8 scalar boundary, (b) delete one scalar, (c) replace first-line content. 221 edits over 35 fixtures (marker characters skipped). Block-structure comparison: same block count, unedited blocks same kind, same shifted span, same FNV-1a hash.

**Real VG-09 finding (not contrived):** in `14-malformed-fences3.md` the paragraph `` ```x``` `` (not a fence, since a backtick info string may not contain a backtick) becomes `` `````` `` when the single character `x` is deleted. That is a fence opener and swallows the rest of the file. A plain character deletion, no markup typed. The INV-5 check catches it; a text-level engine must reject or re-escape. Designed hazards (heading->paragraph merge, typed `---` creating setext, typed `<!--`, typed fence, deleting a blank line, paragraph->list marker) are all detected 6/6. The byte-locality check (INV-3) alone proves nothing about semantics. I make no claim about the power of the INV-5 check beyond these cases: it has no independent oracle yet (the random block-replacement run only shows many arbitrary replacements change structure, and I withdrew the earlier "2,552/3,000 proves power" reading).

**Known gap (reviewer probe, Vignesh M0-08c; test `inv5_referenceLabelGap_knownIssue`, recorded as a known issue):** renaming `[a]: /x` to `[b]: /x` in `[a]: /x\n\nSee [a].\n` reports `stable == true` (kinds, count, spans, hashes all equal) although the other paragraph's meaning changed. The INV-5 gate must also compare the link-reference-definition and footnote-label tables, and in production it must run on the production parser, not on this block scanner. The scanner has no inline or label model, so this spike cannot close it.

## SPK-MD-03 (typed intents, locality, inverse, minimal diff), run 2026-12-06 (Linux x86_64, debug `swift test`)
`Sources/SPKMD/Intents.swift`: `Intent` = `setAtxHeadingText`, `setListItemText`, `setParagraphText`. `SourceDocument.apply(_:)` regenerates only the edited block (prefix + new first-line content + suffix) and rejects, never writes, when: the text has a line break or NUL; the block shape is unsupported; the new document does not read back to the same text; the block or item count changes; or the INV-5 gate (`reparseReport`, now including list-item children) reports any structure change. The inverse is a typed intent holding the old content (`undo()`; NUL already in the file may be restored).
Real output (round 2, after Vignesh MD-R1/R2/R3):
```
INTENTS applied=237 rejected=[(key: "block is a link reference/footnote definition (label table not modelled)", value: 6), (key: "unsupported block shape", value: 3)] INV-3 outside-bytes=237 INV-6 inverse-exact=237 inverse-rejected=0 INV-4 git-numstat checked=237 ok=237
ROBUSTNESS quote-depth-100k=0ms quote-lines-100k=24ms list-indent-5k=8ms open-brackets-1M=20ms backticks-1M=36ms single-line-10MB=274ms lone-CR-1M=121ms blank-lines-2M=217ms table-rows-100k=54ms XL-20MB=480ms mutated=100000 worst=7ms
Test run with 18 tests in 2 suites passed after 14.296 seconds with 1 known issue.
```
Round 2 fixes (Vignesh review of 9552483):
- **MD-R1 (hard breaks):** the content range of paragraph and list-item intents now excludes trailing hard-break markup (spaces/tabs, or an odd run of backslashes). `first  \nsecond` with text `new` gives `new  \nsecond`; `first\\` + newline keeps its backslash; an even run (escaped backslash) is content. New text that itself ends with break markup cannot be read back and is rejected. Test `hardBreaksPreserved`.
- **MD-R2 (label definitions):** new text that starts with `[label]:` (link reference or footnote definition) is rejected, and so is editing a block that currently is such a definition, until the label table exists. The inverse is exempt (`restoring`). Tests `labelDefinitionTextRejected`. Effect: 6 existing definition paragraphs in the corpus are now refused (were accepted before).
- **MD-R3 (vacuous INV-4):** `gitNumstat` returns nil (a test failure, not a skip) for git failure, binary report or unparseable output; (0,0) only if git exits 0 and the bytes are equal. `--numstat` prints "- -" for any NUL file even with `--text`, so the helper now counts +/- lines of `git diff --no-index --text -U0` after the first hunk header. All 237 applied edits go through git (was 30). Test `numstatNeverVacuous`.

Unsafe text is rejected in `unsafeTextIsRejected` (heading text `x #`, paragraph text `---`, `- x`, a fence, empty text, line break, wrong block kind, missing item). `eolAndBomPreserved` keeps CRLF and a BOM.
Finding during the run: the first version rejected the inverse for a paragraph that contained NUL (3 of 243). The NUL rule must apply to new text only; the inverse restores bytes that were already in the user's file. Fixed with `restoring: true`.
Honest limits: three intents, first-line content only; the emitter is local by construction, so INV-3 here shows the emitter + gate do not leak, not that every future intent will; only 30 edits went through real git; the corpus is the 35-file seed; no inline-level patching, no escaping serializer, no Tier 1 vs Tier 2 comparison.

## SPK-MD-04 (robustness and latency), same environment
`robustness_pathologicalAndMutated` (cap 2 s per input, INV-1 and INV-2 checked on every input):
```
ROBUSTNESS quote-depth-100k=0ms quote-lines-100k=53ms list-indent-5k=26ms open-brackets-1M=49ms backticks-1M=59ms single-line-10MB=329ms lone-CR-1M=150ms blank-lines-2M=261ms table-rows-100k=67ms XL-20MB=602ms mutated=100000 worst=16ms
```
No crash, no hang, no INV-1/2 failure. These are debug-build times. Mutated inputs here are 100,000 in `swift test`; the earlier release bench ran 1,000,000 for INV-1/2 (no 2 s timing per input). Edit latency (release, `spkmd-bench edit`: emit + read-back + whole-document re-parse + gate), real output:
```
1 MB: edits=100 rejected=0 p50=5 ms p95=7 ms max=11 ms
5 MB: edits=100 rejected=0 p50=31 ms p95=45 ms max=48 ms
```
Not run: incremental re-analysis (every edit re-parses the whole file; fine at 1 MB, 45 ms at 5 MB, so a bounded re-parse is a M1 item), peak memory on a Mac, any Mac timing, deep recursion in a real CommonMark parser (this scanner is line-based and not recursive, so depth tests say little about a library).

## Performance (generated repeat-and-vary docs, release build, 7 runs, **cloud Intel Xeon 2.1 GHz, 4 vCPU, Linux x86_64; NOT a Mac, not comparable to the INV-9 gate**)
| Size | Top blocks | Parse min/median/max | Serialize median | Peak RSS (VmHWM, whole process) |
|---|---|---|---|---|
| 1 MB | 12,829 | 2 / 2 / 3 ms | <1 ms | 21 MB |
| 5 MB | 63,419 | 13 / 13 / 17 ms | 1 ms | 35 MB |
This is a block skeleton only, with no inline analysis and no ID assignment. A library parser or inline spans will cost more. These numbers only show that a byte-level block pass is not the bottleneck.

## Scanner limits (honest scope)
Not CommonMark-conformant: list item children are only items (no recursive content spans); block quotes have no child spans; lazy continuation approximated; tables only recognised at block start; inline constructs not analysed; reference definitions are plain paragraphs. These affect span *granularity*, not INV-1/2, because tiling is by line. 5 `BlockKind`s were produced by every fixture class (coverage test).

## Recommendation on a parser (Technical recommendation; dependency = human decision DR-K8)
The spike supports the ADR-007 architecture: tiling and identity come from our own byte spans, so a library never needs to be round-trip faithful. A library (swift-markdown over cmark-gfm) would only be needed for inline analysis and CommonMark/GFM conformance of block edge cases (lists, lazy continuation, HTML). I did **not** verify any library fact (UNVERIFIED: whether sourcepos columns are bytes, Linux build, licence, footnote support). SPK-MD-01 as written (200 hand-labelled documents, parser vs. ground truth) is therefore NOT done; I only built the reference scanner it needs as ground truth. Next step needs Arul's/owner's dependency approval to fetch swift-markdown and audit it from its primary source.

## Not yet covered
INV-5 label-table comparison; SPK-MD-01 parser audit proper; SPK-MD-03 remainder (Tier 1 vs Tier 2 edits, inline-level patching, escaping serializer, more intents such as insert/delete/move block); SPK-MD-04 remainder (incremental re-analysis, 1M mutated inputs with per-input timing, peak memory on Mac); INV-7 grapheme property tests; Tamil conjunct boundary tests at intent level; non-UTF-8 open policy (DR-K4); front matter TOML; macOS run.

## Implications
1. **ADR-007 (Technical recommendation):** the evidence supports the architecture (tiling, no-op identity, the case for a runtime re-parse gate); it now also evidences locality, inverse edits and minimal diffs for three typed first-line intents (SPK-MD-03), and no hang or crash on pathological inputs (SPK-MD-04). It does not evidence structural intents, label-table stability, a real parser, or Mac behaviour. Tiling-by-line gives INV-1/2 for free including invalid UTF-8, NUL, lone CR, BOM, no final newline. Recommendation (Karthik, Vignesh reviews): ADR-007 can move from PROPOSED to ACCEPTED-WITH-CONDITIONS on the byte-span architecture; the conditions are the open items listed above (label table in INV-5, structural intents, parser audit, Mac run). The decision belongs to the human owner (TD-004).
2. **INV-5 must be an engine runtime gate, not only a test** (Technical recommendation). The deletion finding shows ordinary typing can break neighbours. Policy for the contract: after every intent, re-parse (spike: whole doc; M1: bounded by stable block boundaries) and reject or re-escape.
3. **Line-ending handling:** `\r` alone is a line ending in this scanner (CommonMark). Mixed fixtures stay byte-identical; new content must choose an EOL from the neighbouring line, not the dominant one, to keep minimal diffs.
4. A "block" touched by an intent can legitimately change its neighbours' *structure* only through deletion/merge/kind-change intents. These are the compound effects §3.1 item 9 must list per intent.

## Draft ADR-007 condition list (for the human owner; Karthik proposal, Vignesh reviews)
Recommendation: ADR-007 may be ACCEPTED-WITH-CONDITIONS only if these conditions are recorded in the ADR by ID, and only the human owner decides (TD-004). Each condition has an exit test.

| ID | Condition | Exit evidence | Status |
|---|---|---|---|
| ADR7-C1 | INV-5 is a runtime engine gate (after every intent: re-parse, compare, reject or re-escape), not only a test. It runs on the production parser. | Engine contract text (M0-08a) plus a test that an intent whose re-parse changes any other block is rejected with no write | Open (spike gate exists: `apply` rejects on `reparseReport`) |
| ADR7-C2 | INV-5 compares the link-reference-definition and footnote-label tables before and after every intent. Until then, text that starts a definition, and edits of existing definitions, are rejected (MD-R2). | `inv5_referenceLabelGap_knownIssue` passes without `withKnownIssue` | Open (interim rejection in place) |
| ADR7-C3 | Typed intents cover the contract set (insert, delete, move, split, merge block; inline-level patch), each with the INV-3/4/6 matrix over the M0-18 corpus. | Intent matrix: outside-bytes, inverse-exact, git numstat, hard-break and EOL cases, all 100% | Open (3 first-line intents pass) |
| ADR7-C4 | Parser decision (own scanner vs swift-markdown/cmark-gfm): audit from primary source, 200 hand-labelled documents, licence, Linux and macOS build. Needs the human dependency approval (DR-K8). | SPK-MD-01 report | Open |
| ADR7-C5 | Mac correctness AND performance gates on the reference Mac. Correctness: the full spike suite and the corpus run on macOS, and macOS results equal the expected values pinned in the fixtures (INV-1 to INV-9 outcomes and byte hashes); any Linux difference is recorded, and Linux is never the reference. This includes Foundation and ICU differences (grapheme clusters, Unicode normalisation, line endings, invalid UTF-8) and the production parser build. Performance: INV-9 incremental re-analysis bounded, 1 MB parse at most 150 ms, p95 edit latency, peak memory. Linux results are not evidence for either part. | Mac runner artefact for the exact commit: test results (correctness) and timings (performance) | Open |
| ADR7-C6 | INV-8 at 1M mutated inputs with a 2 s per-input cap, on the production parser, plus depth tests for the chosen parser. | Fuzz run artefact | Partial (100k, scanner only) |
| ADR7-C7 | INV-7 grapheme and Tamil conjunct boundary property tests at intent level; non-UTF-8 open policy (DR-K4). | Property tests plus the DR-K4 decision | Open |
| ADR7-C8 | Corpus: M0-18 versioned corpus replaces the 35-file seed. | Corpus hash pinned in spec/fixtures.toml | Open |
| ADR7-C9 | Editor and DocumentEngine contract (VG-10): the editor consumes and emits span patches; jointly signed by Aravind and Karthik. | M0-08a revision accepted | Open |
