# SPK-TOOL-01 plan (TD-001, TD-002, TD-019)

Status: prepared on Linux, NOT yet run. Nothing here claims a macOS result.
Branch `spike/tool-01` only. Spike code is never merged into product modules.

## Project approach (recommendation)
Hand-written `project.pbxproj` (option a): `Spikes/SPK-TOOL-01/App/IYAL.xcodeproj`.
- No third-party build tool (XcodeGen/Tuist would be a human-approval dependency; not adopted).
- Minimal: 3 targets (IYAL app, IYALTests unit, IYALUITests UI), explicit file references, shared scheme `IYAL`, `GENERATE_INFOPLIST_FILE=YES` (no Info.plist file to review), no entitlements, no packages.
- Risk: it was never opened by Xcode. First failure is most likely a pbxproj typo; fix by editing, and record it as a finding. If the hand-written file proves fragile, the fallback proposal (human decision) is XcodeGen on the runner.
- Product recommendation for M1: a Swift Package for app logic plus a minimal hand-written project (option c), so Linux can test logic. Decide after this run.
Settings under test: arm64 only, deployment target 26.0, Swift 6 mode with complete strict concurrency, unsigned, sandbox and hardened runtime off (D-05, D-06, D-07b).

## What the run must show (from M0-03 section 6.2)
1. Build and both tests succeed on `macos-26` with `CODE_SIGNING_ALLOWED=NO`.
2. XCUITest launches the app and reads the window title "IYAL Spike" on a hosted runner (UNVERIFIED today; unsigned UI test runner may fail to attach, see fallback).
3. Total job under 10 minutes (timing.txt; template timeout 45).
4. Identical results across two runs (re-run the job once; compare test lists and warning counts).
5. `git status --porcelain --ignored` empty after the run.

Fail: UI test cannot attach or launch; build only works on a newer Xcode than the runner has.

## Evidence to collect
- Run URL and exact commit SHA.
- `xcodebuild -version`, `sw_vers`, `uname -m`, `xcodebuild -showsdks` (in log).
- xcresult bundle, `xcresult-summary.txt` (executed test names, counts, so skips are visible), `xcodebuild.log`, `timing.txt`.
- Warning count and Swift language mode from the log.
- Result of the clean-tree step.
- Whether the printed `SPK-TOOL-01 window title` line appears.

## Fallback ladder if the UI test fails unsigned
1. Re-run with `CODE_SIGN_IDENTITY=-` and `CODE_SIGNING_ALLOWED=YES` (ad-hoc), keeping no secrets. Record that unsigned does not work for UI tests.
2. Re-run with `-allowProvisioningUpdates` is NOT used (no account on CI).
3. Otherwise record that XCUITest needs the personal Mac (only then queue a Mac runner request).

## Open question TD-019 (runner label vs local Xcode)
Primary source, actions/runner-images `macos-26-arm64-Readme.md`, image 20261130.0538.1, retrieved 2026-12-05: macOS 26.7.2; Xcode 26.6 default (also 26.0.1 to 26.5); macOS SDK up to 26.5. The same page links an announcement that Xcode 27 is now generally available (issue 15397); whether a `macos-27` label exists is UNVERIFIED. The owner's local toolchain (reported in AR-12 as Xcode 27.2) is therefore ahead of `macos-26`. Decision needed: pin CI to `macos-26` + Xcode 26.6 and require the local build to use SDK <= 26.5 behaviours, or move to a macos-27 label when it exists. Workflow pins `Xcode_26.6.app` explicitly, never the image default.
Deployment target candidates N and N-1: run once with 26.0 (committed) and once with a lower value only if the owner reconsiders D-05; with min macOS 26 there is no N-1 to test.

## Personal Mac: not required for this spike
The hosted runner does everything above. A Mac request is justified only if (a) the UI test cannot attach on hosted runners under any signing mode, or (b) the owner wants confirmation that the local Xcode 27 result matches. Do not queue either until the run fails or the owner asks.

## Workflow notes
`.github/workflows/spike-tool-01.yml`: push to `spike/tool-01` only; `contents: read`; no secrets; `actions/checkout` d23441a... (v6.1.0) and `actions/upload-artifact` cf430e0... (v7.0.2) pinned to commit SHAs resolved with `git ls-remote` on 2026-12-05, not yet reviewed by Yazhini (YZ-07). Delete the workflow and branch after the spike; never required.
