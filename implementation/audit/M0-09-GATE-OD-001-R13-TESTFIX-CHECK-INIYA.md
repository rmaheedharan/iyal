# GATE-OD-001 test fix check (Iniya)

- Checker: Iniya (independent test verification)
- Branch: m0/gate-od-001, 03d385d → 3e23cae (Karthik)
- Date: 2026-12-08

## Why the change was needed
Merging m0/gate-od-001 into m0/quality-gate was blocked by the pre-merge hook. Two tests failed: GATE-NEG-XCODE-007 and GATE-NEG-XCODE-008. Both expected exactly 60 accepted rows in `project/DECISION_LOG.md`. After m0/readiness-audit was merged, the log has 69 accepted rows. The 9 new rows are real owner decisions from session 4: C18-QUIT-003, CODEOWNERS-002/003/004, DR-K8-PARSER-003, M0-10-P1, PARSER-MEM-001/002 and XC-ALLOW-001.

## New test logic
- A fixed set of the 60 IDs accepted today must stay accepted.
- The gate's accepted set must equal the set found by `simple_accepted_ids`, a separate and simpler reader of the log.

## Verdict: ACCEPT

1. **Scope:** only `Tests/Gate/test_neg_xcode_round5.py` and `test_neg_xcode_round6.py` changed. There is no gate code change and no catalogue change.
2. **Not weakened.** These checks were run in scratch copies and not committed.
   - (a) The gate wrongly drops an accepted row: the D-01 row was set to PROPOSED, or `decision_log_accepted` was changed to skip D-01. Both tests FAIL.
   - (b) The gate wrongly accepts a row that is not accepted: `_status_accepted` was changed to accept "(pending)" or a plain "PROPOSED". Both tests FAIL.
   - (c) With the 69-row log from readiness-audit, both tests PASS.
3. **Independence: partial.** The simpler reader is written separately and has a different, stricter status rule. It shares the gate's table model, ID shape, comment and code-fence handling, and its "last row wins" rule. The fixed 60-ID list backs this up. This is enough for this purpose, but the reader is not a fully independent check.
4. **Full runs at 3e23cae:** 825 tests OK (820.8 s), with no skips. `scripts/quality-gate commit` gave ALLOW_LOCAL_DEFERRED, exit 0, with 0 blocking findings.
