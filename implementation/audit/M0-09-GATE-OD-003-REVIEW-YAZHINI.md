# M0-09 GATE-OD-003 review (Yazhini, security and reliability)

_Recorded by Arul (team lead) from Yazhini's report; her tools are read-only. F1 detail moved to the private repo (DOC-SEC-001)._

Commit reviewed: a4f7802 on ac03915 (branch m0/gate-od-003), worktree /home/user/iyal-karthik-od3
Plan: implementation/audit/GATE-OD-003-PLAN.md
Verdict: **CHANGES REQUIRED** (one finding, F1, in the R2-1 area. The speed-up part (A) is acceptable, with non-blocking notes.)

## What I checked and how
- Read the full diff: Tests/Gate/gate_harness.py, test_neg_xcode.py, test_neg_static.py, test_neg_xcode_round12.py, tooling/spec/xcode_checks.py and spec/tests.toml.
- Followed how `static --base` reaches `Run.xcode_check` in tooling/spec/gate.py (`main`, `stage_static`, `_accepted_decisions`, `finding`, exit code logic).
- Ran `python3 -B -m unittest test_neg_xcode_round12`: 41 tests, OK, 4.6 s.
- Ran my own probe from the scratchpad (outside the repo). It set GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE to the real worktree, then called `run_static_xcode_fast`. It also made `xcode_check` raise an exception.
- Called `xcode_checks.scan_xcconfig` and `xcode_checks.scan` directly with edge-case xcconfig text.
- I changed no files. `git status` in the worktree is clean.

## (1) Isolation and fail-open risk in the in-process path: acceptable
- Environment: `os.environ` is replaced by the harness `scrubbed_env` (no GIT_*, no IYAL_GATE*), with HOME, XDG_CACHE_HOME, GIT_CONFIG_GLOBAL/SYSTEM=/dev/null and FORCE_PROFILE set. It is restored in `finally`. The gate's `Git.run` passes no `env=`, so git inherits the swapped environment. My probe confirmed this. With hook-style GIT_* variables pointing at the real repo, the fast path gave S-XC-003 for the sandbox, the variables were restored afterwards, and the real repo's HEAD and `git status --porcelain --ignored` did not change.
- Data: `xcode_check` reads only from `self.repo` / `self.root`, which is the sandbox (catalog, decisions, DECISION_LOG and git objects). gate.py has no `__file__`-relative data path (`HERE` is only used for sys.path). No test changes the sandbox copy of `tooling/`. So the fast path and the sandbox copy of the gate run the same code on the same data.
- Direction of error: in `static` mode the only stage is `stage_static`. When `xcode_check` fails, `fail_stage(11)` always runs, so the full gate can never ALLOW what the fast path BLOCKS. `accepted` is not set in static mode, so both paths compute approvals the same way inside `xcode_check`. The fast path cannot make a "must block" test pass when the full gate would allow.
- The remaining gap is coverage, not a defect. A blocked fast result contains only Xcode output. So, for these blocked cases, Xcode tests no longer check the other static steps (secret scan, workflow lint, syntax, hygiene V-GATE-005, report writing). A crash there (full gate exit 16) would now go unseen by Xcode tests. Both results still BLOCK. See N1 and N2.

## (2) Exceptions in the fast path cannot hide a gate crash: acceptable
- Any exception gives `None`, and `change()` then runs the real gate. My probe confirmed that a `1/0` inside `xcode_check` gives `None`. The real gate then reports V-GATE-009 / exit 16, so a test that expects 11 fails visibly. A crash cannot become a pass.
- A fast result that lacks a field a test reads (for example `p.report["results"]`) raises KeyError, which is visible.
- Small point (non-blocking, N3): `except BaseException` also catches KeyboardInterrupt and SystemExit and then runs a full gate. `except Exception` is enough.

## (3) Parity coverage: enough for now, two gaps worth adding (non-blocking)
TestFastPathMatchesFullGate covers S-XC-000, S-XC-001 (project file, response file, xcconfig flag), S-XC-003 (hardened runtime) and S-XC-004 (sandbox off). It compares exit code, the S-XC code set, and the S-XC and "approval line" stderr lines. It also proves that a clean change uses the real gate. The approval logic is the same code in both paths, so I accept this. Suggested additions:
- N1: one parity case with a **partly approved** change (one finding approved through spec/approvals.toml and an accepted decision at the base, one not). This proves the "approved by owner approval" evidence and the single-use and base rules match end to end.
- N2: `TestEscapingAndToml.test_control_characters_in_a_value_do_not_reach_the_log` (round 5) is the only end-to-end terminal-escape test, and it now runs in-process. Keep it on the full gate (call `sb.run([...])`), or add an ESC case to the parity test.

