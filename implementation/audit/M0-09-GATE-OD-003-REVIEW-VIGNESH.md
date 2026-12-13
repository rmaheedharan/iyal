# M0-09 GATE-OD-003 review (Vignesh)

_Recorded by Arul (team lead) word for word from Vignesh's report; his reviewer tools are read-only._

Reviewer: Vignesh (independent, read-only)
Change: m0/gate-od-003, commit a4f7802 on ac03915 (worktree /home/user/iyal-karthik-od3)
Plan: implementation/audit/GATE-OD-003-PLAN.md
Requirement / acceptance IDs: ENG-BOOT-007, GATE-NEG-XCODE-014 (spec/tests.toml), GATE-NEG-STATIC-001, N2-1 / R2-1

## Verdict: CHANGES REQUIRED

There is one Major finding, and it is small to fix. The fast path is safe in the direction that matters most. In static mode it cannot turn a full-gate ALLOW into a reported BLOCK, and it cannot hide a full-gate BLOCK. But the about 200 Xcode tests no longer prove what they used to prove: that the *whole* `quality-gate static` exits 11 on each hostile input. No CI job runs the full path for these cases any more. Under the "never weaken tests" rule this needs a cheap way back to the full path, run in CI. N2-1 is correct for what it claims, with two Minor gaps.

## What I checked

1. **Read the diff and the gate flow.** I read the full diff, then traced `main()`, `Run.stage_static` and `Run.xcode_check` (tooling/spec/gate.py lines 732-932 and 1403-1512), `write_report`, and the harness `Sandbox.run` and `run_static_xcode_fast`.
2. **Ran the new tests.** `python3 -B -m unittest test_neg_xcode_round12`: 41 tests, OK, 4.6 s.
3. **Ran my own parity check.** This was a scratch script, with no repo change. It wraps `Sandbox.run_static_xcode_fast`. Every time the fast path answered, it also ran the real `quality-gate static --base` subprocess and compared four things: exit code 11, the S-XC code set, the S-XC and indented stderr lines, and no V-GATE-* code.
   - test_neg_xcode_inputs + test_neg_xcode_round5: 114 tests OK, **274 fast results compared, 0 mismatches**.
   - test_neg_xcode_approvals + test_neg_xcode_packages + test_neg_xcode: 83 tests OK, **67 fast results compared, 0 mismatches**.
   - Script: /tmp/claude-0/s/254805954062/scratchpad/parity.py
4. **Probed the xcconfig scanner directly.** Script: /tmp/claude-0/s/254805954062/scratchpad/probe.py

## Answers to the key questions

**(1) Can a test pass while the full gate would not block?** No.
- In static mode, `xcode_check` returning True sets `bad`, and `stage_static` then calls `fail_stage(EXIT["static"])` (gate.py:885 and 931-932).
- The only other way out is an exception in a later sub-stage. That becomes V-GATE-009 with exit 16.
- `write_report` can only return `exit_code`, 16 or 17 (gate.py:1350-1360).
- So whenever the fast path says "blocked", the full gate also blocks, with a non-zero exit.
- Static mode does not run `stage_spec`, so no baseline or known-gap step can clear or override an S-XC finding in either path.
- The full path does **not** guarantee exit **11**, though. The fast path hard-codes 11. The full gate can give 16 or 17 for the same input. See the Major finding.

**(2) Approvals and known gaps.**
- Both paths use the same code. In static mode `self.accepted` is never set, so `xcode_check` computes `_accepted_decisions(cat, base_cat, base_ref)` itself in both paths.
- Both read `catalog.load_catalog(self.root)` with `root == repo`.
- `xcode_check` does not read `self.env`, so the reduced `{"profile", "ci"}` env dict is harmless.
- If approvals clear every finding, `failed` is False, the fast path returns None, and the full gate gives the ALLOW. If approvals clear only some findings, the remaining failures are computed by the same function. My parity run over test_neg_xcode_approvals found no mismatch.
- Known gaps (spec/baseline.toml) only apply in `stage_spec`, which static mode does not run. Same in both paths.

**(3) Swapping os.environ.** Safe for sequential unittest runs.
- `saved_env` and `saved_cwd` are taken before the swap. The `finally` block restores both on success, on exception, and on the early `return None`.
- Git is called with `-C repo` and inherits the scrubbed environment, so no GIT_* variable leaks.
- Module-level state: the only cache is `_VARS_RX`, a pure memo of compiled regexes. Nothing leaks between tests.
- Small issues are listed under Minor.

