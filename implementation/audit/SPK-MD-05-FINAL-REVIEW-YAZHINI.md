# SPK-MD-05 final security re-check — Yazhini

- Branch: spike/md-01, f988293..585b936
- Date: 2026-12-07
- Reviewer: Yazhini (independent, read-only)
- Private details: private security repository (DOC-SEC-001).

## Verdict: APPROVED WITH NON-BLOCKING NOTES

From the security side the parser decision can move from PROVISIONAL to ACCEPTED, subject to M1 conditions 1–5 (Spikes/SPK-MD/PARSER-AUDIT.md:118-126). No memory-safety defect, no provenance bypass, no credential exposure. Every earlier reported bypass was re-run and is closed.

## Evidence
- Own run at 585b936 (Linux, Swift 6.3.1) against a fresh upstream clone at 7fe8904: verify-provenance 64 blobs OK; check-symbols OK (4 default-visibility symbols, all `iyal_cmark_*`).
- CI run 47750454264: Linux (sha256 OK, VALIDSIG pinned fingerprint, provenance, symbols, RSS at baseline, ASan/UBSan 35/35, TSan 2 tests, libFuzzer 136,178 and 52,690 runs no crashes); macOS (35/35, symbols, RSS at baseline).

## Earlier notes

| Note | Status |
|---|---|
| 1a memory figures | VERIFIED |
| 1b per-shape RSS | VERIFIED (N1) |
| 2 TSan count | VERIFIED |
| 3a dot-files, find loop | VERIFIED |
| 3b `--no-filters` | VERIFIED |
| 3c CODEOWNERS for tools/ and Sources/CCmarkGFM/ | OPEN — M1 condition 5 |
| 3d VENDOR.md provenance text | VERIFIED |
| 3e Package.swift reviewed as code | OPEN, recorded |
| 4 symbol allowlist | VERIFIED (N2) |
| PGP signature with pinned fingerprint | VERIFIED |
| M1 conditions recorded | VERIFIED |

## New findings (all non-blocking)
- N1 LOW: rss-check selects shapes by substring; an unknown shape exits 0 with a low RSS, so a renamed shape makes the monitor blind. Require the shape row, or warn below ~0.5x baseline. Monitoring only.
- N2 LOW/INFO (Linux only): check-symbols flags only DEFAULT visibility; PROTECTED is not flagged. Treat anything not HIDDEN/INTERNAL as exported. Fold into M1 condition 2.
- N3 INFO: the macOS symbol filter only looks at some sections. Fold into M1 condition 2 (export listing on the final binary).
- N4 INFO (carried over): duplicate check does not count weak duplicates; covered by M1 condition 2.
- N5 INFO: agrees with Vignesh note 3 — the `expected` count is circular; the comment about COPYING is wrong.

## Conditions for ACCEPTED
1. Long libFuzzer campaign (30 min+ per target) before M1 integration, then nightly.
2. One-cmark and visibility check on the final app binary and every linked framework (cover N2–N4).
3. Implement and test the M1 runtime rules (serial executor, never on main actor, newest-wins or try-lock, watchdog, stalled means tiling only).
4. Keep memory figures and the RSS monitor (monitoring only); fix N1.
5. CODEOWNERS for `tools/` and `Sources/CCmarkGFM/` (and review Package.swift as code) before provenance becomes product CI.
