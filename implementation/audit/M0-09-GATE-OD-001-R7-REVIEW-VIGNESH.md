# GATE-OD-001 round 7 review (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at 6141c2ef8e85c1bd7aa0e488d123ee49ff104cf0, compared with 5505c3f
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R7-PRIVATE-VIGNESH.md` (DOC-SEC-001)

**What I ran:** `test_neg_xcode_round7` and `test_meta` (55 tests, OK) in a temporary worktree, since removed. Probes of `scan()` in both file types; the real-project fixture (14 findings vs empty base, 0 vs itself, no S-XC-000, same as round 6); the Swift Build xcspec files.

## Verdict: CHANGES REQUIRED

Both round-6 blockers are closed: every private string from my round-6 review and Yazhini's now gets a finding. But round 7 adds a new path of the same kind: the allowed reference to the target name takes its value from the target object's name, which the gate does not check. Two normal-looking edits reopen the R6-1 module-name attack with zero findings.

## Status of round-6 findings

| # | Status |
|---|---|
| R6-1 | CLOSED for literal values; reopened in a new form by R7-1. |
| R6-2 | CLOSED |
| R6-3 | CLOSED |
| R6-4 | CLOSED as documented |
| R6-5 | CLOSED |
| R6-6 | Documented limit; accepted for now |

## Findings

**R7-1. MAJOR, blocking. An allowed reference takes its value from the target name, which the gate never checks.** (`_NAME_VARS`, `VALUE_SHAPES` name forms, `Model.link_records`; XC-ALLOW-001)
- Name shapes allow `$(TARGET_NAME)` and `$(PRODUCT_NAME)`. In normal projects the product name is the target name, and the target name comes from the target object's `name`, which link records do not hash.
- The module name reaches the swift driver as a separate argument; the target name also reaches other tools' command lines, some of which split on spaces.
- Required fix, either: (a) drop `$(TARGET_NAME)` and bare `$(PRODUCT_NAME)` from shapes of names that reach a command line, keeping only `:c99extidentifier` for the module name and `:rfc1034identifier` for the bundle id; or (b) give target names (and `productName`) a shape: a rename is S-XC-001, and a name with `@`, `/`, a quote or a word starting with `-` is S-XC-000. Tests through the whole gate; add to runner item 1.

**R7-2. MAJOR, fix before merge. The reference stripper accepts text that Xcode may not read as a reference.** (`_REF_INNER`, `strip_refs`) Spaces, `@` and `/` inside a reference, and mismatched closers, are accepted. On non-listed settings this hides an `@` word (S-XC-001 instead of S-XC-000), including in the runpath setting. Fix: a reference body is `NAME` or `NAME:op` with NAME `[A-Za-z_][A-Za-z0-9_]*` after inner references are removed, with matching closers; anything else is S-XC-000.

**R7-3. MINOR. A list value passes a single-value shape.** Fix: single-value names accept a string only; a list misses the shape (S-XC-001).

**R7-4. MINOR. The bundle identifier shape allows a leading hyphen.** Fix: each dot-separated part starts with a letter or digit. Add a test for the rfc1034identifier operator turning `_` into `-`.

**R7-5. NOTE.** A nested reference inside a normal operator form is not reported as an operator form; it still misses the shape (S-XC-001), so it fails safe.

## Things that held
Reference prefixes, `$$`, operator chains and `:default=` give S-XC-000; token placement rules hold; xcconfig `//` comments handled; no false positives; round-6 test edits are stricter, not weaker.

## Owner decision: bare `@rpath` in DYLIB_INSTALL_NAME_BASE
Recommended safe option: allow exactly `@rpath` (whole value, exact case, no other text or reference) only in DYLIB_INSTALL_NAME_BASE, still under the token-segment block. The setting is not allow-listed, so a change stays S-XC-001. Bare `@rpath` stays S-XC-000 everywhere else. `@rpath/` already works today as a stopgap.
