# SPK-MD-01 parser audit (DR-K8, ADR7-C4)

**Status: ACCEPTED by the owner on 2026-12-07 (DR-K8-PARSER-003), at `spike/md-01` 585b936, with the five M1 conditions below. Earlier PROVISIONAL wording in this file is historical.**

Author: Karthik. Date: 2026-12-06. Reviewer: Vignesh. SUPERSEDED in part by the SPK-MD-05 update below: the parser was built, vendored and measured; reviews of SPK-MD-05 by Vignesh and Yazhini are in `implementation/audit/SPK-MD-05-REVIEW-*.md`.
Scope: choose a CommonMark/GFM parser for Swift on macOS that gives exact source spans.
Rule from ADR-007: our own byte spans tile the file, so a library never needs to be round-trip faithful. The parser is read-only: it is used for inline analysis, conformance of block edge cases and the INV-5 gate. We never write the file from a parser tree.

How I checked: `git ls-remote`, shallow clones of the sources, and the repo files (Package.swift, LICENSE, changelog, headers). (Original text, superseded by SPK-MD-05: at the time of this audit I did not build anything and did not run any parser on our corpus; the build, corpus, fuzz and macOS evidence now exist, see the update below and `cmark/VENDOR.md`.) Anything not read from those files is marked UNVERIFIED. The GitHub API was not available for these repos, so star counts, issue counts and maintainer lists are UNVERIFIED.

## Owner question (read this first)
**May IYAL add one parser dependency, a CommonMark/GFM C library used read-only? Pick one:**

1. **Recommended: B2, upstream `github/cmark-gfm` vendored at tag `0.29.0.gfm.14`** (BSD-2-Clause, with MIT parts; we write the SwiftPM packaging). Main risk: packaging work, and we may lose a few fork-only source-position fixes.
2. **B1: the Swift project's `swift-cmark`, pinned, plus our own fork patch for the gfm.14 fix** (BSD-2-Clause). Main risk: we own a fork until the Swift project fixes the use-after-free; no tag has the fix today.
3. **C: no dependency, own scanner only** (our code). Main risk: weak conformance and a weak INV-5 gate for lists, lazy continuation and footnotes.

(`swift-markdown`, option A, is not offered: Apache-2.0 with Runtime Library Exception, no footnotes or autolinks, and it depends on the same swift-cmark branch, so it has the same missing gfm.14 fix.)

This is a PRELIMINARY recommendation. It is not final until the corpus/runner work is done: build the chosen option on the macOS runner, run the 200-document labelled corpus including the six position-mapping cases above, run the fuzz cap (ADR7-C6), and measure the 1 MB parse time (ADR7-C5).

Why B2 first: it is the only source that has the security fixes today. The Swift project's `swift-cmark` and every `swift-6.x-RELEASE` tag have gfm.12 but not the gfm.14 use-after-free fix (see "Security pin"). Details, risks and the cost of each choice follow below.

## Summary table

