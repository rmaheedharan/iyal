# M0-09 GATE-OD-003 acceptance check (Iniya)

Verdict: **ACCEPT**

Commit under test: a4f7802 (m0/gate-od-003, Karthik) on base ac03915. Host: Linux 6.18, python3, shared host (other agents ran jobs at the same time, so times are indicative). Scratch worktrees only; nothing in /home/user/iyal-karthik-od3 was touched. Skipped or quarantined tests: none.

## 1. Full canonical suite (`python3 -B -m unittest discover -s Tests/Gate`)
| commit | tests | result | time |
|---|---|---|---|
| a4f7802 | 856 | OK | 371 s |
| ac03915 | 849 | OK | 654 s |
(Karthik reported 856 OK, 411 s. Confirmed count and result. Run one after the other, same host load.) Speed-up about 1.8x.

## 2. Parity sweep
In a scratch copy of a4f7802, `XcodeCase.change` was changed to ALWAYS run the real gate as well, and to assert the same exit code, the same S-XC code set and the same S-XC stderr lines as the fast path, then return the full gate result. Ran `test_neg_xcode*.py` (503 tests).
Result: 503 tests OK in 485 s, zero parity assertion failures. The fast path produced a result in 586 calls (all matched the real gate); 89 calls returned None (clean, real gate used). Every blocked case in the suite therefore gets the same answer from the fast path as from the full gate.

## 3. Mutations (scratch copy, reverted after)
- (a) Fast path returns "blocked" even when the check passes: FAIL as required. `TestFastPathMatchesFullGate.test_a_clean_change_is_not_answered_in_process` failed, and 19+ clean/ALLOW tests in test_neg_xcode, _approvals and _packages failed (e.g. test_unchanged_existing_script_phase_is_not_flagged, test_plain_manifest_edits_pass, TestOwnerException approval tests).
- (b) Hardened-runtime rule disabled (`v != "YES" and False`): 12 tests failed via the fast path (TestSXC003HardenedRuntime x3, test_neg_xcode_approvals x9).
- (c) N2-1 regex reverted to the ac03915 `_XCC_SETTING`: `TestUnicodeSpaceOutsideValue` failed (37 sub-failures in 3 of its 5 tests).
All three mutations were detected.

## 4. Case lists and real-project findings
- `spec/tests.toml`: only change is GATE-NEG-XCODE-014 `cases`, 7 names added, 0 removed (checked by parsing both versions).
- Test inventory (discovered test ids): 849 on ac03915, 856 on a4f7802; the diff is exactly the 7 new tests, none removed or renamed.
- 17 XC-REAL-001 findings: `xc.scan` on Tests/Gate/data/real-project gives 17 findings on both commits, with an identical SHA-256 of the full serialized findings (181caf3f6527c0f9f24bb319890f57f2bd39568dde83cfdc403795865cea4ee4). No file under Tests/Gate/data changed.

## Observations (not blockers)
- `test_neg_static` workflow cases 1..n now call `workflow_lint` directly instead of a full gate run. I did not mutate-test this one; case 0 and the good variants still use the full gate. Low risk, but it is a real reduction of end-to-end coverage for those cases.
- The fast path runs in-process; it swaps os.environ and cwd and restores them. No leak seen in the suite.
