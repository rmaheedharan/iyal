# Gate macOS profile (M0-17-Q1b)

Code: `tooling/spec/gate.py` (`stage_xcode`, `_xcresult_outcomes`), `tooling/spec/xcresult.py`.

## What changed
- New flag `--xcresult PATH` (pr, unit, impacted). PATH is one of: `xcresult-tests.json` (output of
  `xcrun xcresulttool get test-results tests`), a `.xcresult` bundle (macOS only), or the downloaded artifact directory.
- On a macOS profile, `stage_xcode` reads those results. It gives PASS only if there is at least one test case and
  none failed, skipped or have a known issue. Failed gives exit 12, skipped or known issue exit 14, zero cases exit 14.
- Tests in `spec/tests.toml` with `environment = "macos-hosted"` and framework `xctest` or `swift-testing` take their
  result from the xcresult, matched by the catalogued `cases` (`Suite.method`). A missing case is V-TST-009.
- Missing, unreadable, malformed or stale input is V-GATE-009 and exit 16. It is never PASS.
- Stale check: the directory must hold `xcresult-commit.txt` with the commit SHA of the checkout. In CI it is
  required. Locally it is checked when present.
- Linux profile is unchanged (DEFERRED_TO_CI; V-GATE-008 blocks in pr mode and CI).
- `IYAL_GATE_FORCE_PROFILE=linux-portable` forces the Linux profile (stricter only; other values are ignored). It lets
  the gate self-tests behave the same on every OS.

UNVERIFIED: the exact JSON of `xcresulttool` on Xcode 26. The reader looks for nodes with `nodeType == "Test Case"`, using
`nodeIdentifier` (`Suite/test()`) and `result` (Passed, Failed, Skipped, Expected Failure). The first macOS run must confirm.

## Gate self-tests on macOS (for Iniya; I do not edit Tests/Gate)
The four tests that assume the Linux profile, all in `Tests/Gate/test_neg_commit.py`, class `TestG7Deferred`:
`test_pr_mode_with_deferred_is_V_GATE_008_exit_16`, `test_commit_mode_locally_allows_local_deferred`,
`test_commit_mode_on_github_actions_blocks_deferred`, `test_static_mode_locally_is_incomplete_not_complete`.
(Inferred from the code; I could not run on macOS.) Required change: in `Sandbox.run` (`Tests/Gate/gate_harness.py`) add
`IYAL_GATE_FORCE_PROFILE=linux-portable` to the child environment by default, and drop it only in new tests that
test the macOS profile. `scrubbed_env` already removes `IYAL_GATE*` from the parent, so tests stay hermetic.
New tests wanted: xcresult pass, failed, skipped, expected failure, zero cases, malformed JSON, missing path,
stale commit stamp, CI without stamp, matched and missing `cases`.

## How quality.yml should be wired (Aravind)
1. Job `macos-build-and-test`: add a step that writes the commit stamp, and upload it:
   `git rev-parse HEAD > "$RUNNER_TEMP/xcresult-commit.txt"`; add `${{ runner.temp }}/xcresult-commit.txt` to the
   upload-artifact `path` list (`xcresult-tests.json` is already uploaded).
2. Job `gate`: `needs: macos-build-and-test` and `if: ${{ !cancelled() }}` so it still runs and fails closed (no artifact
   means the download step fails) when the build job failed.
3. In `gate`, before the gate step: `actions/download-artifact` pinned to a full commit SHA (look it up with
   `git ls-remote`; I did not), `name: iyal-xcresult-${{ github.run_id }}-${{ github.run_attempt }}`,
   `path: ${{ runner.temp }}/xcresult`. The path is outside the checkout, so the clean-tree check still holds.
4. Run `./scripts/quality-gate pr --base "${BASE}" --xcresult "${RUNNER_TEMP}/xcresult"`.
5. Self-test: pr mode already runs the self-tests once (G-5). Remove the separate `quality-gate selftest` step; it runs
   them twice (about 8.4 min instead of 4.2). Proposal: run them on every PR, once, inside pr mode. That also proves the gate
   on macOS. If time matters, add a parallel ubuntu job for the quick Linux self-test, but keep the macOS one.