**(4) Are 6 parity cases enough?** Not as the only protection of the full path. The 6 cases plus my 341 compared results show the S-XC output is the same today. The real gap is something parity of S-XC lines cannot see: what the rest of the gate does with the hostile input. A switch to run everything through the full path is needed (see the Major finding).

**(5) N2-1.** It is correct for space and tab around the key, around `=`, between conditions, for indented directives and for blank-looking lines. The 17 real-project findings cannot change: `Tests/Gate/data/real-project` has no xcconfig, and `_XCC_SETTING` is used only by the xcconfig functions (xcode_checks.py lines 1806, 1816, 1827 and 1867). The round 7 count test still applies. There are two Minor gaps, below.

## Findings

### Major 1: About 200 Xcode cases no longer prove the whole static gate exits 11, and no full-path run is left anywhere

- **Files:**
  - Tests/Gate/test_neg_xcode.py:164-171 (`XcodeCase.change`)
  - Tests/Gate/gate_harness.py:207-248 (`run_static_xcode_fast`, which returns a fixed `returncode 11` at line 243)
  - Tests/Gate/test_neg_static.py:278-285 (the same pattern for workflows)
- **Acceptance:** GATE-NEG-XCODE-003/005/006/007 and related cases (each asserts `assertBlock(p, 11, code)` or `expect(..., exit_code=11)`), GATE-NEG-STATIC-001. Rule: no weakening of tests.
- **Evidence:** Before this change, each hostile Xcode input (NUL and control bytes, invalid UTF-8, binary plists, odd and surrogate file names, symlinks, gitlinks, deleted files) also ran through everything else the full gate does:
  - the secret scan of the working tree and of history, on the same bytes
  - workflow lint, tracked build outputs, `syntax_check`, `changed_paths`, `codeowners_coverage`
  - the V-GATE-005 hygiene check (gate changed `git status`)
  - `write_report` with JSON encoding and schema validation (exit 17)
  - the bash wrapper's exit-code mapping

  A regression in any of these on such input (a crash giving V-GATE-009 and exit 16, or a report or schema failure giving exit 17) used to fail these tests. Now it passes them, because the fast path never runs that code.

  Concrete divergence: a shallow sandbox. The full gate raises EnvMissing at gate.py:838-842 and exits 16, before `xcode_check` runs. The fast path calls `xcode_check` directly and returns 11. No test uses a shallow repo through `change()` today, but it shows the fast result is not the full-gate result by construction.

  The plan says (line 4) "No test case was removed, skipped or weakened". That is true of the assertion text. It is not true of what the assertions prove.
