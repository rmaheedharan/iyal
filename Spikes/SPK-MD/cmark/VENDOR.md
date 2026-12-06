# Vendored parser: github/cmark-gfm

| Item | Value |
|---|---|
| Upstream | https://github.com/github/cmark-gfm |
| Tag | `0.29.0.gfm.14` |
| Tag object (annotated tag) | `cdd54abd9650088247ba86c259a61cc97ab655bb` |
| Commit the tag points to | `7fe8904ee31fa24b772ae565c4908b1394850de6` (2026-11-18, "Merge pull request #403 ...") |
| Tree of that commit | `51ed4fdea1b06cc1d4e2a381a218c6342154642b` |
| Fetched | 2026-12-06 with `git clone --branch 0.29.0.gfm.14 --depth 1` over the network |
| Licence | `COPYING` (BSD-2-Clause for cmark; MIT parts for `houdini*` and `scanners`, text is in COPYING) |
| Decision | DR-K8-PARSER-001, PROVISIONAL until corpus, fuzz and 1 MB checks pass on the macOS runner |

Note: earlier text in PARSER-AUDIT.md and the handoff said "commit cdd54ab". `cdd54ab` is the annotated TAG object, not a commit. The commit is `7fe8904ee31fa24b772ae565c4908b1394850de6` (corrected in PARSER-AUDIT.md, DR-K8-PARSER-002). Both are recorded here; `git ls-remote` shows `refs/tags/0.29.0.gfm.14` = cdd54ab and `refs/tags/0.29.0.gfm.14^{}` = 7fe8904.

## What is vendored (unmodified, read-only)

- `COPYING`
- `Sources/CCmarkGFM/upstream/src/` : every `*.c`, `*.h`, `*.inc` from upstream `src/` except `main.c` (the command-line tool).
- `Sources/CCmarkGFM/upstream/extensions/` : every `*.c`, `*.h` from upstream `extensions/` (table, strikethrough, autolink, tasklist, tagfilter, core-extensions, ext_scanners).

63 files under `upstream/`. Not vendored: tests, `spec.txt` (CC-BY-SA), fuzz, bench, wrappers, man pages, CMake files, `*.re` and `*.in` sources (the generated `scanners.c` and `ext_scanners.c` are in upstream and are used as is). No file is over 2 MB (largest is under 500 KB).

SHA-256 of the vendored tree: `3d0dc26ce24a4f5ccd4fc89a635c2060503b8ad8a26b3fea8d60ad79e3f916a9`

Definition: SHA-256 of the sorted list of lines `<sha256 of file>  <path>` for `COPYING` and all files under `Sources/CCmarkGFM/upstream`. Recompute with `tools/hash-vendor.sh` (run in this directory). Any change to a vendored file changes the hash and must be a new decision.

## IYAL-authored files (not upstream)

- `Sources/CCmarkGFM/gen/` : replacements for files CMake generates: `config.h` (from `config.h.in`, cmakedefines on), `cmark-gfm_version.h` (from the `.in`, version 0.29.0.gfm.14), `cmark-gfm_export.h`, `cmark-gfm-extensions_export.h`.
- `Sources/CCmarkGFM/include/iyal_cmark.h` and `shim/iyal_cmark.c` : thin C shim. Swift sees only this header, never upstream headers. It registers the extensions once under a pthread mutex (upstream `cmark_gfm_core_extensions_ensure_registered` uses a plain static flag, which is a data race if two threads call it first), enforces the 2 MiB input cap and depth 128, and names footnote nodes (upstream `cmark_node_get_type_string` returns `<unknown>` for them).
- `Sources/CmarkGFMWrapper/` : Swift wrapper. `CmarkGFM.parse`, `CmarkGFM.preflight`, and the position mapper `CmarkGFM.parseMapped` (`PositionMapper.swift`, see "Position mapper" below).
- The shim returns a buffer it allocates itself (`iyal_cmark_parse` + `iyal_cmark_free_nodes`). The first spike version took a caller buffer sized bytes/4 and parsed AGAIN when the tree had more nodes. That double parse made node-dense 2 MiB inputs (table rows, short list items) take 1.2 to 1.7 s instead of 0.6 to 0.9 s on Linux. Fixed in DR-K8-PARSER-002.

## Package rules check

No external dependencies, no plugins, no `unsafeFlags`, no binary targets, no resources. Only `headerSearchPath` settings and one `exclude` list.


