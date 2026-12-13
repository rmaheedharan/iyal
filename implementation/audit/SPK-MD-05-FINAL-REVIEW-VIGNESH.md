# SPK-MD-05 final re-review — Vignesh

- Branch: spike/md-01, f988293..585b936 (commits 3748322, c4a8892, 3f64174, 585b936)
- Date: 2026-12-07
- Reviewer: Vignesh (independent, read-only)

## Verdict: APPROVED WITH NON-BLOCKING NOTES

From the architecture and correctness side the parser can move from PROVISIONAL to ACCEPTED under DR-K8-PARSER-001/002. Yazhini's security sign-off and her M1 conditions (PARSER-AUDIT.md) are separate.

## Evidence
- Own run at 585b936 (Linux, Swift 6.3.1): `swift build` OK; `swift test` 35/35; `cmark-harness corpus` 255/255 (200 generated + 55 hand-written); 3,921 generated top-level blocks exact. About 25 extra `dump --inlines` probes.
- CI run 47750454264 on 585b936: ubuntu-24.04 (provenance 64 blobs, symbols, RSS step, VALIDSIG pinned fingerprint, TSan "2 tests in 1 suite", ASan/UBSan, both libFuzzer targets) and macos-26 (35/35, symbols, corpus 255/255, scale gate, RSS within baseline) both passed.
- Decisions respected: DR-K8-PARSER-001/002, PARSER-MEM-001/002, C18-QUIT-001/002/003.

## Earlier findings

| # | Finding | Status |
|---|---|---|
| 1 | Wrong proven start for inlines (definition before setext heading) | VERIFIED FIXED (PositionMapper.swift:287, :351-353; corpus rows `r-refdef-before-setext*`) |
| 2, 3, 5, 6, 7a, 7b | | Verified (unchanged) |
| 4 | Parse lock in the audit | Verified; M1 conditions 1–5 added |
| 7c | C18 §1.4 matches C18-QUIT-003 | VERIFIED FIXED (one wording leftover, note 1) |
| note c | Memory figures | VERIFIED FIXED |
| obs. | Hand-written rows replaced generated docs | FIXED (Corpus.swift:268) |
| a, b, d, e, f | | Verified (unchanged) |

## New findings (all minor, non-blocking)
1. `Spikes/SPK-MD/C18-ANSWERS.md:88` still says the default quit path (1.3) is used behind a flag; line 90 says 1.3 is not an allowed shipped state. Delete it or say "development only, never shipped".
2. `PositionMapper.swift:351-353`: no test covers the fail-closed rule on its own. Add a corpus row (for example an unknown named entity followed by emphasis) expecting `literalMismatch`; also a table-cell variant. Record that unknown named entities make the rest of their holder opaque.
3. `tools/verify-provenance.sh`: the new `expected` count is derived from the same `find` as the loop, so it checks nothing (the fixed `n -eq 64` check is what protects). The 4b comment about COPYING is wrong. Drop or make independent; fix the comment.
4. Note: opaque reason `linkRefDefParagraph` is also used when the holder position cannot be resolved; consider a generic reason in M1.
5. Note: macOS job checks only the self-consistency hash; upstream comparison is Linux-only (documented; accepted for the spike).

No security bypass found.
