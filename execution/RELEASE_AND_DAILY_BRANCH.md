# Releases and the daily branch (RELEASE-001, RELEASE-002)

## Every day
1. Arul makes `release/YYYY-MM-DD` from the latest `main` in the morning.
2. Each task PR targets that branch. Put `release:minor` on a new visible feature and `release:patch` on a visible fix. No label: the change ships but does not by itself cause a release.
3. Auto-merge is turned on for each task PR. GitHub merges it into the daily branch when the required checks are green and the required reviews approve.
4. Once a day, one PR `release/YYYY-MM-DD` → `main`. It runs the full checks. Only the owner merges it.
5. On that merge, `.github/workflows/release.yml` makes one tag and one GitHub Release with `IYAL-vX.Y.Z-macOS.zip` and its `.sha256`.
   The highest label of the day wins (`release:minor` over `release:patch`). The first release is `v0.1.0`.

A labelled PR merged straight to `main` still releases by itself. The manual "Run workflow" button on `main` is the backup.
If a release run fails, re-run ALL jobs of that run (not only the failed job).

## The app download
Ad-hoc signed, hardened runtime, not notarized (D-07b). First open: right-click IYAL.app, choose Open, then Open again.

## GitHub settings (only the owner can change these)
1. Settings → General → Pull Requests: turn on **Allow auto-merge**.
2. Settings → Rules → Rulesets → New branch ruleset `release-daily`, target `release/**`, enforcement Active:
   - Require a pull request before merging, 1 approval (from the reviewer account); dismiss stale approvals on new commits.
   - Require status checks: `quality-gate`, `macos-build-and-test`, `gate-parity` (GitHub Actions); require branches to be up to date.
   - Block force pushes. Restrict deletions.
   - No bypass list.
3. Keep the `main-protection` ruleset as it is: only the owner merges to `main`.
4. The team account needs write access to make `release/*` branches and to turn on auto-merge (it has it today as a collaborator).
