# GATE-OD-003 plan: faster gate self-tests and consistent xcconfig white space

Owner: Karthik. Base: ac03915 (m0/quality-gate). Branch: m0/gate-od-003.
No test case was removed or skipped and no assertion text was changed. Trade-off, stated honestly: for about 200
Xcode call sites (and workflow cases 1 and up) a BLOCKED result is now answered by the Xcode check alone in the test
process, so by default those tests no longer prove that the WHOLE `quality-gate static` exits 11 on that input (the
other static steps, the report writer and the shell wrapper are not run for them). That proof is kept by the two
switches below and a CI job that must run them. No spec, decision, approval or acceptance file was changed
except the `cases` list of GATE-NEG-XCODE-014 in `spec/tests.toml`, which only GROWS by 7 names.

## Task B (N2-1 / R2-1): only space and tab are white space outside a value

File: `tooling/spec/xcode_checks.py`.
- `_XCC_SETTING` used `\s`, which in Python also matches NBSP and other Unicode spaces. Now it uses `[ \t]` before the
  key, between key and `=`, in and between conditions, and after `=`. A negative look-ahead after `=` refuses a
  Unicode space that follows the `=` (with or without normal spaces first), so it is not folded into the value.
  A line that does not match gets `S-XC-000 ... cannot parse xcconfig line (fail closed)`.
- The blank-line test and the `#` directive test in `scan_xcconfig`, and the directive split in `_xcc_sequence`,
  now strip only space and tab (`strip(" \t")`), so a line of only NBSP, or an NBSP before `#include`, is S-XC-000.
- A Unicode space inside a value (`SOME_NOTE = a<NBSP>b`) is still not blocked by this rule (unchanged).
- The 17 findings of `Tests/Gate/data/real-project` are byte-identical: a hash of `vars()` of all 17 findings
  (code, file, message, shas, state) is `1c3463bb88e0...f298c` before and after (checked against ac03915).
  The existing round 7 test (count 17, codes 7/8/2) passes.

New tests (all in `Tests/Gate/test_neg_xcode_round12.py`, listed in `spec/tests.toml` GATE-NEG-XCODE-014):
- `TestUnicodeSpaceOutsideValue.test_the_three_reviewer_forms_are_S_XC_000`
  (`SDKROOT = <NBSP>macosx`, `PRODUCT_NAME<NBSP>= Demo`, `<NBSP>SDKROOT = macosx`; each gives exactly S-XC-000)
- `TestUnicodeSpaceOutsideValue.test_every_position_and_space_kind_is_S_XC_000` (6 space kinds x 6 positions)
- `TestUnicodeSpaceOutsideValue.test_a_line_of_only_a_unicode_space_and_an_indented_directive_are_S_XC_000`
- `TestUnicodeSpaceOutsideValue.test_space_and_tab_still_work_in_every_position`
- `TestUnicodeSpaceOutsideValue.test_the_regex_does_not_match_a_unicode_space_outside_a_value`

## Task A: speed-up

### Why it was slow
Measured on Linux: creating a sandbox repo costs about 0.02 s. One full `quality-gate` subprocess costs about
0.5 s (profile: secret scan regex 0.22 s, Python start and compile 0.12 s, about 34 git subprocesses 0.09 s). The
Xcode test files make 40 to 174 sandboxes and one full gate run each (round 5: 174 runs, 105 s). So the cost was
the full gate run per probe, not `git init`. On macOS process start is slower, so the gap is larger.

### What changed
1. `Tests/Gate/gate_harness.py`: new `Sandbox.run_static_xcode_fast(base)`. It runs the gate's own
   `Run.xcode_check(False)` (the exact function `quality-gate static --base BASE` calls) in the test process, on the
   sandbox repo, with os.environ replaced by the scrubbed sandbox environment (no GIT_* leak) and cwd restored after.
   It returns a process-like result (exit 11, same S-XC codes, same stderr lines) ONLY when the Xcode check FAILS. If
   the check passes, or anything unexpected happens, it returns None and the caller runs the real gate.
2. `Tests/Gate/test_neg_xcode.py`: `XcodeCase.change(..., mode="static")` tries the fast check first.
   `change` is used by `probe` (round 3), `both` (round 4/5), `expect`, `clean` and many direct tests.
   Effect: every BLOCKED Xcode result no longer pays for the secret scan, workflow lint, syntax check and so on;
   every ALLOW / clean result, every non-static mode (commit, push, pr) and every direct `sb.run(...)` still runs the
   full gate. All assertions are unchanged.
   Tests that go from full-gate to in-process-for-blocked-results: every test that reaches `change` in
   test_neg_xcode.py, test_neg_xcode_approvals.py, test_neg_xcode_inputs.py, test_neg_xcode_packages.py,
   test_neg_xcode_round3.py, round4, round5, round6, round7 (about 200 call sites; e.g. round 5 went from 174 full
   gate runs to 11).
   Not covered by the fast path (so unchanged): any change where the Xcode check passes.
3. Full path stays covered: new `TestFastPathMatchesFullGate` (round12 file) compares, for 6 blocked cases
   (project-file flag, response file, xcconfig flag, hardened runtime off, unparsable line, sandbox off) the fast result
   with a real `quality-gate static --base` run: same exit code 11, same S-XC code set, same S-XC and
   approval stderr lines. A second test proves a clean change is NOT answered in-process (ALLOW from the real gate).
   Existing tests that call `sb.run(["static"|"commit"|"push"|"pr", ...])` directly after `project()` also still
   exercise the full path for blocked and clean Xcode cases (for example TestSXC001 commit and push tests,
   test_neg_xcode_approvals).
