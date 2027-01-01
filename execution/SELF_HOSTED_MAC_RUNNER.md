# Use your MacBook Air as a CI runner (CI-SELFHOSTED-001)

Goal: `macos-build-and-test` runs on your M4 MacBook Air for pull requests from branches in this repo. It is faster. Forks and pushes to main never use your Mac. If the Mac is off, switch it off (step 6) and CI uses the GitHub runner again.

The repo is public. Treat the runner as untrusted: no secrets, no signing keys, no personal data on it.

## 1. Make a separate Mac user
- System Settings > Users & Groups > Add User. Name it `ciuser`. Type: **Standard** (not Administrator).
- Do not sign in to iCloud, and do not add passwords or keys there. Do not add this user to your own folders.

## 2. Install the same Xcode as CI
- CI uses Xcode 26.6 at `/Applications/Xcode_26.6.app`. Install that exact version and keep that exact name.
- Open it once as an admin user to accept the license and install components: `sudo xcodebuild -license accept` and `sudo xcodebuild -runFirstLaunch`.
- Also needed: Python 3.11 or newer (`python3 --version`). Homebrew is not needed.

## 3. Add the runner on GitHub
- Repo `rmaheedharan/iyal` > Settings > Actions > Runners > **New self-hosted runner** > macOS, ARM64.
- Log in as `ciuser` (or `su - ciuser`) and run the commands GitHub shows (download, then `./config.sh`).
- When `config.sh` asks for extra labels, type: `iyal-mac`. (GitHub adds `self-hosted`, `macOS`, `ARM64` itself.)
- Do not add the runner to any runner group other than the repo's default.

## 4. Run it as a service
- In the runner folder: `./svc.sh install` then `./svc.sh start`. (Run as `ciuser`. For a login-session service this starts when `ciuser` logs in; turn on automatic login for `ciuser` only if you accept that, or use the LaunchAgent that `svc.sh` creates.)
- Check: the runner shows **Idle** in Settings > Actions > Runners.

## 5. Keep the Mac awake
- System Settings > Battery (or Energy): turn on "Prevent automatic sleeping when the display is off" while on power, and keep the charger connected.
- Or run `caffeinate -s` in a Terminal. Closing the lid sleeps the Mac unless an external display and power are connected.

## 6. Turn it on or off (the switch)
- Repo > Settings > Secrets and variables > Actions > **Variables** > New repository variable.
- Name: `IYAL_SELF_HOSTED_MAC`. Value: `true` = use your Mac. Delete it, or set `false` = use the GitHub runner.
- Set it **after** the PR is merged and the runner shows Idle. Set it to `false` before you shut the Mac or go offline. If a job waits in the queue for a runner that is off, cancel it, switch off, and re-run.

## 7. Repo settings to check (owner only)
1. Settings > Actions > General > **Fork pull request workflows from outside collaborators**: choose **Require approval for all outside collaborators** (strongest). Also keep "Send write tokens to workflows from pull requests" off.
2. Settings > Actions > General > Workflow permissions: **Read repository contents** only.
3. Settings > Actions > General > Actions permissions: allow only actions from this repo plus the pinned ones we use (the workflows pin every action to a commit SHA).
4. Settings > Actions > Runners: the only self-hosted runner is `iyal-mac`. Remove it when you stop using it.
5. Settings > Collaborators: only people you trust have Write access. Anyone with Write can push a branch and run code on your Mac.
6. Branch protection for `main` stays as is. Required checks: quality-gate, macos-build-and-test, gate-parity.

## How the workflow decides
The job `changes` runs on GitHub. Your Mac is chosen only if: the variable is `true`, AND the event is a pull request, AND the PR branch is in this repo. Otherwise `macos-26`. The quality-gate job, release, spike jobs and `macos-tsan` stay on GitHub runners.

## Limits to know
- The runner keeps files between jobs. Each job starts from a clean checkout, and build output goes to the temporary folder. Build caches in the `ciuser` home folder stay.
- A PR that edits the workflow runs the edited workflow on your Mac. Reviews by Vignesh and Yazhini are required for workflow changes. You approve every merge to main.
- Remove any Keychain items, SSH keys and tokens from `ciuser`. Never store secrets on this Mac for CI.
