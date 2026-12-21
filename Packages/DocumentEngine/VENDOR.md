# Vendored parser: github/cmark-gfm

Product copy (M1-17). Moved unchanged from the SPK-MD-05 spike (`spike/md-01` dd3efc3, `Spikes/SPK-MD/cmark/`): the vendored tree hash and the IYAL-authored hash below are the same as in the spike. The spike's Swift target `CmarkGFMWrapper` is the product target `MarkdownParser` here. The measurement sections below (parse time, memory, scale shapes) were measured with the spike harness (`cmark-harness`, still on `spike/md-01`); the long fuzz campaign, the harness and the scale and RSS monitoring move into the product with M1-18. History and the audit: `Spikes/SPK-MD/PARSER-AUDIT.md`, `Spikes/SPK-MD/REPORT.md`.

| Item | Value |
|---|---|
| Upstream | https://github.com/github/cmark-gfm |
| Tag | `0.29.0.gfm.14` |
| Tag object (annotated tag) | `cdd54abd9650088247ba86c259a61cc97ab655bb` |
| Commit the tag points to | `7fe8904ee31fa24b772ae565c4908b1394850de6` (2026-11-18, "Merge pull request #403 ...") |
| Tree of that commit | `51ed4fdea1b06cc1d4e2a381a218c6342154642b` |
| Fetched | 2026-12-06 with `git clone --branch 0.29.0.gfm.14 --depth 1` over the network |
| Licence | `COPYING` (BSD-2-Clause for cmark; MIT parts for `houdini*` and `scanners`, text is in COPYING) |
| Decision | DR-K8-PARSER-001, then DR-K8-PARSER-003 (owner, 2026-12-07): ACCEPTED, with the M1 conditions 1 to 5 listed in `Spikes/SPK-MD/PARSER-AUDIT.md` |

Note: earlier text in PARSER-AUDIT.md and the handoff said "commit cdd54ab". `cdd54ab` is the annotated TAG object, not a commit. The commit is `7fe8904ee31fa24b772ae565c4908b1394850de6` (corrected in PARSER-AUDIT.md, DR-K8-PARSER-002). Both are recorded here; `git ls-remote` shows `refs/tags/0.29.0.gfm.14` = cdd54ab and `refs/tags/0.29.0.gfm.14^{}` = 7fe8904.

## What is vendored (unmodified, read-only)

- `COPYING`
- `Sources/CCmarkGFM/upstream/src/` : every `*.c`, `*.h`, `*.inc` from upstream `src/` except `main.c` (the command-line tool).
- `Sources/CCmarkGFM/upstream/extensions/` : every `*.c`, `*.h` from upstream `extensions/` (table, strikethrough, autolink, tasklist, tagfilter, core-extensions, ext_scanners).

63 files under `upstream/`. Not vendored: tests, `spec.txt` (CC-BY-SA), fuzz, bench, wrappers, man pages, CMake files, `*.re` and `*.in` sources (the generated `scanners.c` and `ext_scanners.c` are in upstream and are used as is). No file is over 2 MB (largest is under 500 KB).

SHA-256 of the vendored tree: `3d0dc26ce24a4f5ccd4fc89a635c2060503b8ad8a26b3fea8d60ad79e3f916a9`

Second hash, for the IYAL-authored C files (`gen/*.h`, `shim/iyal_cmark.c`, `include/iyal_cmark.h`; review note a): `2d8c5d0224741a1ae8aeb795619254ec4dd18389ba8eda601e7f4884028cde14`. Recompute with `tools/hash-iyal.sh`. CI fails when it differs, so every change to those files must update this line in the same commit (it is reviewed through git; the hash only stops silent drift).

Definition of the first hash: SHA-256 of the sorted list of lines `<sha256 of file>  <path>` for `COPYING` and all files under `Sources/CCmarkGFM/upstream`. Recompute with `tools/hash-vendor.sh` (run in this directory). Any change to a vendored file changes the hash and must be a new decision.

## Provenance check in CI (Yazhini 3)