4. `Tests/Gate/test_neg_static.py`, `TestWorkflowRules.test_each_bad_workflow_is_flagged_and_good_variant_is_not`:
   the bad variant of cases 1..n now calls `static_checks.workflow_lint(repo)` directly (the call `stage_static`
   makes; any finding makes static exit 11) instead of a full gate run. Case 0 bad variant and every good variant
   (which asserts exit 0) still run the full gate. Full-path block for workflows is also covered by
   `test_commit_mode_lints_staged_workflow_not_working_copy`. The assertion that the code is present is kept.

### Round 2 (reviews of a4f7802)
- Switches in `Tests/Gate/gate_harness.py`: `IYAL_GATE_TEST_PARITY=1` runs the real `quality-gate static --base` after
  EVERY fast answer and asserts the same exit code, the same S-XC code set, the same S-XC and approval stderr lines and
  no V-GATE-* code (workflow cases 1 and up also run the full gate). `IYAL_GATE_TEST_FULL_PATH=1` turns the fast path off.
  CI job that must run it: the Gate self-test job of the Xcode/CI pull request (Aravind), with
  `IYAL_GATE_TEST_PARITY=1`, on every pull request that touches `tooling/spec/**` or `Tests/Gate/**` (and on a schedule).
  Until that job exists the default run does not prove the whole-gate exit for these cases. No workflow is changed here.
- F1 (directive lines): `_XCC_INCLUDE` is `[ \t]` only and nothing may follow the closing quote; a directive that
  does not match is S-XC-000. `_xcc_sequence` keeps the quoted file name exactly as written (only runs of space and tab
  outside the quotes are collapsed, by `_xcc_directive_key`). Tests: class `TestDirectiveWhiteSpace` (round12 file),
  including the full `scan()` redirect case.
- Conditions: a condition `[...]` now holds no white space other than space and tab (a Unicode space there gives
  S-XC-000, `TestConditionWhiteSpace`). Other characters inside a condition are still not checked (known limit: the gate
  applies a setting whatever its condition says).
- `run_static_xcode_fast`: restores `sys.path`, catches `Exception`, checks that `gate.__file__` is under GATE_ROOT,
  and is documented as single-thread only.
- Parity test for a partly approved change added; the ESC log test (round 5) is back on the full gate.
- Linux runs of the whole suite after round 2: default 866 tests OK in 370 s; with IYAL_GATE_TEST_PARITY=1 866 tests OK in 693 s (no mismatch).
- Real-project hash unchanged: `1c3463bb88e0...f298c`.

### Round 3 (re-review of 1a2334c)
- `IYAL_GATE_TEST_FULL_PATH=1` now works: the parity tests of the fast path itself call
  `run_static_xcode_fast(base, force=True)`, so they reach the in-process check whatever the switch says (no skipTest).
- Exact CI command for the parity job (Aravind, Xcode/CI pull request). Call it directly:
  `IYAL_GATE_TEST_PARITY=1 python3 -B -m unittest discover -s Tests/Gate`
  Do NOT run it through `quality-gate selftest|commit|pr`: the gate removes every `IYAL_GATE*` variable from the
  environment of the self-tests (gate.py SCRUB_ENV_PREFIXES, so the self-tests do not depend on the caller), so the
  switch would be dropped silently and the job would run in default mode. The gate's scrub rule is not changed.
- Evidence line: with the switch on, the process prints at exit `gate-parity: N fast answers compared, 0 mismatches`.
  The job must check that the line is present and N is above 0 (for example `grep -E 'gate-parity: [1-9][0-9]* '`).
- `assert_parity` raises AssertionError explicitly (no bare `assert`).
- Self-test `TestFastPathMatchesFullGate.test_assert_parity_raises_when_the_fast_and_full_results_differ` feeds `assert_parity` fast/full results that differ in exit code, S-XC set, stderr lines and V-GATE code and expects AssertionError each time (Iniya GAP-1).
- An unparsable directive line now says `directive line cannot be parsed: only #include "file.xcconfig" ...`.

### Timings (Linux, one file per process, sequential, seconds)
| file | before | after |
|---|---|---|
| test_neg_xcode_round5 (XCODE-007) | 107.0 | 21.9 |
| test_neg_xcode_round4 (XCODE-006) | 103.5 | 24.6 |
| test_neg_xcode_inputs (XCODE-003) | 92.2 | 37.8 |
| test_neg_xcode_round3 (XCODE-005) | 75.5 | 34.9 |
| test_neg_static (STATIC-001) | 74.3 | 64.3 |
| test_neg_xcode | 36.4 | 20.8 |
| test_neg_approvers (APPR-001) | 36.4 | 20.8 (before was measured while other work ran; same code) |
| test_neg_xcode_packages | 29.6 | 13.0 |
| test_neg_xcresult | 30.8 | 34.7 (no change; noise) |
| others (spec, commit, evidence, swift, gate_spec, rounds 6-12) | 123.1 | 122.8 |
| sum of per-file runs | 726 | 419 |
Full canonical suite (one process): 856 tests, 411 s (it was about 13 min = 780 s on the same host class).
The expected macOS gain is larger because process start is slower there.
Not changed: approvers, xcresult, swift, commit, spec, evidence, gate_spec. They test other modes and need one full
gate run per case; a further speed-up would need a faster gate itself (secret scan regex 0.22 s of 0.5 s), which is
a gate behaviour change and out of scope here.

## Evidence
`python3 -B -m unittest discover -s Tests/Gate`: Ran 856 tests, OK (849 + 7 new) after round 1; 866 after round 2 (849 + 17 new).