## (4) R2-1 fix: correct for setting lines, incomplete for directive lines

Correct:
- `_XCC_SETTING` now accepts only `[ \t]` before the key, between the key and the conditions, between conditions and around `=`. The look-ahead refuses a Unicode space after `=`. I checked: NBSP, U+3000, U+2003, U+1680, U+202F and U+205F in each position outside a value all give S-XC-000.
- A leading NBSP before `#include` gives S-XC-000 (`lstrip(" \t")` no longer reaches `#`).
- U+2028, U+2029 and U+0085 are already refused by `_LINE_ODD`, so `splitlines()` cannot split a line differently from Xcode.
- A zero-width space (not matched by `\s`) after `=` stays in the value and is flagged (S-XC-001 for SDKROOT).
- Inside a condition, `[^\]]*` still accepts any character, including NBSP (`SDKROOT[sdk=macosx<NBSP>*]`). This is safe because the gate applies the setting whatever the condition says (`ENABLE_HARDENED_RUNTIME[sdk=macosx<NBSP>*] = NO` still gives S-XC-003). But the plan text says "in and between conditions" uses `[ \t]`, and that is not accurate (N4).

### F1 (Medium, fail-open of the S-XC-003 directive rule): `#include` directive lines are normalised differently from Xcode
- Where: `tooling/spec/xcode_checks.py`, `_xcc_sequence` (about line 1804) and `_XCC_INCLUDE` (line 1763). Older than this commit, but in the same function and the same white space rule as R2-1.
- Details, evidence and reproduction: private note GATE-OD-003-F1 in rmaheedharan/iyal-security `m0/security-notes` (`m0/M0-09/GATE-OD-003-F1-PRIVATE-YAZHINI.md`). Recorded privately by Arul under DOC-SEC-001, because the evidence is a working bypass.
- Required fix (summary): `_XCC_INCLUDE` uses `[ \t]` only, and a directive line that does not match it exactly is S-XC-000; `_xcc_sequence` must not change the quoted file name; add negative tests (neutral names, no recipe in comments); re-check the 17 real-project findings hash.

## (5) Public-repo safety of the plan: no problem found
GATE-OD-003-PLAN.md has only test names, timings, a shortened digest of test findings and gate internals that are already public. It has no host names, user data, secrets or private detail. I have **no private text** for this round, so no private pointer is needed.

## Other non-blocking notes
- N3: catch `Exception`, not `BaseException`, in `run_static_xcode_fast`.
- N4: fix the plan sentence about conditions (inside `[...]` any character except `]` is accepted, which is safe because the gate does not evaluate conditions).
- N5: `import gate` uses `sys.modules`. round7 already imports `gate` from `REPO/tooling/spec`. If IYAL_GATE points to a different gate, the fast path may run the REPO copy while the sandbox runs the GATE_ROOT copy. Low risk. Load by GATE_ROOT path, or assert `gate_mod.__file__` is under GATE_ROOT.
- N6: swapping `os.environ` is only safe while tests run in one thread, which is how they run today. Note this next to the helper.
- N7 (test_neg_static): bad workflow variants 1..n now check only that `workflow_lint` reports the code. That a lint finding gives exit 11 is still covered by case 0 and `test_commit_mode_lints_staged_workflow_not_working_copy`. Acceptable.

## Summary for the developer and Arul
- Part A (speed-up): no isolation leak and no fail-open. Fallback on errors is safe. Parity is adequate; add N1 and N2 when convenient.
- Part B (R2-1): setting lines are fixed. Directive lines are not: F1 lets an `#include` be redirected or made unreadable with no S-XC-003 or S-XC-000. Fix F1 with tests before R2-1 is marked closed. I will verify from the updated diff.

Relevant files:
- /home/user/iyal-karthik-od3/tooling/spec/xcode_checks.py (lines about 1763, 1797-1808, 1853-1866)
- /home/user/iyal-karthik-od3/Tests/Gate/gate_harness.py (`run_static_xcode_fast`, about lines 207-248)
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode.py (`XcodeCase.change`)
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round12.py (`TestUnicodeSpaceOutsideValue`, `TestFastPathMatchesFullGate`)
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round5.py (line 403, the ESC test)
- /home/user/iyal-karthik-od3/implementation/audit/GATE-OD-003-PLAN.md