| | A. swift-markdown | B. swift-cmark (cmark-gfm) direct | C. Own scanner only | D. Down | E. md4c |
|---|---|---|---|---|---|
| Licence | Apache-2.0 with Runtime Library Exception (file header); NOTICE present | BSD-2-Clause (COPYING, John MacFarlane). COPYING read in full (170 lines): MIT for houdini (Vicent Marti), buffer/chunk (GitHub) and utf8 (utf8proc-derived); CC-BY-SA 4.0 only for `test/spec.txt`, and BSD-2 for the test software. Test files are not linked into the app, so none of the CC-BY-SA text ships. Attribution notice for BSD-2 and MIT files is required in the app | ours | MIT | MIT |
| Last release | semver tag 0.9.0, 2026-09-21; also a `swift-6.4.x-RELEASE` tag per toolchain | upstream cmark-gfm tag 0.29.0.gfm.14 (security fix; tag object cdd54ab, commit 7fe8904); swift-cmark tags are `swift-6.4.x-RELEASE`; swift-cmark `gfm` branch last commit 2026-10-29; swift-cmark changelog top is gfm.13 (checked, see Security pin below) | n/a | v0.9.5; last commit 2021-10-18 | v0.6.0; last commit 2026-10-19 |
| Upkeep | Swift project (Apple); last commit 2026-11-02; very few commits in 2026 (one author seen in shallow log; UNVERIFIED for full team) | Swift project keeps a fork of GitHub cmark-gfm; cmark-gfm last commit 2026-11-18, few authors (mostly security fixes) | us | stale (5 years) | single maintainer (Martin Mitas), active |
| Exact source spans | line and column only. Column is bytes in UTF-8 (SourceLocation.swift). No absolute byte offset. We build a line-start table to get offsets. End position exact for blocks; inline positions from cmark: UNVERIFIED for every construct | same C data: `start_line/column`, `end_line/column` per node with `CMARK_OPT_SOURCEPOS`; no byte offsets; same line table | exact by design (tiling) | cmark data only; no byte offsets | no node positions; callbacks give text pointers, so offsets can be computed from pointers; block start/end is not reported for every block |
| GFM coverage | tables (with spans), strikethrough, task lists. In source, only these three extensions are attached (CommonMarkConverter.swift). NO autolink extension, NO footnotes enabled | all cmark-gfm extensions exist in the package: table, strikethrough, tasklist, autolink, tagfilter; `CMARK_OPT_FOOTNOTES` exists in the header, so footnotes can be enabled by us (UNVERIFIED that it works in the swift-cmark build) | whatever we write; today: no inline, no tables beyond block start | CommonMark 0.29 only, no GFM extensions | tables, strikethrough, task lists, permissive autolinks, www autolinks (flags in md4c.h); no footnotes found |
| Mermaid fence | fenced code block, info string `mermaid`, literal text, start/end lines: fine | same | our scanner already handles it | same as cmark | block callback gives info string and text: fine |
| Unknown-construct preservation | none: the tree is a normalised view; invalid UTF-8 and NUL are not kept (cmark behaviour; UNVERIFIED for each case). Fine for us because tiling keeps the bytes | same | by design: unknown text stays inside a tiled span | same | same |
| Cost to embed | one SwiftPM package that itself depends on `swift-cmark` branch `gfm` (a branch, not a version) plus `swift-docc-plugin`; tools-version 6.2 and `swiftLanguageModes: [.v5]` (Swift 5 mode inside the package). Gives a Swift AST and visitors; no wrapper code | one SwiftPM package (`swift-cmark`, tools-version 5.3), C code. We write a thin Swift wrapper with `Sendable` value output (UNVERIFIED size: I expect a few hundred lines) | none | C sources; needs a wrapper; old | C library; needs a wrapper and our own tree builder |
| Main risk | no footnotes, no autolinks; branch dependency; Apple can change API | wrapper work is ours; C memory safety (cmark-gfm had use-after-free and polynomial-time advisories, fixed in gfm.12 and gfm.14); the swift-cmark fork may lag upstream | conformance bugs in lists, lazy continuation, HTML blocks; no inline model; we maintain it forever | stale, no GFM | no footnotes, no tree, single maintainer |

## Notes

- Not checked and not recommended (cost to embed too high for a Swift macOS app, UNVERIFIED facts): Rust parsers (comrak, pulldown-cmark) behind a C bridge; tree-sitter-markdown. Both add a second toolchain.
- Security: see the sections "Security pin" and "Time cap" below. Both are now checked from source.
- Rejected: Foundation `AttributedString(markdown:)` (and `NSAttributedString(markdown:)`). They are built on swift-markdown/cmark internally but give no source spans, only attributed text. They cannot tile a file or feed INV-5.
- INV-5 needs footnote labels. Option A does not parse footnotes at all. Option B can. That is the main reason B is ahead of A.
- cmark does not export its link reference map. For INV-5 we compare the resolved or unresolved state of each link, plus our own label table (see C18-ANSWERS.md, section 3).
- A dependency is a "major dependency" decision for the human owner (CLAUDE.md). This file only recommends.

## Security pin (note 11, checked 2026-12-06 with `git ls-remote` and full bare clones)

