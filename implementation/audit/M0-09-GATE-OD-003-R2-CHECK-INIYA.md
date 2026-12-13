# M0-09 GATE-OD-003 round 2 acceptance check (Iniya)

Verdict: **ACCEPT** for the default (canonical) suite, with one defect to fix (FP-1, Low): `IYAL_GATE_TEST_FULL_PATH=1` is not fully green.

Commit under test: 1a2334c (m0/gate-od-003) on a4f7802. Host: Linux 6.18, python3, shared with other agents (times indicative). Scratch worktrees only; /home/user/iyal-karthik-od3 untouched. Skipped or quarantined tests: none.

## 1. Full suite, three modes (`python3 -B -m unittest discover -s Tests/Gate`)
| mode | tests | result | time |
|---|---|---|---|
| default | 866 | OK | 370 s |
| IYAL_GATE_TEST_PARITY=1 | 866 | OK | 681 s |
| IYAL_GATE_TEST_FULL_PATH=1 | 866 | FAILED (failures=7) | 656 s |
Default 866 OK matches Karthik. PARITY (every fast answer compared with the real gate: exit code, S-XC codes, S-XC/approval stderr lines, no V-GATE) is clean, so the fast path agreed with the full gate in every case of the whole suite.

FP-1 (Low, owner Karthik): under FULL_PATH the 7 failures are all in `TestFastPathMatchesFullGate` (6 subtests of test_blocked_results_are_the_same_as_the_full_gate and test_a_partly_approved_change_gives_the_same_result). They assert `assertIsNotNone(run_static_xcode_fast(...))`, but FULL_PATH makes that function return None by design. The other 859 tests pass with every case on the real gate. Fix: those tests should adapt to the switch (for example set the switch off for themselves, or compare only when the fast path is on). I did not edit anything; a skip would need to be Karthik's decision.

## 2. Mutations (scratch copy, reverted after)
- Parity comparison skipped (`assert_parity` returns at once): NO test notices. Xcode files under PARITY=1 stayed OK (102 tests). No test calls `assert_parity` or checks that it can fail. Real effect: if the fast path ever diverges, parity mode alone would not be proven to catch it (the direct `TestFastPathMatchesFullGate` tests still compare 7 cases independently). Gap GAP-1 (Low): add a small self-test that feeds `assert_parity` a wrong fast result and expects an assertion.
- `_XCC_INCLUDE` reverted to a4f7802: `TestDirectiveWhiteSpace` FAILS (2 tests: test_a_unicode_space_after_include_is_S_XC_000, test_text_or_a_unicode_space_after_the_closing_quote_is_S_XC_000). Required result met.
- Condition rule (`_XCC_SETTING`) reverted to a4f7802: `TestConditionWhiteSpace` FAILS (test_a_unicode_space_inside_a_condition_is_S_XC_000, 4 subfailures). Required result met.
- Workflow lint to exit 11 mapping broken (gate.py `bad |= bool(wf)` -> `bad |= False`): FAILS in all three modes. Default: 3 tests (the case-0 full-path check, commit-mode test, Tamil file name test). FULL_PATH: 22 failures, including each bad workflow case. PARITY: 22 failures. Note: in default mode only case 0 and the commit/Tamil tests catch this; cases 1..n are covered by the direct lint call only, so the mapping is proven for them only under FULL_PATH or PARITY.

## 3. Spec and real-project findings
- `spec/tests.toml`: 23 entries on both sides, no case removed vs ac03915 or a4f7802. Added 10 names vs a4f7802 (17 vs ac03915). Other fields unchanged.
- 17 XC-REAL-001 findings: `xc.scan` over Tests/Gate/data/real-project gives 17 findings with SHA-256 181caf3f6527c0f9f24bb319890f57f2bd39568dde83cfdc403795865cea4ee4, identical to the ac03915 and a4f7802 value. No file under Tests/Gate/data changed.

## Recommendation
Accept for the canonical gate. Before FULL_PATH is used as a CI or release check, fix FP-1; add the GAP-1 self-test when convenient.
