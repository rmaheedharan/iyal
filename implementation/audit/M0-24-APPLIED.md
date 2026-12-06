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
