## Vignesh review: SPK-MD-05 parser integration (`spike/md-01` @ 8a50d6b), DR-K8-PARSER-002

**Verdict: CHANGES REQUIRED.**

**Can the parser move from PROVISIONAL to ACCEPTED (my side)? Not yet.**
- The vendored code is correct and I accept it. So are the generated headers, the provenance, the parse lock, the input cap and the macOS evidence.
- The blocker is item 2, the position wrapper. It says "proven start" for inline nodes in three common Markdown cases where the byte is actually wrong. No test, corpus row or fuzz check can see this.
- Once findings 1 and 2 are fixed and have regression rows, I expect to approve. That only needs a re-review of the mapper diff.

### What I verified (evidence)
- **Upstream tag:** `git ls-remote` gives tag object `cdd54ab…` and `^{}` commit `7fe8904ee31f…`. A fresh clone of tag 0.29.0.gfm.14 gives commit `7fe8904`, tree `51ed4fd…`, matching VENDOR.md.
- **Vendored files:** `diff -r` against that clone shows `upstream/src` and `upstream/extensions` are byte-identical. The only files left out are the ones VENDOR.md lists (main.c, CMake files, `*.in`, `*.re`). COPYING is identical.
- **Tree hash:** `tools/hash-vendor.sh` gives `3d0dc26c…16a9`. This equals VENDOR.md and the macOS run log.
- **gen/ headers:** `config.h` is `config.h.in` with the cmakedefines turned on, nothing else changed. The version header matches CMakeLists (0, 29, 0, 14). The export headers are fine.
- **Shim:**
  - The parse lock is needed and correct. Upstream changes the global `SPECIAL_CHARS`/`SKIP_CHARS` tables in `process_inlines` (blocks.c:443/454), and the lock covers parser new → feed → finish → free.
  - Walking and freeing the tree outside the lock touches no global state.
  - The extension registration mutex is correct.
  - The `is_leaf` copy matches upstream `S_is_leaf`.
  - The inline skip with `cmark_iter_reset(…, EXIT)` keeps the depth count right.
  - The own node buffer has removed the double parse.
- **Linux, Swift 6.3.1:**
  - `swift build`: OK. `swift test`: 27/27 pass. `swift test --sanitize=thread`: 27/27 pass, exit code 0 (only the tail of the log was kept).
  - `corpus`: 200/200 pass, 3,146 blocks exact.
  - `fuzz`, 90 s: pass.
  - Deep ordered lists of 2 MiB, which skip the early-out: 0.4–0.9 s, peak memory under 0.5 GB.
- **macOS run 47690455485:**
  - headSha 8a50d6b, branch `spike/md-01`, all steps success. Tree hash matches, 27 tests pass, corpus 200/200, fuzz 205k iterations with 0 violations, scale gate 0 violations.
  - The 148 KB `[a](` outlier is 14.9–16.0 ms on macos-26, so it did not come back.
- **Spike workflow:** only on push to `spike/md-01`, `contents: read`, pinned actions, no secrets. Commit 8a50d6b is not in `origin/main`.

### Findings

**1. Major — the mapper says "proven start" for inline nodes where the byte is wrong.**
Where: `PositionMapper.swift:203-215` (`startByteFits` returns `true` for text, link and other types) and `:270-279`.
Reproduced with `cmark-harness dump --inlines`:
- **Link reference definition before a paragraph.** Input `[a]: /u\nfoo *b*\n`: text "foo " maps to `s0`, which is the `[` of the definition; the real start is 8. The same happens inside a block quote (`> [a]: /u\n> foo *b*`) and inside a list item (`- [a]: /u\n  foo …`). cmark keeps the paragraph's first line as the start but counts inline columns in the text left after the definition is removed.
- **Escaped pipes in table cells.** In `| \| \| x *y* z |`, text " z" maps to `s23` (`y`); the real start is 25. Each `\|` shifts later inline columns by −1. In `| \| x `c` y |`, text " y" maps to the closing backtick.
- **GFM extended autolink.** In `see www.x.com`, the link and its text map to `s3` (the space); the real start is 4.

Impact: these are exactly the "valid but wrong byte" results that rule 6 is meant to stop. INV-5 label analysis or link state would use wrong offsets. The fuzz only checks safety rules (in range, nesting), the corpus only checks inline starts for hand-written rows, and the generated documents only check top-level blocks. So the gates cannot catch this.

Fix:
- Add a content check. The shim returns `cmark_node_get_literal` for text and code nodes; the mapper accepts `.startOnly` only when the source bytes at the start match the literal, or match it through escapes and entities. If the check fails, the node is opaque.
- Until then, also make these cases opaque:
  - inlines in a paragraph whose first lines are a link reference definition;
  - inlines in a table cell after an escaped pipe;
  - autolink-extension links: require `[`/`<` for `link`, otherwise opaque.
- Add corpus rows for every reproduction above.

**2. Major — code spans are always opaque, and only wrong ones pass.**
Where: `PositionMapper.swift:208`.
cmark reports the start of a `code` node at its content column, not at the backtick:
- `a `b` c` gives code at 1:4, which is `b`, so it becomes `unexpectedStartByte`.
- A code span is only accepted when an escaped-pipe shift moves the column onto the backtick, which is wrong (example in finding 1).

