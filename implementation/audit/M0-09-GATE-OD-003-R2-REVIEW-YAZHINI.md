# M0-09 GATE-OD-003 round 2 review (Yazhini, security and reliability)

_Recorded by Arul (team lead) word for word from Yazhini's report; her tools are read-only._

Commit reviewed: 1a2334c on a4f7802 (branch m0/gate-od-003), worktree /home/user/iyal-karthik-od3
Verdict: **APPROVED WITH NON-BLOCKING NOTES**

## What I checked and how
- Read the full diff `git diff a4f7802..1a2334c`: tooling/spec/xcode_checks.py, Tests/Gate/gate_harness.py, test_neg_static.py, test_neg_xcode_round12.py, test_neg_xcode_round5.py, spec/tests.toml and the plan.
- Ran these tests:
  - `test_neg_xcode_round12` in the default mode: 51 tests, OK.
  - `test_neg_xcode_round12` with `IYAL_GATE_TEST_PARITY=1`: 51 tests, OK, no mismatch.
  - `test_neg_xcode_round5.TestEscapingAndToml`: 4 tests, OK.
- Called the xcconfig scan directly on extra directive and condition forms, beyond the new tests.
- Checked which public branches still have the old parser.
- I changed no files. `git status` is clean. My only write was a `git fetch` to refresh the remote refs.

## Previous finding F1 (directive white space): fixed
- `_XCC_INCLUDE` now accepts only space and tab, and nothing may follow the closing quote. A directive that does not match gives S-XC-000. A wrong-case `#INCLUDE`, a second quoted part, trailing text, a Unicode space before the `#` or after `include`, and a `//` inside the quoted name all give S-XC-000.
- `_xcc_directive_key` merges only runs of space and tab outside the quotes. The quoted file name is kept exactly as written, so any change to the name is a directive change (S-XC-003). Changing `#include` to `#include?` is also S-XC-003. Extra spaces or tabs outside the quotes are correctly treated as no change.
- The full `scan()` case from my private note now gives a finding on the including file. TestDirectiveWhiteSpace covers every pair from the note.

## Conditions: fixed
- A condition `[...]` may now hold only space and tab as white space. NBSP and U+3000 inside a condition give S-XC-000 (TestConditionWhiteSpace).
- `_xcc_sequence` now removes only space and tab from the condition key.
- Other invisible characters that are not white space (for example U+200B) are still accepted inside a condition. This is a documented limit, and it is safe: the gate applies a setting whatever its condition says, so a watched setting is still flagged. Log output passes through `_printable`, which escapes such characters.

## Harness notes from round 1
- N3 done: `except Exception`, so Ctrl-C is no longer caught.
- N5 done: if `gate.__file__` is not under GATE_ROOT, the fast path returns None and the full gate runs (fail-safe). `sys.path` is restored.
- N6 done: the helper is documented as single-thread only.
- N1 done: `test_a_partly_approved_change_gives_the_same_result` checks that the fast and full paths give the same exit code, the same S-XC code set and the same stderr lines. It also checks that the approved S-XC-004 is gone and the unapproved S-XC-001 remains.
- N2 done: the round 5 ESC log test runs the real gate again.
- The new switches cannot weaken the gate. `IYAL_GATE_TEST_FULL_PATH=1` sends every case to the full gate. `IYAL_GATE_TEST_PARITY=1` adds full-gate runs and comparisons. The test process reads both, and the harness removes all `IYAL_GATE*` variables before starting the gate, so the gate never sees them.
- The workflow test logic is right in all three modes (default, PARITY, FULL_PATH).

## Public-repo check
- No secrets, host names or personal data in the diff or the plan.
- Two round12 tests describe the F1 technique as regression tests: `test_the_full_scan_of_a_redirected_include_is_a_finding` and `test_another_space_character_inside_the_quotes_is_another_file`. They fail on the old code and pass on the fixed code, which is normal for a regression test. The plan names the fix only in general terms. Read the PRIVATE TEXT section about timing.

## Non-blocking notes
- P1: `Sandbox.assert_parity` uses plain `assert` statements, which Python removes when run with `-O`. Parity mode would then silently check nothing. Raise `AssertionError` explicitly, or pass the TestCase in and use `self.fail`. The canonical command (`python3 -B`) is not affected today.
- P2: by default, about 200 blocked Xcode cases and workflow cases 1 and up no longer prove that the whole `quality-gate static` exits 11. The plan says this honestly. That proof now depends on a CI job running `IYAL_GATE_TEST_PARITY=1`, and the job does not exist yet. Record it on project/TEAM_BOARD.md as an open gate dependency with an owner (Aravind). Until the job exists, run the suite once with `IYAL_GATE_TEST_PARITY=1` before merging any change under `tooling/spec/**` or `Tests/Gate/**`, and record the result. The plan reports one such run: 866 tests OK in 693 s.
- P3: a condition may still hold zero-width or other invisible characters that are not white space (see above). This is a known limit and safe, because conditions are not evaluated. No action is needed unless the gate ever starts evaluating conditions.

## Summary for the developer and Arul
F1 and the condition gap are fixed, with tests. The round 1 harness notes are done, and parity mode passes on round12. Approved with non-blocking notes P1 to P3. There is one timing point about the public branch, in the private text below.

Relevant files:
- /home/user/iyal-karthik-od3/tooling/spec/xcode_checks.py (`_XCC_SETTING`, `_XCC_INCLUDE`, `_xcc_directive_key`, `_xcc_sequence`, about lines 1760-1820)
- /home/user/iyal-karthik-od3/Tests/Gate/gate_harness.py (`full_path_only`, `parity`, `run_static_xcode_fast`, `assert_parity`)
- /home/user/iyal-karthik-od3/Tests/Gate/test_neg_xcode_round12.py (TestDirectiveWhiteSpace, TestConditionWhiteSpace, TestFastPathMatchesFullGate)
- /home/user/iyal-karthik-od3/implementation/audit/GATE-OD-003-PLAN.md

## Private note

Yazhini GATE-OD-003 round 2: one private note on disclosure timing, stored in the security repo next to GATE-OD-003-F1-PRIVATE-YAZHINI.md.
