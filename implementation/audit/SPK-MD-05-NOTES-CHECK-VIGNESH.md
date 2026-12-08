# SPK-MD-05 notes-fix check — Vignesh

- Commit: ed3c9c7 on spike/md-01 (parent 585b936). Date 2026-12-07. Read-only review.
- Verdict: APPROVED WITH NON-BLOCKING NOTES.

## Evidence
- Own run at ed3c9c7: `swift build -c release`; corpus 257/257. With PositionMapper.swift:353 disabled: 255/257 (exactly `r-unknown-entity-emph` and `r-unknown-entity-table-cell` fail); restored: 257/257.
- check-symbols OK; test object shows protected and weak protected flagged, hidden skipped.
- rss-check: memory figures only warn; exits 1 only for harness failure, no matching shape, or no RSS figure (tooling failure, accepted under PARSER-MEM-001/002).
- CI run 47836680982 on ed3c9c7: both jobs passed; macOS corpus 257/257; no RSS warnings.
- Corpus count is 257 (255 + 2 new rows), not 259.

## Items
| Item | Status |
|---|---|
| Vignesh 1 (C18-ANSWERS.md:88) | VERIFIED FIXED |
| Vignesh 2 (fail-closed rule test) | VERIFIED FIXED (see F1) |
| Vignesh 3 (verify-provenance.sh) | VERIFIED FIXED |
| Yazhini N1 (rss-check blind on renamed shape) | VERIFIED FIXED |
| Yazhini N2 (PROTECTED symbols on Linux) | VERIFIED FIXED |

## Findings (minor)
- F1 `PARSER-AUDIT.md:112`: wrong reason. cmark decodes `&Aacute;`; it is unknown only to the mapper's short entity table, so the literal cannot be proven. With the rule off, the emph spans were correct, not wrong. Reword; record the full entity table as an M1 improvement (named entities outside the table make the rest of the holder opaque — safe, loses coverage).
- F2 `PARSER-AUDIT.md:108` and `:103`: condition 5 lacks "Package.swift reviewed as code"; use the decision's wording "before M1 parser integration is done".
- F3 `cmark/VENDOR.md:92` (existing text): describes the memory-heavy input shape in a public file. Low impact (accepted risk, PARSER-MEM-002). Replace with neutral wording.
- Cosmetic: rss-check.sh:26 labels a failing case `::warning::`; `::error::` fits better.
