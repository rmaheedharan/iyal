# M0-09 GATE-OD-003 round 3 re-review (Vignesh)

_Recorded by Arul (team lead) word for word from Vignesh's report; his reviewer tools are read-only. Note 1: the board item GATE-PARITY-CI is on `m0/readiness-audit` and goes to `main` with PR 2._

Reviewer: Vignesh (independent, read-only)
Change: m0/gate-od-003, commit 50e830b (50e830b8e709ec58bcbd0dfb0d48ea21ed50ecb8) on top of 1a2334c, worktree /home/user/iyal-karthik-od3
Diff reviewed: `git diff 1a2334c..50e830b`
IDs: ENG-BOOT-007, GATE-NEG-XCODE-014, GATE-NEG-STATIC-001, N2-1 / R2-1

## Verdict: APPROVED WITH NON-BLOCKING NOTES

All four round 2 findings (R2-1 to R2-4) and Iniya's GAP-1 are fixed. I checked each fix against the diff and by running the tests. Round 1 and round 2 found nothing else that is still open. The speed-up is acceptable under the "no weakening" rule only because the parity CI job in PR 3 will exist and will be checked. Note 1 below is a condition of this approval being meaningful.

## What I ran (all at 50e830b, Linux)

| Run | Default | `IYAL_GATE_TEST_PARITY=1` | `IYAL_GATE_TEST_FULL_PATH=1` |
|---|---|---|---|
| test_neg_xcode_round12 | 53 tests OK (4.8 s) | 53 OK (8.3 s), `gate-parity: 7 fast answers compared, 0 mismatches` | 53 OK (4.8 s) |
| test_neg_static workflow test (`TestWorkflowRules.test_each_bad_workflow_is_flagged_and_good_variant_is_not`) | OK (2.6 s) | OK (11.7 s), `gate-parity: 20 ... 0 mismatches` | OK (11.6 s) |
| test_neg_xcode_round4 + test_neg_xcode_packages | not run | 55 OK (127 s), `gate-parity: 187 fast answers compared, 0 mismatches` | not run |

- **My parity script** (/tmp/claude-0/s/254805954062/scratchpad/parity.py) on test_neg_xcode_inputs, test_neg_xcode_round5, test_neg_xcode_approvals and test_neg_xcode: all tests OK, **309 fast answers compared with the real `quality-gate static --base`, 0 mismatches**.
- **Across all three rounds:** about 800 fast answers compared, by my script and by the built-in switch, with no mismatch.
- **xcconfig probes** (/tmp/claude-0/s/254805954062/scratchpad/probe.py): NBSP in a condition gives S-XC-000. NBSP around or after `#include` gives S-XC-000 with the new message "directive line cannot be parsed: ...".
- **Not run by me:** the whole 868-test suite in parity or full-path mode on this exact tree (see Note 2).

## Round 2 findings, status

- **R2-1 (Major): resolved.**
  - `run_static_xcode_fast(base, force=False)` (Tests/Gate/gate_harness.py), with `if full_path_only() and not force`.
  - The parity tests in test_neg_xcode_round12.py call it with `force=True`.
  - round12 is now green with `IYAL_GATE_TEST_FULL_PATH=1`, and no `skipTest` is used.
- **R2-2 (Major): resolved in the code and the plan.**
  - The plan (implementation/audit/GATE-OD-003-PLAN.md, "Round 3") gives the exact direct command: `IYAL_GATE_TEST_PARITY=1 python3 -B -m unittest discover -s Tests/Gate`.
  - The plan says why the job must not go through `quality-gate selftest|commit|pr`: SCRUB_ENV_PREFIXES removes the switch.
  - The plan tells the job to check `grep -E 'gate-parity: [1-9][0-9]* '`.
  - The `atexit` evidence line prints as described. I saw it in every parity run.
  - The gate's scrub rule is not changed, which is correct.
  - One part is still open: the TEAM_BOARD entry I asked for (Note 1).
- **R2-3 (Minor): resolved.** `assert_parity` now raises `AssertionError` explicitly and names what differed.
- **R2-4 (Minor): resolved.** `scan_xcconfig` gives a separate S-XC-000 message when a directive cannot be parsed. Tested by `TestDirectiveWhiteSpace.test_an_unparsable_directive_says_so`.
- **Iniya GAP-1: resolved.** `test_assert_parity_raises_when_the_fast_and_full_results_differ` covers four kinds of difference: exit code, S-XC set, stderr lines and a V-GATE code. Each one must raise. Afterwards it restores `PARITY`, so these deliberate mismatches do not pollute the evidence line.
- **spec/tests.toml:** the GATE-NEG-XCODE-014 `cases` list only grows, by the 2 new names. Nothing was removed.

## Non-blocking notes

1. **The parity CI job is not tracked on the board yet.** `project/TEAM_BOARD.md` has no entry for the PR 3 parity job on this branch. That entry was part (c) of my R2-2 fix.
   - The parity job is now what keeps the 200 or so Xcode cases tied to the whole-gate exit code. Until it exists and runs on PRs that touch `tooling/spec/**` or `Tests/Gate/**`, that proof depends on manual runs.
   - Arul, as lead, should add a board item at integration: owner Aravind, the exact command, the grep check, and "required before the gate is considered fully gated for M1".
   - I will check for this item when I review PR 3.
2. **The 868-test tree has only had the default run.** Before merge, run the whole suite once on 50e830b with `IYAL_GATE_TEST_PARITY=1` and once with `IYAL_GATE_TEST_FULL_PATH=1`, and record the counts and the evidence line in the plan. Karthik's three-mode runs were on 867 tests, and my runs above cover only subsets.
3. **Workflow counter wording.** In parity mode the workflow test adds 1 to `PARITY["compared"]` for each full-gate run (test_neg_static.py, around line 283). But nothing is compared there: each path asserts the code on its own. This is harmless. A separate counter, or a comment, would keep the "N fast answers compared" line literally true.
4. **The evidence line does not fail on its own.** If N is 0, the process still prints the line and exits 0. The plan puts the "N above 0" check on the CI job, which is acceptable. Make sure PR 3 really includes the grep.
5. **Cosmetic.** In the `result(code, rc, codes, stderr)` helper inside the GAP-1 test, the first parameter is not used.

## Files

- /home/user/iyal-karthik-od3/Tests/Gate/gate_harness.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round12.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_static.py
- /home/user/iyal-karthik-od3/tooling/spec/xcode_checks.py
- /home/user/iyal-karthik-od3/implementation/audit/GATE-OD-003-PLAN.md
- /home/user/iyal-karthik-od3/spec/tests.toml
- /home/user/iyal-karthik-od3/project/TEAM_BOARD.md (Note 1)
- /tmp/claude-0/s/254805954062/scratchpad/parity.py and /tmp/claude-0/s/254805954062/scratchpad/probe.py (scratch only)
