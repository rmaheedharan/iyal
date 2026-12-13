# M0-09 GATE-OD-003 round 3 acceptance check (Iniya)

Verdict: **ACCEPT**

Commit under test: 50e830b (m0/gate-od-003) on 1a2334c. Host: Linux 6.18, python3, shared host (times indicative). Scratch worktrees only, removed after. Skipped or quarantined tests: none.

## 1. Full suite, three modes (`python3 -B -m unittest discover -s Tests/Gate`)
| mode | tests | result | time |
|---|---|---|---|
| default | 868 | OK | 362 s |
| IYAL_GATE_TEST_PARITY=1 | 868 | OK | 677 s |
| IYAL_GATE_TEST_FULL_PATH=1 | 868 | OK | 650 s |
Parity evidence line (PARITY mode only): `gate-parity: 643 fast answers compared, 0 mismatches`. The line is not printed in the other two modes.
FP-1 from round 2 (7 failures under FULL_PATH) is fixed: FULL_PATH is now fully green.

## 2. Parity-skip mutation
`assert_parity` made to return right after the counter increment: `test_assert_parity_raises_when_the_fast_and_full_results_differ` FAILS (4 sub-failures, one per difference kind). GAP-1 from round 2 is closed. Mutation reverted.

## 3. Spec and findings
- `spec/tests.toml`: 23 entries, no case removed against ac03915, a4f7802 or 1a2334c (added 19 / 12 / 2). Other fields unchanged.
- 17 XC-REAL-001 findings: same count, SHA-256 181caf3f6527c0f9f24bb319890f57f2bd39568dde83cfdc403795865cea4ee4, identical to earlier checks. No file under Tests/Gate/data changed.
- Only product-code change this round: `scan_xcconfig` gives an unparsable `#include` directive its own S-XC-000 message (same code, new text). No effect on the 17 findings.
