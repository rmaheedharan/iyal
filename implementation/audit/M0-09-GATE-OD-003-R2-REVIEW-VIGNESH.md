# M0-09 GATE-OD-003 round 2 re-review (Vignesh)

_Recorded by Arul (team lead) word for word from Vignesh's report; his reviewer tools are read-only._

Reviewer: Vignesh (independent, read-only)
Change: m0/gate-od-003, commit 1a2334c (1a2334c0d0fa1bed8f43ea12f54455468929198c) on top of a4f7802, worktree /home/user/iyal-karthik-od3
Diff reviewed: `git diff a4f7802..1a2334c`
IDs: ENG-BOOT-007, GATE-NEG-XCODE-014, GATE-NEG-STATIC-001, N2-1 / R2-1

## Verdict: CHANGES REQUIRED

Minors 3, 4 and 5 are fixed and checked. The xcconfig rules are now right. Major 1 is mostly fixed: the parity switch works and gives the same results as the full gate. But two small problems remain in the switches:

- **R2-1:** turning on `IYAL_GATE_TEST_FULL_PATH=1` makes the suite fail.
- **R2-2:** the named CI job could turn parity off without anyone noticing.

Both fixes are a few lines each.

## What I ran (all at 1a2334c, Linux)

- **round12, default mode:** 51 tests OK, 6.3 s.
- **round12 with `IYAL_GATE_TEST_PARITY=1`:** OK.
- **round12 with `IYAL_GATE_TEST_FULL_PATH=1`:** FAILED, 7 failures (see R2-1).
- **The workflow test with `IYAL_GATE_TEST_FULL_PATH=1`:** OK. That is `test_neg_static.TestWorkflowRules.test_each_bad_workflow_is_flagged_and_good_variant_is_not`.
- **My parity script** (/tmp/claude-0/s/254805954062/scratchpad/parity.py):
  - Test files: test_neg_xcode_inputs, test_neg_xcode_round5, test_neg_xcode_approvals and test_neg_xcode. 185 tests OK.
  - **309 fast answers compared with the real `quality-gate static --base` subprocess, 0 mismatches.**
  - Compared on each answer: exit code, the S-XC set, the S-XC and indented stderr lines, and no V-GATE-* code.
- **xcconfig probes** (/tmp/claude-0/s/254805954062/scratchpad/probe.py). Each of these now gives S-XC-000:
  - NBSP at the start or end of a condition
  - NBSP in a condition on a flag key
  - NBSP between `#include` and the quote
  - NBSP after the closing quote

  Space and tab still parse. U+2028 and U+0085 stay S-XC-000.
- **Real project:** I did not re-run the hash. There is still no xcconfig in Tests/Gate/data/real-project, and `_XCC_SETTING`, `_XCC_INCLUDE` and `_xcc_directive_key` are used only on xcconfig text. So the 17 findings cannot change, which matches the reported hash `1c3463bb88e0...f298c`.

## Round 1 findings, status

### Major 1: the full path is no longer proven. Mostly resolved; two follow-ups below (R2-1, R2-2).
- What I checked:
  - `assert_parity` (gate_harness.py, after `run_static_xcode_fast`) compares the exit code, the S-XC set, the S-XC, approval and "approved by" lines, and that there is no V-GATE-* code.
  - The parity call sits outside the try/except, so a mismatch cannot be swallowed and turned into a fallback.
  - The workflow shortcut follows both switches.
  - The ESC log test (test_neg_xcode_round5.py:404-410) is back on the full gate.
  - A partly approved parity case was added.
- The plan now states the trade-off honestly and names a CI job. That job does not exist yet: it is planned for PR 3 (Aravind). Until it exists, the default run still does not prove the whole-gate exit code for these cases. The plan says this too.

### Minor 2: workflow test. Resolved.
In full-path and parity modes, cases 1 and up go through `sb.run(["static"])` with `assertBlock(p, 11, code)`.

### Minor 3: spaces inside conditions. Resolved.
The condition part is now `(?:[^\]\s]|[ \t])*` (xcode_checks.py:1762). It is tested by `TestConditionWhiteSpace`. The limit for other characters inside a condition is recorded in the plan.

### Minor 4: directive lines. Resolved.
- `_XCC_INCLUDE` now accepts only space and tab, and nothing may follow the closing quote (xcode_checks.py:1765).
- `_xcc_directive_key` collapses only space and tab outside the quotes, and keeps the quoted name as written (xcode_checks.py:1798-1804).
- The tests cover the full `scan()` redirect case.

### Minor 5: harness hygiene. Resolved.
`sys.path` is restored in the `finally` block, `Exception` is caught instead of `BaseException`, `gate.__file__` must be under GATE_ROOT, and the docstring says the function is single-thread only.

## New findings

### R2-1 (Major): `IYAL_GATE_TEST_FULL_PATH=1` makes the suite fail, so the switch cannot be used

