## Vignesh re-review: SPK-MD-05, `spike/md-01`, 8a50d6b..f988293

**Verdict: CHANGES REQUIRED.** There is one small remaining defect of the same kind as finding 1, plus one doc row that does not yet show the owner decision.

**PROVISIONAL → ACCEPTED from my side: not yet.**
- The vendored code, the parse lock, the shim and the CI evidence are acceptable.
- What blocks it is the position mapper. In the setext-heading case below it still says "proven start" at a wrong byte.
- The fix is small. After it, I expect to approve from a re-review of the mapper diff only. Yazhini's review is still needed separately.

### What I checked
- **Build and tests:** in a scratch worktree at f988293 on Linux, `swift build` passed and `swift test` passed 35/35.
- **Corpus:** `cmark-harness corpus` passed 200/200. 2,896 of the generated top-level blocks map exactly.
- **CI:** run 47742488172 ran on headSha 3dca92e, branch `spike/md-01`. Both jobs passed (macos-26 arm64 and ubuntu with provenance, sanitizers and libFuzzer). Run 47744014652 on f988293 also passed. f988293 changes only one line of VENDOR.md.
- **Owner decisions:** PARSER-MEM-001, PARSER-MEM-002 and C18-QUIT-003 are in `/home/user/iyal/project/DECISION_LOG.md` (lines 135–138).
- **Clean-up:** I removed the scratch worktree and edited no repo files. A separate worktree, `/tmp/claude-0/s/254805954062/scratchpad/yz-md2`, is still registered. It is not mine (it is probably Yazhini's).

### Earlier findings

**1. Wrong "proven start" for inline nodes — PARTLY FIXED.** I re-ran every earlier reproduction with `dump --inlines`:
- `[a]: /u\nfoo *b*`, plus the same inside a block quote and a list item: the inlines are now opaque (`linkRefDefParagraph`).
- `| \| \| x *y* z |` and `| \| x `c` y |`: the cell is opaque (`escapedPipeInCell`) and everything below it is too.
- `see www.x.com`: the link is opaque (`unexpectedStartByte`) and "see " is s0, which is correct.
- Things I also checked that are correct:
  - Text split by an autolink (`see www.x.com and *b* y`) and e-mail autolinks.
  - Tabs after `>` and `-`.
  - An ATX heading with a closing sequence, and table-cell padding.
  - Code spans and inline HTML that run over two lines.
  - Indented definitions, and two definitions in a row.
  - A table that interrupts a paragraph (opaque).
- **New defect (Major), same cause as before.** A link reference definition before a **setext heading** is not covered. `paragraphMayStartWithLinkRefDef` is only applied when `n.type == "paragraph"` (`PositionMapper.swift`, the inline-holder branch: `holderReason = n.type == "paragraph" ? … : nil`). cmark removes the definition and then turns the paragraph into a heading, so the inline columns are counted after the definition. The text content check catches the text nodes, but emph, strong, link and strikethrough nodes only get the start-byte check. Reproductions:
  - `[a]: *\nabcde*b*\n===\n`: emph maps to **s5**, the `*` of the definition. The real start is 12.
  - `> [a]: *\n> abcde*b*\n> ===\n`: emph maps to **s7**. The real start is 15.
  - `- x\n\n  [a]: *\n  abcde*b*\n  ===\n`: emph maps to **s12**. The real start is 21.
- Impact: this is the same "valid but wrong byte" result that finding 1 was about. It needs a crafted input, but it is a correctness hole in a "proven" result.
- Fix:
  - Apply the `[` holder check to `heading` too (setext headings can start with a definition; ATX cannot).
  - Better, as a general fail-closed rule: when any `text` node in an inline holder fails the literal check, make every later inline of that holder opaque, because its columns are clearly off.
  - Add the three rows above to the corpus.

**2. Code spans — FIXED.**
- `a `b` c` maps code to s2. A double run, `x ``a`b`` y`, also gives s2.
- A two-line span maps correctly.
- Spans with stripped padding (`` `` a ` b `` ``, `` `  a  ` ``, `` ` `` ` ``) are safely opaque (`literalMismatch`). That is acceptable, but it is lost coverage that could be recovered later.
- There are unit tests and corpus rows.