`tools/verify-provenance.sh` (run by the `macos-build-and-test` job of `.github/workflows/quality.yml`; in the spike it ran on the Linux job only) fetches upstream `github/cmark-gfm` at commit `7fe8904ee31f...` (public, unauthenticated, no secrets) and fails when: the fetched commit or tree differs from the pin; any vendored file (63 files plus COPYING) has a different git blob ID from upstream; an upstream `src/` or `extensions/` file is neither vendored nor on the exclusion list (main.c, `*.in`, `*.re`, CMake files); any non-regular or executable file exists under `Sources/CCmarkGFM`; any file exists outside the allowlist (`upstream/src/*`, `upstream/extensions/*`, the four `gen/` headers, `shim/iyal_cmark.c`, `include/iyal_cmark.h`; SwiftPM compiles every `.c` in the target and puts `include/` on the search path, so a stray file would change behaviour); or any path component under the tree starts with "." (dot-files are rejected; the blob loop and the file count come from `find`, not from a glob); or the IYAL-authored hash above is stale. Blob IDs are computed with `git hash-object --no-filters`, so the bytes compared are the bytes on disk. The tree hash alone only proved that VENDOR.md and the files agree with each other; the blob comparison proves they agree with upstream.

## Toolchain and tooling checks in CI (Yazhini notes)

- The Linux job verifies the Swift 6.3.1 tarball two ways: SHA-256 pin, and the detached PGP signature (`.sig`) against the pinned signing-key fingerprint 52BB7E3DE28A71BE22EC05FFEF80A866B47A981F ("Swift 6.x Release Signing Key"; VALIDSIG must name exactly this fingerprint). Both were also checked by hand on 2026-12-07.
- `tools/check-symbols.sh` uses an allowlist: only `iyal_cmark_*` may have default visibility; weak symbols (ELF WEAK, Mach-O weak external) count.
- `tools/rss-check.sh` runs each heavy 2 MiB shape in its own process and prints a non-failing `::warning::` above 1.3x the recorded per-platform baseline (monitoring only, PARSER-MEM-002). Baselines are in the script. First per-process macOS measurement (run 47748837297): tbl-A alone peaks at 1,007 MiB, so the 1.5 GB figure (PARSER-MEM-002) is the conservative process-wide upper figure; both are monitoring numbers, not limits.
- Condition 5 (M1-17): `tools/`, `Sources/CCmarkGFM/`, `COPYING` and this file are protected by `.github/CODEOWNERS` and the gate's PROTECTED_GLOBS; `Package.swift` is protected as every manifest is, and the gate reviews its risky entries (PKG-APPR-001).
- `tools/rss-check.sh` is not in the product package yet; it moves with the harness in M1-18.

## One cmark per process (Yazhini 4, Vignesh b)

- The shim's parse lock only protects calls that go through the shim. Upstream keeps global tables (`SPECIAL_CHARS`, `SKIP_CHARS`, the extension registry), so a second copy of cmark in the same process (for example `swift-cmark` through `swift-markdown`, or any other package that vendors cmark) either collides on `cmark_*` symbols at link time or shares the globals unsafely. M1 rule: exactly one cmark copy in the app, and no other code may call `cmark_*` directly.
- Hidden visibility: `gen/cmark-gfm_export.h` makes `CMARK_GFM_EXPORT` hidden and applies `#pragma GCC visibility push(hidden)` (after the libc headers) so every upstream function is hidden; only the four `iyal_cmark_*` functions are visible (`IYAL_CMARK_API`). SwiftPM here forbids `-fvisibility` flags (no unsafeFlags), hence the pragma. Hidden visibility keeps the symbols out of a dynamic library or framework; it does NOT stop a duplicate-definition error between two static copies. If M1 ever needs a second copy, the fix is symbol prefixing, which is a new decision.
- `tools/check-symbols.sh` (workflow step) fails when a `cmark_*`/`houdini_*` symbol is defined in more than one object file of the build, or when any of them has default visibility (and it checks that `iyal_cmark_parse` is visible, so the check cannot pass by being broken). The app (it links the `MarkdownParser` product since M1-17 part 2) is checked by `tools/check-app-symbols.sh` in `macos-build-and-test`: on the Debug app exactly one definition of `cmark_parser_new` in the whole bundle and no exported `cmark_*`/`houdini_*` symbol in any image; on the Release download build no exported upstream symbol.

