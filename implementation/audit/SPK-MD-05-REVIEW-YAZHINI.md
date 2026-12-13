Yazhini security review: SPK-MD-05 vendored cmark-gfm (spike/md-01 @ 8a50d6b, Spikes/SPK-MD/cmark/)

VERDICT: APPROVED WITH NOTES for the spike.
PROVISIONAL to ACCEPTED: yes from the security side, on conditions. I found no memory-safety defect, no provenance problem and no missing upstream security fix. Before the parser goes into product code (M1), findings 1, 2 and 3 must be tracked as entry conditions and closed. Finding 1 needs a product-owner decision, because a resource limit and its fallback is a security default.

WHAT I CHECKED AND RAN (Linux x86_64, Swift 6.3.1)
- Provenance. I fetched upstream github/cmark-gfm over the network. The tag 0.29.0.gfm.14 points to tag object cdd54ab, then commit 7fe8904ee31fa24b772ae565c4908b1394850de6, then tree 51ed4fd. All of these match VENDOR.md.
  - All 63 vendored files have the same git blob ID as upstream 7fe8904. COPYING is the same too.
  - All files are mode 100644. There are no symlinks or extra files.
  - The upstream files that were not vendored are only main.c, the CMake files, *.in and *.re, as VENDOR.md says.
  - tools/hash-vendor.sh gives 3d0dc26c...f916a9, which matches VENDOR.md.
  - gen/config.h and gen/cmark-gfm_version.h differ from the upstream .in templates only in the expected substitutions.
- Security fixes. gfm.14 is the newest upstream tag, and upstream HEAD is 7fe8904. Because the files are byte-identical to the tag, every fix is present:
  - gfm.14: GHSA-84x9-qqwv-3w4q, a use-after-free in footnote references (inlines.c and autolink.c).
  - gfm.12: GHSA-w4qg-3vf7-m9x5, including the table MAX_AUTOCOMPLETED_CELLS cap at table.c:15.
  - Upstream also limits list nesting (MAX_LIST_DEPTH 100, blocks.c:36) and reference expansion (blocks.c:655, map.c:98).
  - I could not read the GitHub advisory API from this session (HTTP 403), so I used the changelog and diffs.
- Pinned actions. I checked them with ls-remote: checkout v6.1.0 = d23441a..., upload-artifact v7.0.2 = cf430e0....
- Tests and fuzzing:
  - Debug build with AddressSanitizer plus C-side UndefinedBehaviorSanitizer (-Xcc -fsanitize=undefined -fno-sanitize-recover). `swift -sanitize=undefined` is not supported on Linux.
  - swift test: 27 of 27 passed under ASan+UBSan.
  - The two concurrency tests pass under ThreadSanitizer with no reports.
  - The corpus passes under ASan+UBSan.
  - A 420 s fuzz run under ASan+UBSan: 7,392 iterations, 2,151 mapper runs, no sanitizer or leak reports, 0 bad positions, 0 mapper violations, 0 nondeterminism. The exit code was 1 only because of 61 "stall" flags. Those were 2 MiB inputs taking 3.7 to 4.9 s in the slow debug+ASan build, not defects.
  - Deep inline nesting (emphasis, links, strikethrough up to 1 MB) and deep ordered-list nesting (2 MiB) under ASan: no crash, no stack overflow.
- Worktree /tmp/claude-0/s/254805954062/scratchpad/yz-md was created and removed. I made no repo edits.

FINDINGS

