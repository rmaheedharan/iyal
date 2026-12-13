# GATE-OD-001 round-4 security re-review — Yazhini

- Branch: m0/gate-od-001, commit 8c56393 (diff against 93ab356). Date 2026-12-07. Read-only review.
- Evidence: all 599 gate tests pass; all round-3 forms and Vignesh P1–P3 re-run.
- Private details: private security repository (DOC-SEC-001).

## Verdict: CHANGES REQUIRED before merge to m0/quality-gate

All round-3 findings and Vignesh's P1–P3 are fixed. Two new ways to run unreviewed code at build time remain in parts of project.pbxproj the gate never reads (not regressions). No way found to self-approve, replay an approval, or make the gate fail open.

| Item | Status |
|---|---|
| R3-1 (a)–(e), entitlements side effect, FLAGS change detection | FIXED |
| R3-2 Status words | FIXED (residual N4) |
| R3-3 DECISION_LOG.md code owner | FIXED |
| R3-3 baseConfigurationReference through groups | PARTLY (N5) |
| Vignesh P1, P2, P3 | FIXED |
| Hardened runtime / sandbox / RUNTIME_EXCEPTION_* via variables | FIXED |
| Round-2 forms | Still closed |
| CODE_SIGN_IDENTITY as free text | ACCEPTABLE (N6 for display) |
| Round-2 N4 (risky entries moving between targets) | OPEN, before main |

## New findings
- **N1 HIGH, blocking.** Build settings that name a tool path or choose the linker/toolchain, outside the checked list, are not change-detected (xcode_checks.py:73-80, :121-129, :542-557). The Swift Build spec files confirm these settings reach the compiler/linker. project.pbxproj has no code owner. Fix: change-detect and apply checked_problems to every setting ending in `_EXEC`, `_TOOL` or `ALTERNATE_LINKER`, plus `TOOLCHAINS`, `LINKER_DRIVER`, `SWIFT_RESOURCE_DIR`, `YACC`, `LEX`, `DEVELOPER_DIR`, `PATH`; confirm with an `xcodebuild -dry-run` on the GitHub-hosted macOS runner; tests in both file types. Owner decision recommended: code-own `**/*.pbxproj`.
- **N2 HIGH, blocking.** Per-file compiler flags in project.pbxproj (build-file settings and synchronized-folder exception sets) are never scanned (xcode_checks.py:410-418). Fix: any new or changed per-file flags is an S-XC-001 change finding with the checked_problems rules; tests for both object kinds.
- **N3 LOW (before main).** Whole-word matching misses some tool options the old substring match caught (xcode_checks.py:84-111). Fix: substring match per lower-cased word; tests.
- **N4 LOW.** Status rule is still a word deny-list (gate.py:194-212). Fix: exact allow-list of existing tails.
- **N5 LOW.** baseConfigurationReference with an absolute path under a group is not S-XC-000 (xcode_checks.py:481-508, :605-608).
- **N6 LOW.** Control characters in finding messages reach CI logs unescaped (gate.py:507-511).
- **N7 LOW (xcconfig, code-owned).** Swapping or duplicating lines of the same checked setting is not seen when the file has no include (xcode_checks.py:858-865, :937-946).

## Process note
decisions.toml on this branch records CODEOWNERS-002/003 as ACCEPTED; their log rows are only on m0/readiness-audit. Fails closed. Merge the log rows first.