Facts from the repos:
- Upstream `github/cmark-gfm` tags `0.29.0.gfm.12` (f94b7ed, 2023-07-13), `.13` (587a12b) and `.14` (annotated tag object cdd54ab; the commit it points to is 7fe8904ee31fa24b772ae565c4908b1394850de6, 2026-11-18; `git ls-remote` shows `refs/tags/0.29.0.gfm.14` = cdd54ab and `refs/tags/0.29.0.gfm.14^{}` = 7fe8904). `gfm.14` changelog: "Fix use-after-free in inline footnote parsing" (advisory GHSA-84x9-qqwv-3w4q). I confirmed that commits 652d9c7 (the UAF fix in `src/inlines.c`) and 4682993 (autolink unsigned pointer overflow in `validate_protocol`) are ancestors of the `gfm.14` commit 7fe8904 (the tag object cdd54ab is not a commit). Upstream master has no later commits than 7fe8904 (2026-11-18, the commit of tag gfm.14) that change parser logic beyond these.
- `swiftlang/swift-cmark` branch `gfm` (head 43761167, 2026-10-29) has the gfm.12 fix: the `MAX_AUTOCOMPLETED_CELLS` table limit is present, from commit 3bc2f3e2 "integrate changes from cmark-gfm 0.29.0.gfm.12 and gfm.13 (#61)", 2023-08-01.
- swift-cmark `gfm` head does NOT have the gfm.14 fixes. Its `src/inlines.c` still has the old footnote code (the lines gfm.14 removes are present), its `extensions/autolink.c` `validate_protocol` differs from upstream gfm.14, and its changelog top is gfm.13. The fork's history is separate (upstream SHAs are not ancestors), so I compared file content, not SHAs.
- Every `swift-6.x-RELEASE` tag I checked (6.3, 6.4.0 to 6.4.3) points to the same commit 924936d0 (2025-10-17). It has gfm.12 but NOT gfm.14. So a release tag does not solve the problem. The `swift-6.4.x-DEVELOPMENT-SNAPSHOT` tags point to 08ddb528, which I did not diff; I did not look further.
- The upstream gfm.14 patches do not apply cleanly to swift-cmark (layout and code have diverged: `bracket_type`, skip-chars API, header moves).
- Upstream has no `Package.swift`.

Conclusion: today there is NO swift-cmark tag or branch revision that contains the gfm.14 fix. A plain "pin swift-cmark" does not meet our own condition.

Options for the security pin:
- **B1: swift-cmark pinned by revision plus our own fork or patch for gfm.14.** We fork `swift-cmark` (BSD-2 allows it), port the two gfm.14 fixes (about 60 lines in two files), and pin our fork. Keeps the Swift project's SwiftPM layout and its source-position fixes (for example 2026-10 fixes for backslash hard breaks and multiline strikethrough). Cost: we own a fork until the Swift project merges the fix; UNVERIFIED that an upstream pull request or issue exists.
- **B2: vendor upstream `github/cmark-gfm` at tag `0.29.0.gfm.14`.** The pin is exact and contains all fixes. Cost: we write our own `Package.swift` (C target, extensions target, license files), we lose the Swift project's fork-only fixes (UNVERIFIED which of them upstream also has; the two sourcepos fixes above are not in upstream gfm.14 by my diff), and we must follow upstream ourselves. Smallest patch set, but the most packaging work.
- **B3: swift-cmark pinned as is, patch at the C level later.** Not acceptable for a release: ships a known use-after-free (reachable from untrusted Markdown, for example from a downloaded file). Only for the spike.

I recommend B2 for correctness of the security pin, unless the corpus run shows the fork-only sourcepos fixes matter, in which case B1. Both are the same code family and the same wrapper. Note that a dependency pinned by revision is fine for an app, but a package that depends on a revision (not a version) cannot be published later as a library (SwiftPM rule for unversioned dependencies). IYAL is an app, so this is a stated cost, not a blocker.

## Mapping cmark positions back to source bytes (note 9)