1. MEDIUM: Worst-case memory and time are about 45% higher than documented, and the planned post-parse node budget would not lower the peak.
   Files: Sources/CCmarkGFM/shim/iyal_cmark.c:89-90 and VENDOR.md "Parse time" item 4.
   - I found a 2 MiB table shape (recipe in the PRIVATE section) with 3.1 million nodes.
   - Measured with a plain C probe and no Swift: about 0.89 GB peak RSS. The Swift harness shows 0.91 GB, and the parse takes 1.6 to 2.0 s in a release build.
   - VENDOR.md says "about 0.62 GB, about 0.9 s". The scale gate does not cover this shape.
   - Almost all of the memory is cmark's own tree, about 280 bytes per node. The shim's buffer is about 96 MB of it.
   - So a TOO_MANY_NODES check in the shim's iterator loop comes too late, because the memory is already allocated.
   - A custom cmark_mem allocator with a byte budget cannot fail cleanly either: upstream code assumes allocations never fail.
   Is 0.6 to 0.9 GB for one 2 MiB file acceptable? Not as a default for untrusted repo files on 8 GB Macs. Parses are serialized and the tree is freed before return, so it is bounded and recoverable. It is not exploitable beyond denial of service.
   Fix:
   - Add a linear pre-parse estimate in the shim, before cmark_parser_feed. Count lines plus inline special bytes (`[ ] ! * _ ~ \` < & |`, backslash).
   - Return IYAL_CMARK_TOO_MANY_NODES above a budget, so the caller falls back to the tiling layer.
   - Suggested starting budget: about 1,000,000 estimated nodes (about 300 MB of cmark tree). Tune it on macOS arm64.
   - Add this shape to `scale --gate` and add a peak-RSS gate.
   - The product owner must decide the fallback behaviour (the escalation already noted in VENDOR.md item 6).

2. MEDIUM (blocks ACCEPTED for product, not the spike): no sanitizer or coverage-guided fuzzing in CI.
   Files: .github/workflows/spike-md-05.yml and Sources/cmark-harness/Fuzz.swift.
   The fuzzer is a home-grown random mutator. It runs only on a release build without sanitizers, so a silent memory error would not be caught. Upstream ships fuzz targets (test/cmark-fuzz.c, fuzz/fuzz_quadratic*.c), but they are not used.
   Fix:
   - Add a Linux job that builds with `swift build --sanitize=address -Xcc -fsanitize=undefined -Xcc -fno-sanitize-recover=undefined` and runs the tests and corpus. It works; I ran it.
   - Add a ThreadSanitizer run of the concurrency tests.
   - Add a libFuzzer target on iyal_cmark_parse, with include_inlines 0 and 1, plus parseMapped. Build it with ASan+UBSan and seed it from the corpus and upstream test/afl_test_cases.
   - Run a short fuzz on each push and a longer one (30 min or more) nightly or before acceptance. Keep the crash and timeout artifacts.