**3. Depth early-out — FIXED.** The early-out is removed. The test `validDeepLookingDocumentsAreNotRejected` covers the fence, `- ` and `* ` thematic breaks and the indented `> ` cases. Too-deep documents are still rejected after the parse.

**4. Parse lock in the audit — FIXED.** PARSER-AUDIT note 12 and "Runtime behaviour" now describe the global lock, serialized parses, a stuck parse blocking all parses, and the M1 rule of one serial executor.

**5. End check fails closed — FIXED.** Both paths now give `.opaque(.endDisagrees)`. There is a real case: `<!-- c -->` followed by a blank line has cmark end 0:0. It is now opaque (the `html-block-and-comment` row changed), and there is an empty-tile test.

**6. C18-ANSWERS section 1 — FIXED.** The table and the termination text now describe A2:
- budget 1 is 5 s local and 15 s network;
- `quitAnywayDelay` is budget 2;
- there is no "wait again" sheet;
- Quit Anyway is never offered after Q-ERR;
- the text points to section 1.3.

**7. Open points in 1.3 and 1.4 — PARTLY FIXED.**
- 7a is FIXED: budget 2 counts from the first cancel and is never restarted by Cmd-Q or a new quit request.
- 7b is FIXED: in Q-ERR the drain still runs, the reply is `false` unless every save lands, and then it is `.terminateNow`.
- 7c is **NOT FIXED in the doc.** At f988293, C18-ANSWERS §1.4 step 1 still says "GAP, NEEDS OWNER ACKNOWLEDGEMENT (not decided here)" and still lists the choices (a) and (b). The owner has decided C18-QUIT-003 (DECISION_LOG line 138): B1 is done only after a macos-26 test proves the logout, restart and shutdown signal path; that test is a required check; and no interim gap ships. C18-QUIT-003 is only recorded in the project docs (commit 0aec7fa); no file on `spike/md-01` mentions it. Required correction (Minor): replace the GAP paragraph with the C18-QUIT-003 rule and remove "until verified, the 1.3 path is used" as an allowed shipped state.

### Notes a–f
- **a. FIXED.** There is a second hash, `tools/hash-iyal.sh`, over gen, shim and include, checked in CI.
- **b. FIXED.** Upstream symbols are hidden, only the `iyal_cmark_*` functions are visible, `check-symbols.sh` runs in CI, and there is a "one cmark per process" rule. VENDOR.md says clearly that hidden visibility does not stop a clash between two static copies.
- **c. FIXED.** "Accepted risk: memory and abort()" is in VENDOR.md and PARSER-AUDIT. One small inconsistency remains: VENDOR.md line 88 and PARSER-AUDIT.md lines 89–90 still say "about 0.9 GB". PARSER-MEM-002 and VENDOR.md line 85 give about 1.5 GB on macos-26. Please change those lines to the reference-platform number.
- **d. FIXED.** The re-time wording now matches the code (inputs under 600 KB are always re-timed; larger ones only the first 3 times).
- **e. FIXED.** PARSER-AUDIT is marked as superseded and names the reviewer.
- **f. FIXED.** There are rows for both cases.

### Other observation (non-blocking)
The corpus is capped at 200 documents. The 13 new `r-*` rows therefore replaced 13 generated documents (3,146 exact blocks became 2,896). Generated coverage went down a little without anyone choosing it. Consider making the hand-written rows add to the 200 instead.

### Needed for my approval
- Finding 1 remainder: setext heading with a definition (holder check for `heading`, or the fail-closed rule above), plus the three corpus rows.
- 7c: C18-ANSWERS §1.4 changed to C18-QUIT-003.
- Note c: the memory figures aligned to about 1.5 GB (text only).

Files:
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/CmarkGFMWrapper/PositionMapper.swift
- /home/user/iyal-karthik-md/Spikes/SPK-MD/C18-ANSWERS.md
- /home/user/iyal-karthik-md/Spikes/SPK-MD/PARSER-AUDIT.md
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/VENDOR.md
- /home/user/iyal-karthik-md/Spikes/SPK-MD/cmark/Sources/cmark-harness/Corpus.swift
- /home/user/iyal/project/DECISION_LOG.md
- Earlier review: /home/user/iyal/implementation/audit/SPK-MD-05-REVIEW-VIGNESH.md