## IYAL-authored files (not upstream)

- `Sources/CCmarkGFM/gen/` : replacements for files CMake generates: `config.h` (from `config.h.in`, cmakedefines on), `cmark-gfm_version.h` (from the `.in`, version 0.29.0.gfm.14), `cmark-gfm_export.h`, `cmark-gfm-extensions_export.h`.
- `Sources/CCmarkGFM/include/iyal_cmark.h` and `shim/iyal_cmark.c` : thin C shim. Swift sees only this header, never upstream headers. It registers the extensions once under a pthread mutex (upstream `cmark_gfm_core_extensions_ensure_registered` uses a plain static flag, which is a data race if two threads call it first), enforces the 2 MiB input cap and the post-parse depth limit of 128 (there is NO pre-parse depth early-out any more: it rejected valid documents such as a fenced line of 130 `>`; Vignesh 3, Yazhini 5), copies the literals of inline text and code nodes out of the tree for the mapper content check, and names footnote nodes (upstream `cmark_node_get_type_string` returns `<unknown>` for them).
- `Sources/MarkdownParser/` : Swift wrapper (spike name `CmarkGFMWrapper`). `CmarkGFM.parse`, `CmarkGFM.preflight`, and the position mapper `CmarkGFM.parseMapped` (`PositionMapper.swift`, see "Position mapper" below).
- The shim returns a buffer it allocates itself (`iyal_cmark_parse` + `iyal_cmark_free_nodes`). The first spike version took a caller buffer sized bytes/4 and parsed AGAIN when the tree had more nodes. That double parse made node-dense 2 MiB inputs (table rows, short list items) take 1.2 to 1.7 s instead of 0.6 to 0.9 s on Linux. Fixed in DR-K8-PARSER-002.

## Package rules check

No external dependencies, no plugins, no `unsafeFlags`, no binary targets, no resources. Only `headerSearchPath` settings and one `exclude` list.


## Parse time (DR-K8-PARSER-002 item 1)

Question: why did one 148,633 byte input (repeated `[a](`) take 550 ms in macOS run 47679672501 while a 2 MiB input of the same shape took 555 ms?

Method (Linux x86_64, release build, `cmark-harness scale`): 69 input shapes, 16 KiB to 2 MiB in doubling steps, minimum of 3 parses per cell; shapes cover `[a](` and 10 more link/bracket forms, nested and unmatched brackets and images, `*`, `**`, `_`, `~~` openers with and without closers, backtick runs, `<` and `&` runs, autolinks and e-mail forms, link reference definitions (unique, repeated, one huge definition used 340,000 times), footnote references and a huge footnote definition, table rows (full, short, wide, with backticks), block quotes, list items, setext headings, fences, HTML blocks. Deterministic check: callgrind instruction counts (`tools/instruction-count.py`).