3. LOW: The provenance check proves only that VENDOR.md and the vendored files agree within one commit, not that they match upstream.
   Files: tools/hash-vendor.sh:7 and spike-md-05.yml step "Verify vendored tree hash".
   - Anyone who changes a vendored file and VENDOR.md in the same commit passes the check.
   - `find -type f` skips symlinks and other non-regular files.
   - gen/, shim/ and include/ are not covered at all. SwiftPM compiles every .c file in the target, and include/ is on the header search path, so a new file there could change behaviour or shadow upstream headers without changing the hash.
   Today this is clean: I verified every blob against upstream.
   Fix:
   - In CI, fetch upstream at 7fe8904 and compare `git ls-tree -r` blob IDs for every vendored file.
   - Fail on any non-regular file under Sources/CCmarkGFM.
   - Fail on any file outside an allowlist: upstream/*, the 4 gen headers, shim/iyal_cmark.c and include/iyal_cmark.h.
   - Record separate hashes for the IYAL-authored C files in VENDOR.md.

4. LOW: The global parse lock is correct, but its limits need product rules.
   File: iyal_cmark.c:8-13 and 76-92.
   - It covers the right state: inlines.c:69 SKIP_CHARS, inlines.c:1370 SPECIAL_CHARS (changed via blocks.c:419-433), and the registry in registry.c:13. TSan is clean, and the shim's registration flag fixes the upstream data race.
   - (a) The lock is held for a whole parse, up to about 2 s, and a parse cannot be cancelled. The product must never parse on the main actor and must handle "discard a stale result".
   - (b) The lock only protects calls that go through this shim. A second copy of cmark in the process (for example swift-cmark via swift-markdown) would collide on `cmark_*` symbols or share these globals.
   - Fix: require one cmark per process and add a link check for duplicate `cmark_` symbols. Consider making gen/cmark-gfm_export.h use hidden visibility so upstream symbols are not exported.

5. LOW (availability): the depth early-out wrongly rejects some valid documents.
   File: iyal_cmark.c:50-65 and 75.
   A valid thematic break made of 130 or more "* " (or "- ") markers returns TOO_DEEP. I reproduced it.
   Ordered lists (`1. 1. ...`) and mixed `> 1.` bypass the early-out, but they are caught after the parse (depth 199 and 149 rejected) and upstream caps list depth at 100. So the early-out is only an optimisation; the real guard is the post-parse depth check, which is sound.
   Fix: do not count a line that is a thematic break, or document that TOO_DEEP always means "use the tiling fallback".

6. LOW (document it): upstream calls abort() when an allocation fails (cmark.c:20-30, arena.c:17-21) and when a buffer would exceed its maximum size (buffer.c:46-48).
   With the 2 MiB cap the buffer limit cannot be reached. Under system memory pressure, a parse crashes the app instead of returning an error. Finding 1 reduces the exposure. Record it as an accepted risk, or parse in a separate process later if needed.

7. INFO/LOW: the public `parseMapped` trusts the tiles the caller passes in.
   File: PositionMapper.swift:161-166 and 259-264.
   - A "bom" or "frontMatter" tile at start 0 with a negative end makes bodyOffset negative, and `bytes[bodyOffset...]` traps.
   - A tile whose end is before its start gives `.exact` with end < start.
   - This cannot be reached from file content: tiles come from our scanner, and the matched tile's start is always a valid line start.
   - Every position that comes from cmark is bounds-checked: the resolve guard at :115 and :133, and the `s < bytes.count` checks at :277-278. Very large, negative and zero lines and columns go to `.opaque`. I confirmed there is no out-of-bounds slicing from bad cmark positions; fuzzing found 0 mapper violations.
   - Fix: at entry, check 0 <= start <= end <= bytes.count and that tiles are sorted and do not overlap; throw otherwise.

8. INFO: `include_inlines = 0` saves neither time nor memory.
   cmark always parses inlines when it finishes; the flag only filters the output. I measured blocks-only to be the same cost as with inlines. Docs and callers should not assume blocks-only parsing is cheaper.

9. INFO: shim hygiene.
   - iyal_cmark.c:114-115: the doubling checks `ncap > capacity` but not whether `ncap * sizeof(*out)` overflows. This cannot happen (at most about 4 million nodes at 2 MiB), but add `ncap > SIZE_MAX / sizeof(*out)`.
   - `is_leaf` (:25-34) copies upstream iterator.c:26-38. Re-check it on every upstream upgrade, or add a test that the final depth returns to 0.
   - NUL handling is fine: the length is passed explicitly, cmark replaces NUL with U+FFFD, and the mapper undoes the +2 shift.
   - The type strings are static and stay valid after the tree is freed.
   - The free paths are correct on every status: the shim frees its buffer on error, and Swift `defer`s the free.

10. INFO: the workflow is acceptable.
   - It runs only on push to spike/md-01, with no pull_request_target.
   - Permissions are `contents: read`, `persist-credentials: false`, no secrets, and the actions are pinned to verified SHAs.
   - Artifacts contain only logs and generated inputs.
   - Small issue: the step comment says "8x per 4x input" but the gate and VENDOR.md say 10x.
   - The workflow file would be carried along in a merge, so keep spike/md-01 unmerged or add `if: github.ref == 'refs/heads/spike/md-01'`.

FILES
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CCmarkGFM/shim/iyal_cmark.c
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CmarkGFMWrapper/PositionMapper.swift
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CmarkGFMWrapper/CmarkGFMWrapper.swift
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/tools/hash-vendor.sh
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/VENDOR.md
- /home/user/iyal-karthik-md/.github/workflows/spike-md-05.yml
- Fuzz log: /tmp/claude-0/s/254805954062/scratchpad/fuzz-asan.log
- C memory probe: /tmp/claude-0/s/254805954062/scratchpad/cprobe/main.c

(Private section stored in rmaheedharan/iyal-security, DOC-SEC-001.)
