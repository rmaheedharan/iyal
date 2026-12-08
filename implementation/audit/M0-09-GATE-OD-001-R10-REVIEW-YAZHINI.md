# GATE-OD-001 round 10 security check (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at 7079bce877ee1c9b5922df32b7668729cc6919da, compared with bbb1c2a
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R10-PRIVATE-YAZHINI.md` (DOC-SEC-001)

## Verdict: CHANGES REQUIRED

The change is small, but R9-1 (fix before merge) is only partly closed.

## Closed (both file types)
- R9-1 for the strings I gave: all hostile strings S-XC-000 on all 8 name settings; minus-sign look-alikes stay S-XC-001 (correct).
- R9-2: `targets` that is not a list, and a root object that is not a PBXProject, are S-XC-000.
- R9-4b: line/paragraph separators, NEL, LF, CR and TAB in a target `name` or `productName` are S-XC-000 changed or unchanged.

## rootObject and targets checks
No way around them found: missing, list, empty, string-object, target, unknown-id rootObject, and dict `targets` are all S-XC-000. A missing or empty `targets` list with an unlisted odd target gives no finding; Xcode does not build unlisted targets (note only).

## False positives
None. Normal template values stay free of S-XC-000; an unchanged normal project has no findings. All round tests pass on 7079bce (298 tests).

## R10-1 (blocks merge; R9-1 not fully closed). Two ways around the "never empty" allowance (`name_value_danger`)
- (a) An empty, blank, or reference-only PRODUCT_NAME or TARGET_NAME value (and an empty target `name`) is only a shape miss, so a name setting that starts with that reference followed by an option word gets no S-XC-000 while its real value is an option word.
- (b) A nested reference is wrongly counted as never empty: after the inner reference is removed, the outer one looks like the allowed name.

Fix: (1) in the "expands to nothing" pass, use the never-empty rule only once, on the original text, and only for a plain reference with no reference inside it; (2) make empty, blank or reference-only PRODUCT_NAME/TARGET_NAME values S-XC-000 in both file types (except PRODUCT_NAME exactly `$(TARGET_NAME)`), and the same for an empty or blank target `name`/`productName` on every run, or drop the allowance whenever such a form is present; (3) tests for (a) and (b), keeping normal template values clean.