Findings:
1. **No super-linear shape found.** Wall time grows 2.0x to 2.4x per doubling at small sizes (exponent 1.0 to 1.2) and up to 3.1x per doubling above 512 KiB for the memory-heaviest shapes (for example `*a*` repeated: 79 ms at 512 KiB, 179 ms at 1 MiB, 524 to 668 ms at 2 MiB). The instruction counts show this is cache and page-fault cost, not algorithm: every probed shape needs 3.6x to 4.03x the instructions for 4x the input (12 shapes, table in `tools/instruction-count.py` output below). A quadratic parser would show 16x.
2. **Known upstream issues are closed in the vendored version.** Upstream changelog: gfm.7 (GHSA-r572-jvj2-3m8p, GHSA-24f7-9frr-5h2r, GHSA-29g3-96g3-jg6c polynomial time), gfm.10 (GHSA-r8vr-c48j-fcc5, GHSA-66g8-4hjf-77xh), gfm.11 (improved fixes for GHSA-66g8-4hjf-77xh, "fuzzing target for bracketed patterns", which is the `[a](` family), gfm.12 (GHSA-w4qg-3vf7-m9x5, table autocompleted-cell cap). `[a](` repeated is the shape those fixes target. Reference expansion is capped by upstream (`map.c`: `max_ref_size` = input size, at least 100,000), so the "one huge definition used many times" shape costs 143 ms at 2 MiB.
3. **The 148 KB / 550 ms outlier does not reproduce.** The same 148,633 bytes (and 148,632 and 148,636) parse in 16 to 18 ms here, blocks only and with inlines, 10 runs each. The size is not special for the shim (the old retry needed more nodes than bytes/4; this input has 2). A 2 MiB parse of that shape takes about 0.4 s here, so 550 ms at 148 KB is 30x off the curve. Explanation, not proven: a one-time stall on the shared macOS runner (the 2 MiB case in the same run took the same 550 ms, which fits a fixed-length stall). To settle it, the workflow now (a) re-times fuzz inputs slower than 250 ms: every input under 600 KB (three times, immediately, printing the minimum next to the first time) and only the first 3 such inputs of 600 KB or more (review note d), and (b) runs the exact outlier sizes 20 times. If the macOS re-timed minimum is also about 550 ms for a 148 KB input, the outlier is real on macOS and a new finding.
4. **Worst case for 2 MiB (measured, Linux x86_64, min of 3):** about 0.9 s wall (table rows 0.84 to 0.91 s; `*a*` 0.5 to 0.7 s; unmatched `[` 0.6 s; list items 0.6 s), peak RSS up to about 0.62 GB (table rows). Bound used by the gate: **under 4 s at 2 MiB** (about 4x margin for slower CPUs) and **at most 10x time for 4x input between 128 KiB and 512 KiB** (linear 4x, quadratic 16x). `cmark-harness scale --gate` runs in the workflow and fails the job when either bound is broken. Observed in the gate run on Linux: 0 violations, largest 4x ratio 7.2 (unmatched `[`), largest 2 MiB time 0.71 s (table rows; 0.84 to 0.91 s in other runs).
5. **Table cap.** The gfm.12 `MAX_AUTOCOMPLETED_CELLS` cap (0x80000 cells) visibly flattens the short-row table curve at 128 KiB to 256 KiB (about 0.3 to 0.7 s, then flat). That is a bound, not a defect.
6. **Mitigation decision.** No per-paragraph bracket or delimiter cap was added: the evidence says time is linear, and a cap would reject legitimate documents (link-heavy notes) for a risk that does not exist. The only mitigation needed was removing our own double parse (above). Remaining risk is memory: see "Accepted risk: memory and abort()" below.

Instruction counts (millions of instructions for one parse; ratio is for 4x input):

| shape | 128 KiB | 512 KiB | 2 MiB | 128K to 512K | 512K to 2M |
|---|---|---|---|---|---|
| `[a](` | 492 | 1918 | 7608 | 3.90 | 3.97 |
| `[` | 339 | 1305 | 5227 | 3.85 | 4.01 |
| `![a](` | 447 | 1710 | 6887 | 3.83 | 4.03 |
| `*a ` | 255 | 985 | 3922 | 3.87 | 3.98 |
| `- a` lines | 547 | 2137 | 8591 | 3.90 | 4.02 |
| table rows | 791 | 3113 | 12443 | 3.93 | 4.00 |
| `[a](` + newline | 414 | 1577 | 6257 | 3.81 | 3.97 |
| `<a ` | 191 | 716 | 2799 | 3.74 | 3.91 |
| `~~a ` | 257 | 979 | 3844 | 3.82 | 3.93 |
| `[^1]` | 328 | 1208 | 4772 | 3.69 | 3.95 |
| ref definitions | 132 | 479 | 1867 | 3.64 | 3.89 |
| `*a ` openers then `a* ` closers | 357 | 1368 | 5407 | 3.83 | 3.95 |

## Accepted risk: memory and abort() (owner decision PARSER-MEM-001)

