# GATE-OD-001 round 12 test check (Iniya)

- Checker: Iniya (independent acceptance and test verification)
- Branch: m0/gate-od-001 at 03d385db8a4dc8de01eab5aa65698268633c127c
- Date: 2026-12-08

## Verdict: ACCEPT

## Evidence
- Full suite: `python3 -B -m unittest discover -s Tests/Gate`: 825 tests OK (878 s).
- `scripts/quality-gate commit`: ALLOW_LOCAL_DEFERRED, exit 0; 0 blocking findings, 24 known gaps, 2 deferred to CI.
- New file `Tests/Gate/test_neg_xcode_round12.py`: 11 tests. They pass on the unchanged code.

## Mutation checks (scratch copies, deleted afterwards)
- **The list-value fix is undone** (S-XC-000 for a list PRODUCT_NAME/TARGET_NAME): `TestListNameValues.test_every_list_for_a_name_setting_is_S_XC_000` fails for `()`, `( )`, `("Demo")` and `("a", "b")` in every key form.
- **The trailing `;` trim is undone:** `TestTrailingSemicolon.test_the_reviewer_strings_are_S_XC_000` fails (for example `PRODUCT_NAME = ;`, `PRODUCT_NAME = $(A);`), and so do `test_target_name` and `test_the_comment_is_removed_before_the_semicolon`.

## Changes to old tests
- `test_neg_xcode_round10`: the skip was made narrower, and this is correct. Before, any TARGET_NAME value with a reference was skipped, except `$(PRODUCT_NAME).app`. Now only an exact list of three values is skipped, for TARGET_NAME only: `$(PRODUCT_NAME)-helper`, `${TARGET_NAME}-helper`, `$(A)$(B)`. The other CLEAN values, `$(PRODUCT_NAME).$(X).app`, `$(PRODUCT_NAME).app` and `$(A)x-y`, are checked again for TARGET_NAME.
- `test_meta`: the catalogue count went from 22 to 23. This matches the one new entry, GATE-NEG-XCODE-014.
- No other old test changed. No test is skipped or quarantined.

## Scope
I checked the tests, the narrowing and the two fixes only. The code review is done by Vignesh and Yazhini.