- **User impact:** A future gate regression that crashes or breaks report writing on a hostile project file would ship unnoticed. The gate would still block, but with a misleading code. In the worst case the report is lost, and the evidence trail in the quality report is what reviewers rely on.
- **Required fix (developer's choice; both keep the speed for routine runs):**
  - (a) Add a harness switch, for example `IYAL_GATE_TEST_FULL_PATH=1`. When set, `run_static_xcode_fast` returns None and the `_workflow_lint` shortcut uses `sb.run(["static"])`. Run the Gate suite with it in at least one CI job (scheduled, or on PRs that touch `tooling/spec/**`), and record that in the plan. Or:
  - (b) Add a parity mode, for example `IYAL_GATE_TEST_PARITY=1`. It runs both paths for every fast answer and asserts the same exit code, S-XC set, S-XC and approval lines, and no V-GATE-* code (what my scratch script did). Run it in CI the same way.
  - Also correct the plan's "not weakened" sentence to describe the trade-off honestly, and name the CI job that keeps the full path covered.

### Minor 2: The workflow test bad variants no longer check the exit code or the stderr line

- **File:** Tests/Gate/test_neg_static.py:278-285
- **Evidence:** Cases 1..n now assert only that the code appears in `static_checks.workflow_lint(repo)`. They no longer assert exit 11 or `code in p.stderr`. The mapping `bad |= bool(wf)` (gate.py:883) is simple, and case 0 plus `test_commit_mode_lints_staged_workflow_not_working_copy` still cover the full path. Like Major 1, this gives up the "whole gate" proof for each variant.
- **Fix:** Put it under the same full-path or parity switch as Major 1.

### Minor 3: The plan says Unicode spaces are refused "in" conditions, but the regex does not do this

- **Files:**
  - tooling/spec/xcode_checks.py:1762 (the condition part is `\[[^\]]*\]`)
  - implementation/audit/GATE-OD-003-PLAN.md:11 ("in and between conditions")
- **Evidence (probe):**
  - `SDKROOT[<NBSP>sdk=*] = macosx` gives no finding.
  - `SDKROOT[sdk=macosx*<NBSP>] = macosx` gives no finding.
  - `OTHER_LDFLAGS[sdk=*<NBSP>] = -f...` still gives S-XC-001, so flags are still caught.
- **Why it matters:** The contents of a condition are not checked at all, and this was already true before this change (even an ASCII space inside the brackets passes). The risk is low: watched and flag keys still get their code whatever the condition says. But the plan claims more than the code does. No test covers a space inside a condition.
- **Fix:** Either refuse any character other than the allowed condition grammar inside `[...]` and add the two probe lines as tests, or correct the plan to say "between conditions" and record the open condition contents as a known limit.

### Minor 4: Directive lines still treat Unicode spaces as white space

- **File:** tooling/spec/xcode_checks.py, at three places:
  - line 1763: `_XCC_INCLUDE` uses `\s*` and `\s+`
  - line 1804: `_xcc_sequence` uses `" ".join(part.split())`
  - line 1808: `re.sub(r"\s+", "", m.group(2))`
- **Evidence (probe):** `#include<NBSP>"a.xcconfig"` is accepted as an include of a.xcconfig (only the change finding S-XC-003, no S-XC-000). In `_xcc_sequence` it normalises to the same entry as `#include "a.xcconfig"`.
- **Why it matters:** This goes against the new rule "outside a value only space and tab are white space". Xcode may not read that line as an include. The direction is mostly fail-safe, because the gate scans a file Xcode may not include. But the rule is now applied unevenly, and a base-to-head swap between the NBSP form and the space form is not seen as a sequence change.
- **Fix:** Use `[ \t]` in `_XCC_INCLUDE` (any other space gives S-XC-000), and split on `[ \t]+` in `_xcc_sequence`. Add tests.

### Minor 5: Hygiene issues in `run_static_xcode_fast`

- **File:** Tests/Gate/gate_harness.py, three items:
  - **Line 220:** `sys.path.insert(0, tooling)` is never undone. Every later import in the test process sees GATE_ROOT/tooling/spec first. The round 5 `_import` helper pops its entry; this one does not. If `IYAL_GATE` points at a different tree than `REPO`, whichever of `_import("gate")` (REPO) and the fast path (GATE_ROOT) runs first decides which `gate` and `xcode_checks` modules every later caller gets. Meanwhile `sb.run` always runs the sandbox copy made from GATE_ROOT. Today, inside `stage_selftest`, REPO equals GATE_ROOT, so there is no live defect.
  - **Line 235:** `except BaseException` also swallows KeyboardInterrupt and SystemExit. Ctrl-C during a fast check silently falls back to a full gate run.
  - **Line 221:** `import gate` runs outside the swapped environment and outside the `try`. That is fine today (gate.py reads os.environ only inside functions), but it is fragile.
- **Fix:** Restore `sys.path` (or import once through a helper that pops it), catch `Exception` instead of `BaseException`, and optionally assert that the imported module's `__file__` is under GATE_ROOT.

## Optional improvements (non-blocking)

- Widen `TestFastPathMatchesFullGate` with:
  - a partly approved case (one finding approved, one not)
  - a state approval (S-XC-003 with a matching approval plus a second, unapproved finding)
  - a deleted watched file
  - a gitlink
  - a file name with control or non-UTF-8 bytes

  These are the areas where the in-process environment (cwd, env, surrogate decoding) is most likely to drift.
- Compare `fast.report["findings"]` with the full report's S-XC findings (message, ref, status), not only the stderr lines. Some tests (for example test_neg_xcode_round5.py:411) read `p.report["findings"]`.

## Files

- /home/user/iyal-karthik-od3/Tests/Gate/gate_harness.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_static.py
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round12.py
- /home/user/iyal-karthik-od3/tooling/spec/xcode_checks.py
- /home/user/iyal-karthik-od3/tooling/spec/gate.py
- /home/user/iyal-karthik-od3/implementation/audit/GATE-OD-003-PLAN.md
- /tmp/claude-0/s/254805954062/scratchpad/parity.py (fast vs full comparison, scratch only)
- /tmp/claude-0/s/254805954062/scratchpad/probe.py (xcconfig scanner probes, scratch only)

## What re-review needs

- The diff that adds the full-path or parity switch, and the CI job or workflow change that runs it.
- The plan correction.
- Fixes or recorded decisions for Minor 3 to 5.

I will re-run the parity script and round12 against the updated SHA.