Security review SPK-MD-05 (Yazhini 1) found a 2 MiB input (the heaviest scale shape, `tbl-A`) that needs more memory than item 4 above says. Re-measured here on Linux x86_64 (release, `scale`, shape `tbl-A`): **about 0.9 GB peak RSS for about 1.5 s** (908 MiB; the independent C-only probe measured 0.89 GB and 1.6 to 2.0 s). Almost all of it is cmark's own tree (about 280 bytes per node); our node buffer is about 96 MB of it. The shapes `tbl-B`, `rep !`, `rep ]` are in the scale run as well. **macOS arm64 (macos-26, run 47742488172): `tbl-A` takes 1.2 s at 2 MiB and the process peak RSS rose to 1,508 MiB (about 1.5 GB, `ru_maxrss`), so the figure on the reference platform is higher than on Linux.** The 1M-estimated-node budget Yazhini suggested would have rejected this shape; PARSER-MEM-001 accepts the cost instead. Numbers are monitoring only.

Owner decision **PARSER-MEM-001: no node or memory limit; always use the full parser.** The pre-parse node estimate and `TOO_MANY_NODES` fallback proposed by Yazhini were NOT built (the status code 3 is kept reserved). Consequences, accepted:
- One crafted 2 MiB `.md` file in a workspace can make the app use up to about 1.5 GB on macOS arm64 (reference platform), about 0.9 GB on Linux, PARSER-MEM-002, for about 2 s. Parses are serialized by the parse lock and the tree is freed before the call returns, so the cost is bounded and does not accumulate. A repo full of such files costs about 2 s each, one after the other, on the parse executor.
- Upstream calls `abort()` when an allocation fails (`cmark.c`, `arena.c`) and when a buffer would exceed its maximum size (`buffer.c`; not reachable with the 2 MiB cap). Under system memory pressure a parse can therefore crash the app instead of returning an error. Accepted. The escalation, if this ever bites, is a parser helper process (already named in PARSER-AUDIT.md), not a limit in the shim.
- `include_inlines = 0` is not cheaper: cmark always parses inlines; the flag only filters our output (Yazhini 8). Do not assume a blocks-only parse saves time or memory.
- Memory is MONITORED, not gated: `cmark-harness scale` prints the process peak RSS and the shapes that raised it; the CI gate fails only on time over 4 s at 2 MiB or on super-linear growth.

## Position mapper (DR-K8-PARSER-002 item 2)

`CmarkGFM.parseMapped(bytes, tiles:, includeInlines:)` returns every cmark node with a `NodeSpan`:
- `.exact(start, end)`: both from ONE tiling span that cmark agrees with (start line equal, kind compatible, last line equal after the column-0 rule). `end` is exclusive and includes the line terminator; trailing blank lines are not part of it.
- `.startOnly(start, lineOnly)`: only the start is proven. Used for nodes below the tiling spans (paragraphs inside items, inlines, table cells, nested lists). `lineOnly` = the column is not trusted (nested code blocks and footnote definitions), so `start` is the first byte of the line.
- `.opaque(reason)`: nothing is claimed for the node or anything below it. Reasons: `noPosition` (line 0), `negativePosition`, `lineOutOfRange`, `columnOutOfRange`, `insideNulReplacement`, `notCharacterBoundary`, `noTile`, `tileKindMismatch`, `endDisagrees`, `startsBeforePrevious`, `unexpectedStartByte`, `inlineAfterLineBreak`, `ancestorOpaque`, `literalMismatch`, `linkRefDefParagraph`, `escapedPipeInCell`.

