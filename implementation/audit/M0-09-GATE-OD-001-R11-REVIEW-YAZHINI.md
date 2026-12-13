# GATE-OD-001 round 11 security check (Yazhini)

- Reviewer: Yazhini (independent, read-only)
- Branch: m0/gate-od-001 at bb5bb6053621c385e4ecbe96f37df6ae7e3d24d9, compared with 7079bce
- Date: 2026-12-08
- Private details: rmaheedharan/iyal-security, `m0/M0-09/GATE-OD-001-R11-PRIVATE-YAZHINI.md` (DOC-SEC-001)

## Verdict: CHANGES REQUIRED

## R10-1: closed for the reported strings
All R10-1 strings from both reviewers give S-XC-000 in both file types. Empty or blank target names are S-XC-000 changed or unchanged. Built or nested names no longer count as never empty. TARGET_NAME values get no never-empty credit.

## New probes that hold
`$(inherited)` chains across levels and xcconfig lines; conditional keys; blank values made of odd spaces or escapes; a comment after `=`; trailing line continuation; stray or mixed brackets. Invisible non-blank characters are not treated as empty; not exploitable (not white space to Xcode), hardening note only.

## False positives and performance
None found; rounds 8–11 tests pass (82). 7 MB hostile xcconfig values take 1.5–3.4 s, about the same as round 10, and still give S-XC-000.

## R11-1 (Vignesh), confirmed. Medium, blocking.
An empty list as the PRODUCT_NAME or TARGET_NAME value in a project file skips the empty-value check (S-XC-001 only). Xcode reads it as an empty string. Fix: treat a list value of these two settings as S-XC-000 (simplest, fail closed), or judge the joined text with an empty list counting as empty.

## R11-2 (new). Medium, blocking. A trailing `;` in an xcconfig value hides an empty name.
Xcode's xcconfig parser removes one trailing `;` (and the spaces before it) from a value (Apple's open-source swift-build, `MacroConfigFileParser.swift`, `parseNonListAssignmentRHS`). The gate keeps the `;`, so an empty or reference-only PRODUCT_NAME or TARGET_NAME followed by `;` is seen as non-empty (S-XC-001 only). Fix: in xcconfig, remove one trailing `;` and the spaces before it, like Xcode, before all value checks; or make a trailing `;` S-XC-000. Tests in both file types, including conditional keys.
