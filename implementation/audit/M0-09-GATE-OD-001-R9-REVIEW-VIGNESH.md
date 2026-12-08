# GATE-OD-001 round 9 review (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at bbb1c2a08a2fec7c56262988f3b238df49cec42a, compared with c5bda6b
- Date: 2026-12-08
- IDs: GATE-OD-001, XC-ALLOW-001, GATE-NEG-XCODE-011
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R9-PRIVATE-VIGNESH.md` (DOC-SEC-001)

**What I ran:** `test_neg_xcode_round9`, `test_neg_xcode_round8`, `test_meta` (65 tests, OK) in a temporary worktree, since removed. Direct `scan()` probes in both file types, on the real-project fixture, and with all round-8 private strings from both reviewers. Full-suite count: take from Iniya or CI.

## Verdict: APPROVE (with non-blocking notes)

My R8-1, R8-2 and R8-3 are closed, and so are Yazhini's R8-1, R8-2 and R8-3. No path I tried gives zero findings. Real project: 17 findings vs empty base (7 S-XC-001, 8 S-XC-003, 2 S-XC-004), none S-XC-000; 0 vs itself. No regression or false positive.

## Status of round-8 findings

| # | Status |
|---|---|
| Vignesh R8-1 | CLOSED |
| Vignesh R8-2 | CLOSED |
| Vignesh R8-3 | CLOSED, with a gap (R9-1) |
| Vignesh R8-4 | Recorded for a later round |
| Yazhini R8-1 | CLOSED |
| Yazhini R8-2 | CLOSED |
| Yazhini R8-3 | CLOSED for setting values; target names not covered (R9-2) |
| Yazhini R8-4 / R8-5 | R8-4 same as my R8-3; R8-5 recorded for a later round |
| Iniya MAX_SHAPE_LEN | CLOSED |

## The "shape miss only when new or changed" design
Not abusable. CI uses the merge-base as base, so an unchanged name already passed the gate on main. A new object id, swapped names, a changed `productName`, a moved project, or an object that becomes a target are all reported as new or changed. Hostile names are S-XC-000 every run. The two-commit approval test, with a control case, proves approvals no longer re-block.

## The TAB/LF/CR exception
Safe for setting values: the gate splits words on all white space, shaped settings fail their shape (S-XC-000 in dangerous cases), and logs are escaped.

## Findings

**R9-1. MINOR, fix before merge (cheap). The name-setting rule hides a leading `-` that appears when a reference expands to nothing.** (`name_value_danger`) References are replaced by a letter before the check, so a value that starts with a reference followed by an option word gives S-XC-001 only. If the reference is empty, the real value starts with `-`. Fix: also check the form where each reference expands to nothing, limited to the leading-`-` rule (the `..` rule on that form would flag normal values). Add a test.

**R9-2. MINOR. A line or paragraph separator in a target `name` or `productName` is S-XC-001 once and then silent.** (`target_name_danger` checks only Cc) Fix: use `has_odd_char` there; add a test.

**R9-3. NOTE (older code, later round).** Changing a target's kind (`isa`) while keeping id, name and product type gives no finding; the link digest does not include the target kind. Adding it would invalidate existing link approvals, so the owner should decide when.

## Things that held
Object kinds (all four `isa` rules, no false positive on the real project); data literals; name settings with conditions and lower-case keys; the changed round-8 test was requested in R8-1 and still checks both changed and new cases; no other test weakened.

## Owner question (unchanged)
Bare `@rpath` in DYLIB_INSTALL_NAME_BASE: keep S-XC-000 until M1.