Rules, each backed by a corpus row or unit test, and by what was MEASURED on this cmark:
1. Line table: CR, LF and CRLF each end a line, a lone CR is a line ending, NUL does not end a line, a final terminator opens no extra line (same as `cmark_parser_feed`).
2. NUL: the parse feed replaces each NUL by U+FFFD (3 bytes), so a column is +2 per earlier NUL on the line. The mapper undoes this with a binary search over the NUL positions (cost O(log n) per node). A column inside a replacement is opaque. A column exactly at the replacement is the NUL byte. Invalid UTF-8 is NOT replaced (the shim does not set `CMARK_OPT_VALIDATE_UTF8`), so invalid bytes shift nothing. This corrects the audit text that said all invalid bytes shift columns.
3. BOM and YAML front matter are tiling-layer constructs: the bytes after the leading `bom` and `frontMatter` tiles are the only bytes handed to cmark; offsets are shifted back. (Measured without this step: a document starting with `---` / `---` is a thematic break plus a setext heading for cmark.)
4. End positions: never from cmark. cmark ends several blocks at column 0 of the next line (`5:1-6:0` for thematic breaks, setext headings, indented code, lists); that is read as "after line 5". A cmark end line that still differs from the tile's last line makes the node opaque. The scanner keeps the blank line between two list items inside the first item; the mapper trims trailing blank lines from tile ends before comparing, so item spans are exact.
5. Start line 0 (`0:0`, measured for soft breaks, hard breaks and paragraphs that a table interrupts) and negative columns are opaque. Indented code and footnote definitions report a content column, so nested ones use the line start.
6. Inline columns are only trusted until the first soft or hard line break of their block. After it, cmark reports columns relative to the joined text or to a lazy line's container offset, and these can land on a valid but wrong byte (measured: `- a` then a lazy `b *c*` gives text at 2:3). Nodes after the first break are opaque (`inlineAfterLineBreak`).
7. Plausibility: a computed start must be on a UTF-8 character boundary, the byte there must be able to begin the construct (`*` or `_` for emphasis, `~`, `!`, a backtick, `<`, `[`, `>`, a list marker), and starts inside one top-level block must not go backwards. cmark moves footnote definitions to the end of the document, so order is only checked inside a block.
8. Tiles are matched to cmark nodes by start line, not by sequence: link reference definitions consume lines and produce no cmark node.

Rules added after the SPK-MD-05 reviews (each has corpus rows `r-*` and unit tests):
9. Content check (Vignesh 1): the shim returns the decoded literal of inline `text` and `code` nodes. A `text` start is `.startOnly` only when the source bytes at the start spell the literal, reading backslash escapes, numeric entities, a small table of named entities (amp, lt, gt, quot, apos, nbsp, copy, reg, hellip, mdash, ndash), NUL and invalid bytes the way cmark decodes them. Any other named entity, or any mismatch, is opaque (`literalMismatch`).
10. Code spans (Vignesh 2): cmark reports a code span at its CONTENT column. The mapper checks that the source there spells the literal and takes the opening backtick run just before it (optionally one space between) as the start; otherwise opaque.
11. Inlines of a paragraph that starts with `[` and may begin with a link reference definition are opaque (`linkRefDefParagraph`): cmark keeps the paragraph's first line as its start but counts inline columns in the text left after the definition was removed. This includes definitions inside block quotes and list items.
12. Table cells on a line that contains an escaped pipe are opaque with everything below them (`escapedPipeInCell`): each `\|` shifts later cell columns by -1.
13. A `link` must start at `[` or `<`; GFM extended autolinks (www., http://, e-mail) start at a plain byte and are opaque.
14. The end check fails closed (Vignesh 5): a cmark end line below 1, or an empty tile, makes the node opaque (`endDisagrees`). This is not hypothetical: an HTML block closed by a comment (`<!-- c -->` then a blank line) has cmark end 0:0, and the old code mapped it `.exact` without checking the end. It is now opaque (row `html-block-and-comment`).
15. `parseMapped` validates the tiles at entry and throws `PositionMapError.invalidTiles` (Yazhini 7): `0 <= start <= end <= bytes.count`, sorted, non-overlapping, children inside the parent. A negative-end `bom` tile used to trap.

Rows for review note f: `r-list-two-blank-lines` and `r-unclosed-fence-trailing-blanks` fall back to opaque (`endDisagrees`) safely.

Corpus: the 50 hand-written rows each carry hand-counted full-span expectations (start and end byte offsets for tile-backed nodes, start for the rest, opaque reason where the mapper must refuse), including rows whose raw cmark result is a known deviation (those rows still must pass the span check). The generated documents check every top-level block against spans computed while the document is built: all must be exact; opaque is only accepted for `list` and `block_quote` with `endDisagrees` (none occurred: 2,896 of 2,896 exact; the 13 `r-*` rows replaced 13 generated documents of the 200). The fuzz loop maps every third input up to 300 KB and checks safety invariants (spans in range, children inside exact parents, no overlapping siblings); a mapper call that throws on scanner tiles counts as a violation.