## Parse time (DR-K8-PARSER-002 item 1)

Question: why did one 148,633 byte input (repeated `[a](`) take 550 ms in macOS run 47679672501 while a 2 MiB input of the same shape took 555 ms?

Method (Linux x86_64, release build, `cmark-harness scale`): 69 input shapes, 16 KiB to 2 MiB in doubling steps, minimum of 3 parses per cell; shapes cover `[a](` and 10 more link/bracket forms, nested and unmatched brackets and images, `*`, `**`, `_`, `~~` openers with and without closers, backtick runs, `<` and `&` runs, autolinks and e-mail forms, link reference definitions (unique, repeated, one huge definition used 340,000 times), footnote references and a huge footnote definition, table rows (full, short, wide, with backticks), block quotes, list items, setext headings, fences, HTML blocks. Deterministic check: callgrind instruction counts (`tools/instruction-count.py`).

Findings:
1. **No super-linear shape found.** Wall time grows 2.0x to 2.4x per doubling at small sizes (exponent 1.0 to 1.2) and up to 3.1x per doubling above 512 KiB for the memory-heaviest shapes (for example `*a*` repeated: 79 ms at 512 KiB, 179 ms at 1 MiB, 524 to 668 ms at 2 MiB). The instruction counts show this is cache and page-fault cost, not algorithm: every probed shape needs 3.6x to 4.03x the instructions for 4x the input (12 shapes, table in `tools/instruction-count.py` output below). A quadratic parser would show 16x.
2. **Known upstream issues are closed in the vendored version.** Upstream changelog: gfm.7 (GHSA-r572-jvj2-3m8p, GHSA-24f7-9frr-5h2r, GHSA-29g3-96g3-jg6c polynomial time), gfm.10 (GHSA-r8vr-c48j-fcc5, GHSA-66g8-4hjf-77xh), gfm.11 (improved fixes for GHSA-66g8-4hjf-77xh, "fuzzing target for bracketed patterns", which is the `[a](` family), gfm.12 (GHSA-w4qg-3vf7-m9x5, table autocompleted-cell cap). `[a](` repeated is the shape those fixes target. Reference expansion is capped by upstream (`map.c`: `max_ref_size` = input size, at least 100,000), so the "one huge definition used many times" shape costs 143 ms at 2 MiB.
3. **The 148 KB / 550 ms outlier does not reproduce.** The same 148,633 bytes (and 148,632 and 148,636) parse in 16 to 18 ms here, blocks only and with inlines, 10 runs each. The size is not special for the shim (the old retry needed more nodes than bytes/4; this input has 2). A 2 MiB parse of that shape takes about 0.4 s here, so 550 ms at 148 KB is 30x off the curve. Explanation, not proven: a one-time stall on the shared macOS runner (the 2 MiB case in the same run took the same 550 ms, which fits a fixed-length stall). To settle it, the workflow now (a) re-times every fuzz input slower than 250 ms, three times, immediately, and prints the minimum next to the first time, and (b) runs the exact outlier sizes 20 times. If the macOS re-timed minimum is also about 550 ms for a 148 KB input, the outlier is real on macOS and a new finding.
4. **Worst case for 2 MiB (measured, Linux x86_64, min of 3):** about 0.9 s wall (table rows 0.84 to 0.91 s; `*a*` 0.5 to 0.7 s; unmatched `[` 0.6 s; list items 0.6 s), peak RSS up to about 0.62 GB (table rows). Bound used by the gate: **under 4 s at 2 MiB** (about 4x margin for slower CPUs) and **at most 10x time for 4x input between 128 KiB and 512 KiB** (linear 4x, quadratic 16x). `cmark-harness scale --gate` runs in the workflow and fails the job when either bound is broken. Observed in the gate run on Linux: 0 violations, largest 4x ratio 7.2 (unmatched `[`), largest 2 MiB time 0.71 s (table rows; 0.84 to 0.91 s in other runs).
5. **Table cap.** The gfm.12 `MAX_AUTOCOMPLETED_CELLS` cap (0x80000 cells) visibly flattens the short-row table curve at 128 KiB to 256 KiB (about 0.3 to 0.7 s, then flat). That is a bound, not a defect.
6. **Mitigation decision.** No per-paragraph bracket or delimiter cap was added: the evidence says time is linear, and a cap would reject legitimate documents (link-heavy notes) for a risk that does not exist. The only mitigation needed was removing our own double parse (above). Remaining risk is memory: about 0.3 KB per input byte in the worst shapes (0.62 GB for 2 MiB). If memory matters for M1, the escalation is a node-count budget in the shim (about 600,000 estimated nodes: lines plus inline specials) returning `TOO_MANY_NODES` so callers fall back to the tiling layer. It is not built; it needs a product decision on the fallback behaviour.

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