This is the wrapper's main correctness risk, larger than "a few hundred lines". Facts and risks, none of them tested yet (UNVERIFIED until the corpus run):
1. **U+FFFD replacement.** cmark replaces NUL and invalid UTF-8 with U+FFFD (1 byte becomes 3). Columns after such a byte are shifted. Wrapper rule: before parsing, find all NUL and invalid bytes ourselves, and either reject the document from the production parser (we fall back to the tiling layer, which keeps the bytes) or keep a shift table per line. I recommend rejecting: such files are rare and the scanner already preserves them.
2. **BOM.** cmark strips a leading UTF-8 BOM. Column 1 of line 1 then starts 3 bytes later in the file. Wrapper rule: strip the BOM ourselves, parse the rest, add 3 to the offsets of line 1 (and remember it for write-back).
3. **Line endings.** CommonMark treats CR, LF and CRLF as line endings, and a lone CR is a line ending. Our line-start table must break lines exactly as cmark does. A lone CR inside a line (some tools write them) must start a new line in the table, or all positions after it are wrong. Test rows: lone CR, CRLF, mixed endings, CR at end of file.
4. **Block end positions.** cmark's block `end_line/end_column` are known to be wrong in some list, blockquote and lazy-continuation cases (for example the end of a list item that ends in a lazy continuation line, or a block ending at a blank line). I did not run the current cmark-gfm on these; the swift-cmark log shows sourcepos fixes as recently as 2026-10, which means the area is still moving. Wrapper rule: use cmark for START positions and the node kind, derive END from our own tiling spans, and treat any disagreement between the two as "opaque span" (no inline analysis, no INV-5 claim).
5. **Inline positions.** Inline sourcepos has been weaker than block sourcepos (backslash hard breaks and multiline strikethrough were fixed only in 2026-10). Inlines in the first version are used for label analysis and link state only; we do not rely on inline end positions to cut bytes.
6. **Columns are bytes, lines are 1-based, tabs are not expanded in columns** (UNVERIFIED for tabs inside list indentation; must be in the corpus).

The corpus run (below) must include rows for each of these six points. Each unmatched position must fail the document's INV-5 claim and fall back to "opaque span".

## Wording correction (DR-K8-PARSER-002)

Earlier text in this file said "commit cdd54ab". That is wrong. `cdd54ab` is the annotated TAG object of `0.29.0.gfm.14`. The vendored COMMIT is `7fe8904ee31fa24b772ae565c4908b1394850de6` (see `cmark/VENDOR.md`). Every "gfm.14 commit" in this file means 7fe8904.

## Update after SPK-MD-05 (measured, DR-K8-PARSER-002)

The "linear-time claim" below is now measured, see `cmark/VENDOR.md`, section "Parse time". Summary: on Linux every probed input shape grows linearly (exponent about 1.0 to 1.2 per doubling); the slowest 2 MiB inputs take about 0.9 s; the 148 KB / 550 ms macOS outlier does not reproduce. The position wrapper from "Mapping cmark positions" is implemented and corpus-tested (`cmark/Sources/CmarkGFMWrapper/PositionMapper.swift`). Findings that change the rules above: cmark ends several blocks at column 0 of the next line; inline columns are wrong after the first line break of a block; cmark moves footnote definitions to the end of the document; invalid UTF-8 is NOT replaced by our parser options (only NUL is), so only NUL shifts columns.

## Time cap (note 10)

A synchronous C parse cannot be cancelled inside our process. Choice: **no helper process in M1. Use a reasoned linear-time claim plus hard caps, and keep the helper process as the escalation path.**
- Caps: input size cap (proposal: 2 MB per parse call; larger documents are parsed per block span from the tiling layer, which are bounded), nesting depth cap in the wrapper (reject at 128 nested containers; cmark itself has no cap), and a cap on tables and on links per call (the gfm.12 table fix limits autocompleted cells to 0x80000).
- Linear-time claim: cmark-gfm gfm.12 and gfm.14 close the known polynomial cases; the claim is "linear in input size within the caps" and it is only a claim until ADR7-C6 fuzzing (1M inputs, 2 s cap) shows no case near the limit. The 2 s cap exists in the TEST harness (the fuzz process kills a case), not as a runtime kill in the app.
- Runtime behaviour (revised after SPK-MD-05, Vignesh 4 and Yazhini 4a): every parse takes ONE process-wide lock in the shim (upstream keeps global tables that parser attach/finish/free change; two parsers at once made strikethrough and autolink nodes vanish, measured). So parses are serialized, and one slow parse (up to about 1.5 to 2 s for a crafted 2 MiB file, up to about 1.5 GB on macOS arm64 (reference platform), about 0.9 GB on Linux, PARSER-MEM-002; owner decision PARSER-MEM-001) makes every other parse wait; a stuck parse blocks all of them, not one thread. A parse cannot be cancelled. M1 rules: (1) run parses on ONE dedicated serial executor (a custom `SerialExecutor`/dedicated thread or queue) OUTSIDE the Swift cooperative pool, so a waiting or stuck parse can never starve the pool; (2) never parse on the main actor; (3) before taking the executor, check the queue depth and use a try-lock or "newest wins" so that stale requests are dropped instead of queued behind a slow parse (a result for a stale document version is discarded); (4) the "stalled" flag (parse running longer than 2 s) is set from that executor's watchdog, and while it is set the editor keeps working with the tiling layer only, with no inline analysis. Parsing is for read-only analysis, so a late or missing result is never a data-loss case.
- Accepted risks (PARSER-MEM-001, `cmark/VENDOR.md` "Accepted risk: memory and abort()"): no node or memory limit; a crafted 2 MiB file can need up to about 1.5 GB on macOS arm64 (reference platform), about 0.9 GB on Linux, PARSER-MEM-002, for about 2 s; upstream calls `abort()` when an allocation fails, so under memory pressure a parse can crash the app instead of returning an error. The escalation is the parser helper process named above, not a limit.
- Cost of this choice: no XPC target, no extra hardened-runtime rules (Review 1, finding 7), no IPC serialisation. Risk: a missed polynomial case could burn one core until the app quits. Cost of the alternative (helper process): an XPC service target with its own entitlements and signing, an IPC format for the span tree, process-restart logic, and a per-parse latency cost. I recommend the helper only if the fuzz run finds one superlinear case we cannot cap.