Fix: map a code node to the opening backtick run (look left from the content column for the backtick run), or make it always opaque. Add a test.

**3. Minor — the depth early-out rejects legitimate documents.**
Where: `iyal_cmark.c:50-66, 75`.
These real depth-1 or depth-2 documents return `tooDeep(129)`:
- a fenced code block holding one line of 130 `>`;
- a thematic break written as `- ` repeated 130 times;
- an indented code line of `> ` repeated 130 times.
The whole document then loses parser structure.

Fix: the post-parse depth check already enforces the cap, and the worst slow case is about 1.3 s, under the 4 s gate. Either remove the early-out, or use it only to log and then parse normally. Add the three cases as tests.

**4. Minor — the parse lock is not reflected in the audit or in the runtime design.**
Where: `PARSER-AUDIT.md:94` still says "Parsers themselves are per call and not shared between threads". `:89` describes a stuck parse holding one thread.
With the global lock, every parse waits behind one slow 2 MiB parse (about 0.9 s), and a stuck parse blocks all the others. That is worse if callers use cooperative-pool threads.

Fix:
- Update note 12 and the "Runtime behaviour" text.
- For M1: one serial parse executor outside the cooperative pool, `trylock` or a queue-depth check, and the "stalled" flag set from that executor.

**5. Minor — `endDisagrees` is skipped in two cases.**
Where: `PositionMapper.swift:263`.
The end check is skipped when `n.endLine < 1` or when `tileLastLine` returns nil (empty tile). The node is still marked `.exact`. I did not find an input that does this, but the rule should fail closed.

Fix: in both cases, return `.opaque(.endDisagrees)`.

**6. Minor — C18-ANSWERS section 1 still describes the old A1 design.**
Where:
- `C18-ANSWERS.md:28` describes "one sheet … wait again, or quit now".
- `:12` says `terminationDrainBudget` "5 s in total", but Q2 says 5 s local and 15 s network.
- `:13` says "'quit now' is not offered as safe", but Q-ERR says Quit Anyway is never offered.
All three contradict C18-QUIT-001 (A2) and section 1.3. An implementer will read section 1 first.

Fix: rewrite those rows and point to 1.3.

**7. Minor — open points in C18 1.3 and 1.4.**
- `:57`: budget 2 is "counted from the cancel". It is not clear whether a repeated Cmd-Q restarts it; if it does, Quit Anyway may never appear. Say it counts from the first cancel for the same stuck save.
- `:53/:66`: Q-ERR gives no terminate reply, and does not say whether the drain still runs (if all saves land, quitting is safe). Specify both.
- `:86`: until the logout signal is verified, the fallback is the 1.3 path. At logout that cancels the logout when a network save hangs, which is what C18-QUIT-002 (B1) rejected. Record this as a temporary gap that needs the owner's acknowledgement, or make the macos-26 signal test a gate before C18-QUIT-002 is claimed.

Everything else in 1.3 and 1.4 matches Nila's A2/B1 text and her 9 guarantees: banner buttons, budgets 1 and 2, no default button, VoiceOver announcement, B1 with no UI and a 5 s cap, and reply false only when a recovery copy fails.

### Non-blocking notes
- **a.** The tree hash does not cover `gen/` and `shim/`. They are IYAL code reviewed through git, but they could be added to a second hash.
- **b.** `CMARK_GFM_EXPORT` sets default visibility. In M1, if another cmark (for example swift-cmark through swift-markdown) is linked, symbols will clash. Plan symbol prefixing or hidden visibility.
- **c.** cmark's default allocator calls `abort()` when memory runs out. The worst case is about 0.6 GB per 2 MiB, so an out-of-memory error crashes the app. The audit should say this; a node budget is the escalation already named.
- **d.** VENDOR.md:49 says every fuzz input slower than 250 ms is re-timed. The code (`Fuzz.swift:101-104`) re-times only the first 3 inputs of 600 KB or more. Fix the wording.
- **e.** PARSER-AUDIT.md:3/7 still says "I did NOT build anything" and "Reviewer: Vignesh (pending)". Mark these as superseded by the SPK-MD-05 update.
- **f.** Inputs like two blank lines inside a list, or an unclosed fence with trailing blank lines, fall back to opaque safely (`endDisagrees`). This is correct but lowers coverage; worth one corpus row each.

### What is needed for my approval
- Findings 1 and 2: fixed, with regression rows.
- Finding 3: fixed, or the early-out removed.
- Findings 4–7: these are text corrections and can go in the same change.

After that, from my side the vendored integration and the parse lock are ready for PROVISIONAL → ACCEPTED (Yazhini's review is still needed).

Files: `/home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CmarkGFMWrapper/PositionMapper.swift`, `/home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CCmarkGFM/shim/iyal_cmark.c`, `/home/user/iyal-karthik-md/Spikes/SPK-MD/PARSER-AUDIT.md`, `/home/user/iyal-karthik-md/Spikes/SPK-MD/C18-ANSWERS.md`, `/home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/VENDOR.md`. I removed the scratch worktree and the clones; I edited no repo files.