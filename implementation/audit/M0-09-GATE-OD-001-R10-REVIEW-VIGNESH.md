# GATE-OD-001 round 10 check (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at 7079bce877ee1c9b5922df32b7668729cc6919da, compared with bbb1c2a
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R10-PRIVATE-VIGNESH.md` (DOC-SEC-001)

## Verdict: CHANGES REQUIRED

One Major finding of the same kind as R9-1; fix before merge.

**Scope and tests:** diff of `target_name_danger`, `name_value_danger` and the rootObject/targets checks; new round-10 tests. `test_neg_xcode_round10`, `round9` and `round7` (including the real-project fixture) pass. Full suite: Iniya owns that run.

## Status
- R9-1: CLOSED for the strings I reported (both file types, lower-case and conditional keys).
- R9-2: CLOSED (separators in target names are S-XC-000 every run).
- Yazhini's shape items: present and tested; no false positive (normal fixture none; real project 17 vs empty, 0 vs itself).
- No false positives on normal name values.
- Abuse checks that work: case variants, operator and space forms, a second word after a space, odd white space before an option word.

## R10-1 (Major, fix before merge). The "never empty" allowance can be bypassed. (`_REF_NEVER_EMPTY`, round-10 loop in `name_value_danger`)
- (a) The same project can set PRODUCT_NAME or TARGET_NAME to an empty, blank or reference-only value with only S-XC-001; a name setting that starts with that reference plus an option word is then only S-XC-001.
- (b) Nested forms: after inner references are removed, a name built from parts matches as never-empty.

Required correction: (1) treat only top-level, literal `$(PRODUCT_NAME)`, `${PRODUCT_NAME}`, `$(TARGET_NAME)`, `${TARGET_NAME}` in the original text as never-empty, substituted once before the removal loop; (2) make the premise true: a PRODUCT_NAME or TARGET_NAME setting (either file type, any condition) whose value could be empty (empty, blank, or only references other than `$(TARGET_NAME)` and `$(inherited)`) is S-XC-000, or drop the allowance when such a setting is present; (3) tests for the private strings in both file types, keeping normal values and the real-project result unchanged.

## Pre-existing (later round)
A product name set to a reference whose value is an option word, used by another name setting, is only S-XC-001. This comes from the general design and predates round 10; record it with the later-round items.
