# GATE-OD-001 round 8 review (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at c5bda6be60b845aee76dc31faf2b9b66bbed9d57, compared with 6141c2e
- Date: 2026-12-08
- IDs: GATE-OD-001, XC-ALLOW-001, GATE-NEG-XCODE-010
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R8-PRIVATE-VIGNESH.md` (DOC-SEC-001)

**What I ran:** `test_neg_xcode_round8` plus `test_meta` (40 tests, OK) in a temporary worktree, since removed. Direct `scan()` probes in both file types and on the real-project fixture. My full-suite run did not finish; take the full-suite count from Iniya or CI.

## Verdict: APPROVE (with non-blocking notes)

Both round-7 blockers are closed. Every round-7 private string from both reviewers now gives S-XC-000, or S-XC-001 where that was the agreed fix. No new path I tried gives zero findings. Real project: 17 findings against an empty base (7 S-XC-001, 8 S-XC-003, 2 S-XC-004), no S-XC-000, 0 against itself; the 3 new findings are the three target names.

## Status of round-7 findings

| # | Status |
|---|---|
| R7-1 | CLOSED |
| R7-2 | CLOSED |
| R7-3 | CLOSED |
| R7-4 | CLOSED |
| R7-5 | CLOSED |
| Yazhini R7-3 (speed) | CLOSED (hostile 4–8 MB in about 1–2 s; worst realistic file about 10 s, inside the 15 s test bound) |

## Things that held
- All target kinds (`isa` ending in `Target`) are covered.
- Escaped characters, odd spaces, duplicate or non-string names: S-XC-000 or S-XC-001.
- The c99extidentifier form cannot produce a leading `-` or `@`; the rfc1034identifier form can produce a leading `-` but never `@`, and the bundle id cannot start with it.
- Digest design: a rename cannot be hidden by other edits; moving a target gives a new-target finding; script-phase digests include owner names; the link digest is unchanged, so existing approvals stay valid.
- Name variables in flag settings are S-XC-000; elsewhere S-XC-001.
- Changed old tests are stricter, not weaker.

## Findings (none blocking)

**R8-1. MINOR, fix before merge. A target name that misses the shape is reported on every run, but its approval works only once.** (`scan_pbxproj` step 0c; `validate.xcode_approved`) The finding is not a state finding, so a base approval counts as used and every later commit is blocked again. Ordinary names hit this (for example some punctuation or a no-break space). Fails closed; a workflow defect. Fix: make the miss-only case a state finding, or report the miss only when the name is new or changed. Add a gate test with an approval across two commits.

**R8-2. MINOR. An enum setting with a bare `$NAME` reference is S-XC-001, not S-XC-000** as round 8 item 4 says. Fix: include bare references in the enum check; add a test.

**R8-3. MINOR. A TARGET_NAME build setting is checked less strictly than the target object name.** Fix: forbid setting TARGET_NAME (like SRCROOT/PROJECT_DIR), or apply the target-name danger rule to it. Runner list: can a build setting override TARGET_NAME?

**R8-4. NOTE.** A name may start with `_`, which rfc1034identifier turns into `-`; safe today only because no allowed shape puts that form first. Consider rejecting a leading `_`, or document it. Finding messages do not escape invisible or bidi characters in names; low risk.

## Owner question
Bare `@rpath` in DYLIB_INSTALL_NAME_BASE stays S-XC-000 until M1; my round-7 recommendation stands.
