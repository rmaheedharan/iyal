# GATE-OD-001 round 7 security review (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at 6141c2ef8e85c1bd7aa0e488d123ee49ff104cf0, compared with 5505c3f
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R7-PRIVATE-YAZHINI.md` (DOC-SEC-001)

**Evidence:** `test_neg_xcode_round7` and `test_meta` (55 tests, OK) in a temporary worktree, since removed. Direct `scan()` probes, including on the committed real-project fixture; Swift Build xcspec files.

## Verdict: CHANGES REQUIRED

Round 7 closes everything round 6 found, in both file types. But the new name variable forms pull in a value the gate never checks (the target name). The reference stripper also hides text inside a reference, and its run time grows with the square of nesting depth.

## Status of round-6 items

| Item | Status |
|---|---|
| R6-1 | CLOSED for every reported string; new gaps R7-1, R7-2 |
| R6-2 | CLOSED |
| R6-3 | CLOSED (a symlinked .xcconfig fails closed in push/staged mode) |
| R6-4 | CLOSED |
| R6-5 | CLOSED; new quadratic path in R7-3 |
| R6-6 | CLOSED |
| Cross-project note | CLOSED |
| Vignesh R6-4 apostrophe | CLOSED |

Also holds: nested, unbalanced, mixed-bracket, `$$`, `$()` and operator-chain references; upper-case operators; CRLF and BOM; VT/FF/CR/NEL/U+2028 and non-UTF-8 (S-XC-000); non-Latin letters in names (S-XC-000); token placement rules.

## Findings

**R7-1 HIGH, blocking. The allowed name variables import the target name, which the gate never checks.** (`_NAME_VARS`, `VALUE_SHAPES`, `Model.link_records`) A target rename plus an allow-listed module-name line reaches the swift driver's module-name argument with zero findings. The rename also lets the product name carry path or quote characters (reopening Vignesh R6-5). Required fix: (a) give target `name` and `productName` the PRODUCT_NAME text shape (miss: S-XC-001; `@`, leading `-`, `/`, `\`, `..` or a quote: S-XC-000); (b) a new or changed target or product name is a change finding (or include them in the link digest); (c) preferably accept only the identifier-cleaning operator forms in the module name and bundle id; (d) tests in both file types and on the real-project fixture. (Same as Vignesh R7-1.)

**R7-2 MEDIUM, blocking. Text inside a reference is removed without being checked.** (`strip_refs`, `_REF_INNER`) Reference bodies with spaces, `@`, `-`, quotes, backquotes or commas are dropped, so hidden words give only S-XC-001, in token settings, search paths and non-listed settings. Fix: S-XC-000 for any reference whose inner text (after nested references are removed) is not `[A-Za-z0-9_]+` or an allowed operator form. Tests. (Same as Vignesh R7-2.)

**R7-3 LOW-MEDIUM, fix before merge. The reference stripper is quadratic on deeply nested references** (one layer per pass). Hundreds of KB take minutes; near 8 MiB, hours. Fix: a single-pass stack parser, or S-XC-000 beyond nesting depth about 8 or N references per value. Timing test near 8 MiB.

**R7-4 LOW, hardening.** (a) Whole-argument enum shapes with any reference other than `$(inherited)` should be S-XC-000, not S-XC-001. (b) The bundle id shape accepts a leading `-`; require a letter or digit first (same as Vignesh R7-4). (c) NUL and other C0 control characters should be S-XC-000 in both file types.

**R7-5 NOTE.** Runner list: whether Swift Build splits list settings into words before reading references; whether it rejects a non-identifier module name.

## Open owner question: bare `@rpath` in DYLIB_INSTALL_NAME_BASE
Recommended: keep S-XC-000 until a framework target exists. When M1 needs it, allow exactly `@rpath` as the whole value of DYLIB_INSTALL_NAME_BASE only, still under the token-directory rule, and still S-XC-001 when new or changed. This is safe only while no `rpath` path exists and the product name is checked (R7-1). No general bare-token rule.