## Other items (note 12)

- cmark-gfm registers its syntax extensions in global state: `cmark_gfm_core_extensions_ensure_registered` must run exactly once, under a lock (`swift_once`-style `static let`), before any parser is created. Parser objects are per call, but they are NOT independent: upstream also keeps global tables (`SPECIAL_CHARS`, `SKIP_CHARS`) that parser attach, finish and free modify, so all parses go through the shim and are serialized by one lock (see Runtime behaviour above). Exactly one cmark copy may exist in the process (`cmark/VENDOR.md`, "One cmark per process").
- Foundation `AttributedString(markdown:)` is rejected (see Notes): no source spans.
- A dependency pinned by revision is fine for an app, but a package that depends on an unversioned revision cannot later be published as a library.

## Conditions for M1 parser integration (Yazhini re-review of SPK-MD-05, approved with notes)

The owner accepted the parser (DR-K8-PARSER-003) on these conditions, which must hold before M1 parser integration is done (security side, Yazhini):
1. Run the long ASan+UBSan libFuzzer campaign (30 minutes or more per target) before M1 parser integration is done, then nightly. Keep the crash artifacts.
2. Run the one-cmark and visibility check on the final app binary and every linked framework, with an allowlist that includes weak symbols, protected-visibility symbols (the Linux check now treats anything but HIDDEN or INTERNAL as exported) and exports from every section (the macOS filter looks at only some sections), and with a duplicate check that also counts weak duplicates. Fail the build if a second cmark copy is present.
3. Implement the M1 runtime rules above (dedicated serial executor outside the cooperative pool, never on the main actor, newest-wins or try-lock, a watchdog, stalled means tiling only) and write tests for them.
4. Memory figures use the reference platform (up to about 1.5 GB on macOS arm64, PARSER-MEM-002), with the per-shape RSS baseline and warning annotation (`tools/rss-check.sh`) as monitoring only, not a limit.
5. Before the provenance check becomes product CI: reject dot-files, use `--no-filters` (both done in `tools/verify-provenance.sh`), and protect the parser `tools/` and `Sources/CCmarkGFM/` with CODEOWNERS; `Package.swift` is reviewed as code.

## Position mapper: unknown named entities (Vignesh final review, item 2)

cmark decodes named entities such as `&Aacute;`, but the mapper only knows a short entity table (`PositionMapper.swift`, `.unknownNamed`). For an entity outside the table the mapper cannot prove the literal, so it marks that text opaque (`literalMismatch`) and fails closed: every later inline of the same holder (paragraph, heading or table cell) is opaque too. Corpus rows `r-unknown-entity-emph` and `r-unknown-entity-table-cell` cover the rule alone (no other opaque reason applies). I disabled the rule at `PositionMapper.swift:353` locally: both rows failed because the later emph became mapped instead of opaque (the spans it then reported happened to be correct, so the rows prove the rule runs, not that the spans were wrong). Restored; both pass.

M1 improvement: use the full named-entity table in the mapper. Until then, entities outside the table make the rest of their holder opaque: safe, but coverage is lost.

Carried to M1 (no change now): the reason `linkRefDefParagraph` is also used when the holder position cannot be resolved (consider a generic reason); the macOS job checks only the self-consistency hash, the upstream comparison is Linux-only.
