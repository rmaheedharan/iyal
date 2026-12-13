# M0-09 PR 3 workflow review: gate-parity job (Yazhini)

_Recorded by Arul (team lead) word for word from Yazhini's report; her tools are read-only._

Diff reviewed: `git -C /home/user/iyal-aravind-cig diff 80ccc30..c45f8fa -- .github/workflows/` (branch m0/xcode-ci-g)
Verdict: **APPROVED WITH NON-BLOCKING NOTES**

## How I checked
- Read the new `gate-parity` job in `.github/workflows/quality.yml`, and the deleted `runner-questions.yml`.
- Ran the gate's own workflow lint, `static_checks.workflow_lint`, on the worktree. It found nothing (`[]`). This is read-only and the tree is still clean.
- Read CI run 49067193506 (event `push`, head c45f8fa, all five jobs `success`) and its gate-parity log.

## S-WF rules
- Permissions: workflow level `contents: read`, and the job adds nothing. No `secrets.*`, no `GH_TOKEN` and no signing material in this job.
- Pinning: `actions/checkout` is pinned to a full commit SHA (d23441a… v6.1.0), the same pin as the other jobs. `persist-credentials: false`. `fetch-depth: 0`.
- Timeout: `timeout-minutes: 60`. The run took 1526 s (about 25 min), which leaves enough margin today.
- No `${{ }}` in any `run:` block. The only expression is `ref:` under `with:`, the same pattern as the other jobs.

## Does a failing test fail the step, even through `tee`?
Yes.
- The step sets `shell: bash` explicitly. The log shows the real shell is `/bin/bash --noprofile --norc -e -o pipefail {0}`, and the script also starts with `set -o pipefail`.
- So a non-zero exit from `unittest` fails the pipe, and `-e` stops the step at that line, before the grep runs.
- The log shows `Ran 868 tests … OK`, then the evidence line `gate-parity: 643 fast answers compared, 0 mismatches`.

The grep alone would **not** be enough:
- The evidence line is printed by an `atexit` handler in Tests/Gate/gate_harness.py, so it is printed even when tests fail.
- A test that fails for a reason other than a parity mismatch would still print `0 mismatches`.

pipefail plus `-e` is the real failure signal. The grep adds two checks: that parity mode really ran (the count is above 0), and that no mismatch was counted. The two together are correct. The pattern `, 0 mismatches` cannot match `10 mismatches`.

## Can the job be skipped silently?
- Inside the workflow, no. The job has no `if:`, no `needs:` and no `paths:` filter, and it runs on every trigger of the workflow: pull requests to `main`, and pushes to `main` and `m0/**`. A cancel by `concurrency` (a newer push to the same PR) shows as cancelled, not as passed.
- The clean-checkout step runs with `if: always()` and uses `set -euo pipefail`. That is correct.
- Outside the workflow, there is one gap (note W1): nothing makes `gate-parity` a **required** status check yet. A red gate-parity would not block a merge unless the ruleset of `main` requires it.

## runner-questions.yml removal
- Good. It was a temporary probe workflow with a push trigger. The removal meets its own "remove before merge" note and leaves only `quality.yml` under `.github/workflows/`.

## Non-blocking notes
- W1: add `gate-parity` to the required status checks of `main`, in the same step that makes the macOS CI check required. Changing branch protection needs the product owner's approval. Until then, record on project/TEAM_BOARD.md that parity is enforced only by review.
- W2: hardening for the grep. Anchor it (`grep -E '^gate-parity: [1-9][0-9]* fast answers compared, 0 mismatches$'`), so a longer line that merely contains the text cannot satisfy it. Today only the harness prints this text.
- W3: the job takes about 25 of its 60 minutes on macos-26, and the time will grow with the suite. Watch it, and raise the timeout or split the job before it gets near 60.

Relevant files:
- /home/user/iyal-aravind-cig/.github/workflows/quality.yml (gate-parity job, about lines 97-130)
- /home/user/iyal-aravind-cig/Tests/Gate/gate_harness.py (`PARITY`, `_print_parity_evidence`, about lines 45-61)
