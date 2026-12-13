# M0-09 GATE-OD-002 acceptance check (Iniya)

Verdict: **ACCEPT**

- Branch m0/gate-od-002, commit 210d25a (one commit on 6850ca9, by Karthik). Linux, python3 (stdlib unittest). Scratch worktree, no edit of the developer's tree.
- Skipped or quarantined tests: none. No test was changed.

## 1. Full canonical suite
`python3 -B -m unittest discover -s Tests/Gate` -> **Ran 840 tests in 740.8 s, OK**. Matches Karthik's 840.

## 2. Mutation evidence (scratch copy, one mutation at a time, round 12 file: 25 tests, all OK unmutated)
| Mutation | Result |
|---|---|
| M1: `_xcc_state_code` and `_xcc_tracked` read `val` instead of `xcc_trim(val)` | 9 FAIL: TestTrimmedValueForShapeAndSdk (SDKROOT, PRODUCT_NAME, SWIFT_VERSION, MARKETING_VERSION with `;` or ` ;`) and TestTrimMatchesXcode.test_a_second_semicolon... |
| M2: `xcc_trim` strips every `;` (`val.replace(";","").rstrip()`) | 8 FAIL: TestTrimMatchesXcode.test_xcc_trim_table (`Demo;;`, `Demo ;;`, `Demo; ;`, `Demo ; ;`, `;;`), test_a_second_semicolon..., and TestTrailingSemicolon.test_only_one_semicolon_is_removed |
| M3: R8-1 leading-option check after removing empty references disabled (`name_value_danger`) | 13 FAIL: 12 in TestLeadingOptionBehindEmptyReference, 1 in TestTrimMatchesXcode.test_an_option_word_behind_two_semicolons... |
| M4: pbxproj string reader accepts a bad escape instead of raising (P-1) | 17 FAIL in TestPlistEscapesAreErrors.test_the_project_file_reader_refuses_each_form... (every bad form, value and key) |

All mutations were reverted in the scratch copy. The mutations show the tests would catch a reader that accepts the bad input.

## 3. Approval digests unchanged
- Scanned the real-project fixture (Tests/Gate/data/real-project) with `xcode_checks.scan` at 6850ca9 and at 210d25a: output (code, file, message, digests) of all 17 findings is **byte-identical**.
- Compared with spec/approvals.toml from origin/m0/xcode-ci-g (6f17579): 17 xcode_setting approvals (APPR-XC-REAL-001-01..17); all 17 digests are present in the new findings, and no finding is left without an approval.
- The commit does not touch spec/approvals.toml. The tests TestRealProjectRenames and test_the_real_project_gives_the_same_findings... (17 findings, 0 against itself) pass in the full run.

## 4. Stage timers do not change the decision
- Code check: `stage_timings` is only written (Run.timed, write_report, render_markdown). No decision code reads it.
- Ran `gate.py spec` on 6850ca9 (no timers) and on 210d25a (timers): both ALLOW, exit 0, 24 known gaps. Reports compared: decision, exit_code, findings, counts and results are equal. Only 210d25a has `stage_timings` (`spec` 0.109 s) and the stderr line `gate-stage-time spec: ...`.
- The new test TestHygiene.test_stage_times_are_reported_and_do_not_change_the_decision passes.

## Notes (not defects)
- New cases are registered in spec/tests.toml (15 added); the suite count agrees.
- The Linux run does not replace the macOS runner check; this change does not touch Xcode or native code.
