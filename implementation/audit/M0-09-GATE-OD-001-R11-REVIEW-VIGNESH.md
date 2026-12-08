# GATE-OD-001 round 11 check (Vignesh)

- Reviewer: Vignesh (independent, read-only)
- Branch: m0/gate-od-001 at bb5bb6053621c385e4ecbe96f37df6ae7e3d24d9, compared with 7079bce
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R11-PRIVATE-VIGNESH.md` (DOC-SEC-001)

## Verdict: CHANGES REQUIRED (one Major finding, R11-1)

**Checked:** the round-11 diff (`_sub_top_level_never_empty`, `name_value_danger(t, key)`, `name_setting_empty`, the empty-target-name branch), the new and edited tests, the Round 11 doc section. All R10 private strings from both reviewers in both file types, plus new probes. Rounds 6–11 and `test_meta` (177 tests) OK, including the real-project fixture.

## R10-1: closed for all string values
Empty, blank or reference-only PRODUCT_NAME/TARGET_NAME (also lower-case and condition keys), nested and built forms, TARGET_NAME built from PRODUCT_NAME, the chained case, and empty or blank target names are all S-XC-000 in both file types, on every run.

## R11-1 (Major). An empty list value bypasses the premise check. (`checked_problems` with `name_setting_empty`)
`checked_problems` loops over the parts of a list value; an empty list has no parts, so the empty-value rule never runs, while Xcode expands it to an empty string. A name setting that starts with the product or target name reference can then expand to an option word, with S-XC-001 only. Project file only. Fix: for PRODUCT_NAME and TARGET_NAME, judge the joined value of a list (an empty list counts as empty), not only each part. Add tests.

## Other bypass questions (fine)
- `PRODUCT_NAME = $(inherited)` is never empty: the inherited value is the checked project-level value or Xcode's default.
- PRODUCT_NAME referring to a TARGET_NAME build setting: empty or reference-only TARGET_NAME values are S-XC-000; `TARGET_NAME = $(inherited)` stays clean. Only the list form gets through.
- Wrong-case `$(INHERITED)`, unbalanced brackets, a no-break space value: S-XC-000. A zero-width space value is not S-XC-000 but harmless.

## False positives
None found; normal values stay clean or S-XC-001; real-project tests pass.

## The stricter TARGET_NAME rule
No realistic false positive; overriding TARGET_NAME is rare and failing closed is acceptable. Agree to keep it.
