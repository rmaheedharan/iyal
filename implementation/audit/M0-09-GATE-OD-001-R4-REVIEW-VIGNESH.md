# GATE-OD-001 round-4 re-review — Vignesh

- Branch: m0/gate-od-001, commit 8c56393 (diff against 93ab356). Date 2026-12-07. Read-only review.
- Evidence: `test_neg_xcode*.py` 247 tests OK; all round-3 probes re-run.
- Private details: private security repository (DOC-SEC-001).

## Verdict: CHANGES REQUIRED

A, B, D, G, P1, P2 and most of P3 are fixed; C and E mostly. One new Major problem (N1). Changed existing tests are stricter, not weaker.

| Item | Status |
|---|---|
| (1)/P2 FLAGS change detection, variable rules, word split, tool options, entitlements path, doc | PARTLY (N1, N2, N4) |
| A hardened runtime / sandbox / RUNTIME_EXCEPTION_* | VERIFIED |
| B manifest vocabulary | VERIFIED |
| C xcconfig order | PARTLY (N3) |
| D false positives | VERIFIED (side effect N4) |
| E decision-log Status | VERIFIED (accepted sets 67/60/60 unchanged; residual N6) |
| F approval output | VERIFIED (edge case N7) |
| G optional items | VERIFIED |
| CODEOWNERS-002/003 | VERIFIED (integration note N5) |
| P1 | RESOLVED |
| P2 | RESOLVED (N1, N2 same class) |
| P3 | RESOLVED for includes; N3 remains |

## New findings
- **N1 MAJOR, blocking.** Some ways to load flags from a file still pass the "@-word" rule (xcode_checks.py:141-168, :84-86). After approval the file contents can change with no finding; breaks XC-EXC-001. Fix: S-XC-000 for any word or comma-separated part starting with `@`, and for clang config-file options; tests in pbxproj and xcconfig.
- **N2 MINOR (confirm on macOS).** The allowed variables `SRCROOT` / `PROJECT_DIR` can be set as build settings and are not checked (:87, :280, :546-553). Fix: make them checked keys or reject setting them.
- **N3 MINOR.** Reordering settings in an xcconfig with no `#include` gives no finding (:938-940); the doc claims order is compared. Fix: compare the ordered sequence when a checked key occurs more than once (or always); test.
- **N4 MINOR.** Whole-word matching misses some tool options with `=` or longer names; quoted words are not matched in unchecked keys (:84-86, :251-259). Fix: add prefixes; strip quotes before matching.
- **N5 NOTE.** decisions.toml marks CODEOWNERS-002/003 ACCEPTED but the branch log lacks the rows; fails closed. Land the log first.
- **N6 NOTE.** Some residual words after ACCEPTED (rescinded, reversed, tentatively, until, conditional) still count. Acceptable now; optional.
- **N7 OPTIONAL.** `_toml_quote` lone surrogate output not valid TOML (fails closed); `Model.resolve_path` rebuilds parent map per configuration; TOOLCHAINS / DT_TOOLCHAIN_DIR / SDKROOT to confirm on Mac.