- **Files:**
  - Tests/Gate/gate_harness.py, the start of `run_static_xcode_fast` (`if full_path_only(): return None`)
  - Tests/Gate/test_neg_xcode_round12.py, `TestFastPathMatchesFullGate.test_blocked_results_are_the_same_as_the_full_gate` and `test_a_partly_approved_change_gives_the_same_result`
- **Evidence:** `IYAL_GATE_TEST_FULL_PATH=1 python3 -B -m unittest test_neg_xcode_round12` gives `FAILED (failures=7)`: all 6 subtests of the blocked-cases test, plus the partly approved test. Both tests call `sb.run_static_xcode_fast(base)` directly and assert that the result is not None, but the switch makes it return None.
- **Impact:** Round 2 offers this switch as one of the two ways to keep the full path proven. Any CI job or developer who turns it on gets a red suite. The reported "866 OK" runs used only default and parity mode.
- **Fix:** Let the parity tests reach the fast check whatever the switch says. For example, pass a `force=True` argument, or split the in-process check into an inner function that the switch does not affect. Do not use `skipTest`: a skipped required case counts as a non-pass in the gate. Add a test, or a line of evidence in the plan, showing the whole suite is green with `IYAL_GATE_TEST_FULL_PATH=1`.

### R2-2 (Major): the parity switch is silently removed when the self-tests run through the gate

- **Files:**
  - tooling/spec/gate.py:147, `SCRUB_ENV_PREFIXES = ("GIT_", "IYAL_GATE")`
  - tooling/spec/gate.py:150-155 and 957-958 (`scrubbed_env` and `_python_env`)
  - implementation/audit/GATE-OD-003-PLAN.md, round 2 section ("the Gate self-test job ... with `IYAL_GATE_TEST_PARITY=1`")
- **Evidence:** `stage_selftest`, used by `quality-gate selftest`, `commit` and `pr`, starts Tests/Gate with `_python_env`. That function drops every variable whose name starts with `IYAL_GATE`, and both new switch names start with it. So a CI job that sets `IYAL_GATE_TEST_PARITY=1` and runs `./scripts/quality-gate pr` or `selftest` runs in default mode. It passes, and nothing shows that parity was off.
- **Impact:** The protection for Major 1 could be switched off by the most natural way to write the PR 3 job.
- **Fix:**
  - (a) In the plan, give the exact command the CI job must run, for example `IYAL_GATE_TEST_PARITY=1 python3 -B -m unittest discover -s Tests/Gate` called directly, not through `quality-gate`. Say why.
  - (b) Make parity leave visible evidence. For example, print one line at the end such as `gate-parity: N fast answers compared, 0 mismatches`, so the job log proves it ran and N > 0.
  - (c) Record the PR 3 dependency on project/TEAM_BOARD.md, with owner Aravind and the exact command, so the gap does not depend on someone remembering this plan.
  - Do not change the gate's scrubbing rule to let the switch through: that would be a gate behaviour change.

### R2-3 (Minor): `assert_parity` uses bare `assert` statements

- **File:** Tests/Gate/gate_harness.py, `assert_parity`.
- **Evidence:** Under `python -O` (or `PYTHONOPTIMIZE`), bare `assert` statements are removed, so parity mode would compare nothing and still pass.
- **Fix:** Raise `AssertionError` explicitly, or use `if ...: raise AssertionError(msg)`.

### R2-4 (Minor): wrong message for a directive with a white-space error

- **File:** tooling/spec/xcode_checks.py, `scan_xcconfig`, in the directive branch.
- **Evidence:** `#include<NBSP>"a.xcconfig"` and `#include "a.xcconfig"<NBSP>` both report "xcconfig include cannot be resolved inside the repository (fail closed)". Blocking is correct. The message sends the user to look for a path problem, but the real problem is the white space.
- **Fix (optional, wording only):** A separate message such as "directive line cannot be parsed (only space and tab are allowed; nothing may follow the quoted name)".

## Files

- /home/user/iyal-karthik-od3/Tests/Gate/gate_harness.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round12.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_static.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round5.py
- /home/user/iyal-karthik-od3/tooling/spec/xcode_checks.py
- /home/user/iyal-karthik-od3/tooling/spec/gate.py (lines 147-155 and 957-958, unchanged, relevant to R2-2)
- /home/user/iyal-karthik-od3/implementation/audit/GATE-OD-003-PLAN.md
- /tmp/claude-0/s/254805954062/scratchpad/parity.py and /tmp/claude-0/s/254805954062/scratchpad/probe.py (scratch only)

## What round 3 needs

1. Fix R2-1 and show evidence that the whole suite passes with `IYAL_GATE_TEST_FULL_PATH=1`.
2. Fix R2-2: the exact direct command in the plan, a parity count line in the output, and the PR 3 dependency on TEAM_BOARD.
3. Fix R2-3.
4. R2-4 is optional.

I will re-run round12 in all three modes, the workflow test, and the parity script on the new SHA.
