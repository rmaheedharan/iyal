# GATE-OD-001 round-3 security re-review — Yazhini

- Branch: m0/gate-od-001, commit 93ab356 (diff against 72934e8)
- Date: 2026-12-07
- Reviewer: Yazhini (independent, read-only)
- Private details: kept in the private security repository (DOC-SEC-001).

## Verdict: CHANGES REQUIRED before merge to m0/quality-gate

All six round-2 findings (N1–N6) and N5 are fixed or properly deferred. No route was found for a branch to approve itself, replay an approval, or forge or reorder the decision log. All 556 gate tests pass. One new blocking problem remains (finding 1).

## Status of earlier findings

| # | Status | Notes |
|---|---|---|
| N1 CR in pbxproj | FIXED | Lone CR/VT/FF/NEL/U+2028/U+2029 in pbxproj or xcconfig is S-XC-000; `//` comments end at CR. |
| N2 Package.swift lexer | FIXED | Unclassifiable forms are findings; `Package@swift-*` is covered. |
| N3 approval replay | FIXED | Hash includes owning object id and productType; shared lists are S-XC-000. |
| N4 risky entries moving between targets | OPEN, documented | "Before main". Not blocking for m0/quality-gate. |
| N5 decision log | FIXED | Read at base on spec, Xcode approval and zero-tests bootstrap paths; fails closed. |
| N6 xcconfig `#include` | FIXED | Include changes are S-XC-003; odd includes are S-XC-000. |
| CODEOWNERS-002 | FIXED | Lists agree; a test checks it. |
| V-TST-009 | FIXED | gate.py:999-1001. |
| Vignesh's earlier findings | FIXED (as checked) | |

## New findings

### 1. HIGH — blocking before merge to m0/quality-gate
Compiler and linker plugin flags can still get past S-XC-001.

- Where: tooling/spec/xcode_checks.py:84-98, :87-88, :519-521, :524-525; callers :458-459, :758-773.
- Problem: the check is a substring blocklist on each value's raw text. Several forms of build flags reach the compiler or linker with no finding, in both project.pbxproj and .xcconfig. Details are private.
- Impact: unreviewed code could run at build time on CI. project.pbxproj has no code owner, so the gate is the only control.
- The round-3 rules text in GATE-OD-001-XCODE-CHECK.md says this cannot happen; it must be corrected.
- Required fix (allowlist, not more substrings):
  - Every setting whose base key ends in `FLAGS` (OTHER_*, WARNING_*, PER_ARCH_*, `*_normal` variants) is change-detected: any new or changed value is an S-XC-001 change finding.
  - In those keys fail closed (S-XC-000) on: any variable reference other than the allowed ones (including bare `$NAME`), any token starting with `@`, and quotes or backslashes inside a token.
  - Regression tests in both file types.
  - Confirm on Mac which other settings name a tool path (beyond CC/LD/LIBTOOL/SWIFT_EXEC).

### 2. LOW — non-blocking, fix before main
The Status rule (tooling/spec/gate.py:175-189) still accepts negative trailing text after ACCEPTED (for example "pending", "not yet"). Low because the log is read at base and decisions.toml must also say ACCEPTED. Fix: void on negative words, or allowlist existing tails.

### 3. LOW — hardening (owner decision)
- `project/DECISION_LOG.md` has no code owner. Adding it is a governance choice for the product owner.
- The xcconfig path behind baseConfigurationReference is not resolved through parent groups. Resolve it or list it under known limits.

Still recorded from earlier rounds: N4 (before main), workflow_call follow-up, signed-artifact and entitlement checks (before main), CODEOWNERS case-sensitivity note.