## Position mapper (DR-K8-PARSER-002 item 2)

`CmarkGFM.parseMapped(bytes, tiles:, includeInlines:)` returns every cmark node with a `NodeSpan`:
- `.exact(start, end)`: both from ONE tiling span that cmark agrees with (start line equal, kind compatible, last line equal after the column-0 rule). `end` is exclusive and includes the line terminator; trailing blank lines are not part of it.
- `.startOnly(start, lineOnly)`: only the start is proven. Used for nodes below the tiling spans (paragraphs inside items, inlines, table cells, nested lists). `lineOnly` = the column is not trusted (nested code blocks and footnote definitions), so `start` is the first byte of the line.
- `.opaque(reason)`: nothing is claimed for the node or anything below it. Reasons: `noPosition` (line 0), `negativePosition`, `lineOutOfRange`, `columnOutOfRange`, `insideNulReplacement`, `notCharacterBoundary`, `noTile`, `tileKindMismatch`, `endDisagrees`, `startsBeforePrevious`, `unexpectedStartByte`, `inlineAfterLineBreak`, `ancestorOpaque`.

Rules, each backed by a corpus row or unit test, and by what was MEASURED on this cmark:
1. Line table: CR, LF and CRLF each end a line, a lone CR is a line ending, NUL does not end a line, a final terminator opens no extra line (same as `cmark_parser_feed`).
2. NUL: the parse feed replaces each NUL by U+FFFD (3 bytes), so a column is +2 per earlier NUL on the line. The mapper undoes this with a binary search over the NUL positions (cost O(log n) per node). A column inside a replacement is opaque. A column exactly at the replacement is the NUL byte. Invalid UTF-8 is NOT replaced (the shim does not set `CMARK_OPT_VALIDATE_UTF8`), so invalid bytes shift nothing. This corrects the audit text that said all invalid bytes shift columns.
3. BOM and YAML front matter are tiling-layer constructs: the bytes after the leading `bom` and `frontMatter` tiles are the only bytes handed to cmark; offsets are shifted back. (Measured without this step: a document starting with `---` / `---` is a thematic break plus a setext heading for cmark.)
4. End positions: never from cmark. cmark ends several blocks at column 0 of the next line (`5:1-6:0` for thematic breaks, setext headings, indented code, lists); that is read as "after line 5". A cmark end line that still differs from the tile's last line makes the node opaque. The scanner keeps the blank line between two list items inside the first item; the mapper trims trailing blank lines from tile ends before comparing, so item spans are exact.
5. Start line 0 (`0:0`, measured for soft breaks, hard breaks and paragraphs that a table interrupts) and negative columns are opaque. Indented code and footnote definitions report a content column, so nested ones use the line start.
6. Inline columns are only trusted until the first soft or hard line break of their block. After it, cmark reports columns relative to the joined text or to a lazy line's container offset, and these can land on a valid but wrong byte (measured: `- a` then a lazy `b *c*` gives text at 2:3). Nodes after the first break are opaque (`inlineAfterLineBreak`).
7. Plausibility: a computed start must be on a UTF-8 character boundary, the byte there must be able to begin the construct (`*` or `_` for emphasis, `~`, `!`, a backtick, `<`, `[`, `>`, a list marker), and starts inside one top-level block must not go backwards. cmark moves footnote definitions to the end of the document, so order is only checked inside a block.
8. Tiles are matched to cmark nodes by start line, not by sequence: link reference definitions consume lines and produce no cmark node.

Corpus: the 37 hand-written rows each carry hand-counted full-span expectations (start and end byte offsets for tile-backed nodes, start for the rest, opaque reason where the mapper must refuse), including rows whose raw cmark result is a known deviation (those rows still must pass the span check). The generated documents check every top-level block against spans computed while the document is built: all must be exact; opaque is only accepted for `list` and `block_quote` with `endDisagrees` (none occurred: 3,146 of 3,146 exact). The fuzz loop maps every third input up to 300 KB and checks safety invariants (spans in range, children inside exact parents, no overlapping siblings).
