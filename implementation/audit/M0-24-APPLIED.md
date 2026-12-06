# M0-24 applied: AC-PRI-001 priorities

Owner decisions: AC-PRI-001 and APPROVERS-001 (both ACCEPTED 2026-12-06).

## What changed
- `spec/acceptance.toml`: 100 criteria got the priority from `M0-24-AC-PRIORITY-PROPOSAL.md` section 3, with no change to the table. No requirement text or criterion text changed.
- `spec/approvers.toml` (new): one human approver, `rmaheedharan`.
- `spec/approvals.toml` (new): 100 single-use `priority` approvals (old empty, new = the priority), approved by `rmaheedharan`, `decision_log_ref = "AC-PRI-001"`. No `priority_below_requirement` approval was needed.
- `spec/baseline.toml`: the 100 V-PRI-001 entries removed.

## Counts
| | Before | After |
|---|---|---|
| P0 / P1 / P2 applied | - | 70 / 29 / 1 |
| Baseline entries (known gaps) | 134 | 34 |
| V-PRI-001 entries | 100 | 0 |
| V-REQ-001 / V-REQ-002 entries | 25 / 9 | 25 / 9 (unchanged) |

The baseline only shrank. No gate rule was changed.

## Not applied as proposed
None. All 100 criteria matched the baseline entries one to one.

## Still open
The 25 V-REQ-001 and 9 V-REQ-002 gaps need separate owner decisions (proposal sections 4 and 5).

## Part 2: REQGAP decisions (owner ACCEPTED 2026-12-06)
- REQGAP-F (links only): AC-UX-004 += A11Y-006, A11Y-004; AC-UX-006 += A11Y-004; AC-REL-004 += QM-001, QM-008; AC-REL-001 += QM-001 (the first-use journey in `qa/ACCEPTANCE_TESTS.md` is not a criterion, so the closest criterion is clean install). The gate does not guard `requirement_ids`, so no approval entry was needed. 4 V-REQ-001 baseline entries removed.
- REQGAP-ENG: ENG-GHA-008 now links REL-GATE-001 (1 V-REQ-002 entry removed). GOV-TEAM-001 and the ENG-TEAM-001..008 links are NOT done: `REQ_ID_RE` in `tooling/spec/catalog.py` does not accept a `GOV` prefix (V-ID-002 would fire). Waiting for Karthik's regex change.
- REQGAP-B-D-G: kept as known gaps (as the owner said). Reasons in `spec/baseline.toml` now name the decision and the target milestone. `decision_ref` stays BASELINE-001, because a new decision_ref must already be ACCEPTED in `spec/decisions.toml` at the base. The `[[deferral]]` entry in `waivers.toml` would also work, but it removes the gap from the known-gap count.
- REQGAP-A-E: draft wording only, in `M0-24-DRAFT-ACS.md`. Nothing added to `acceptance.toml`.
- Baseline: 34 -> 29 (20 V-REQ-001 and 9 V-REQ-002 minus ENG-GHA-008 = 8 left).

## Part 3: new criteria (AC-NEW-001, AC-NEW-002; owner ACCEPTED 2026-12-06)
The 5 approved drafts are now criteria, P0, status planned, in section M of `acceptance/ACCEPTANCE_SPECIFICATION.md` and in `spec/acceptance.toml` (hashes from `hash_acceptance.py`). IDs fixed by AC-NEW-002 because the draft IDs clashed with existing criteria: AC-WORK-016 (FR-WS-004), AC-TERM-017 (FR-TERM-007), AC-TERM-018 (TSEC-006), AC-TERM-016 (TSEC-007), AC-PORT-001 (PORT-003). Five `priority` approvals cite AC-NEW-001. Baseline 29 -> 24. Baseline reasons now use the renamed decision IDs REQGAP-001, 002, 004, 005. GOV-TEAM-001 still waits for the `GOV` prefix in the ID pattern.
(The draft doc `M0-24-DRAFT-ACS.md` keeps its original draft IDs in headings; the table above is the final mapping.)
