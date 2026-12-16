# CI-RUNNER-01: less waiting for Mac runners (Aravind, 2026-12-16)

Owner said yes to options 1 and 2 (run fewer Mac jobs; try macos-15). Short note with evidence.

## Why queued Mac jobs were cancelled after about 15 minutes

Not ours. GitHub cancelled them. Our `timeout-minutes` (45/60) only count after a runner starts, and
`concurrency` cancels only an older run of the same PR. Every cancelled job had no runner name, and its
check run shows these GitHub annotations (example: run 49826290904 attempt 4):

- failure: `The job was not acquired by Runner of type hosted even after multiple attempts`
- notice: `Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times.`

Every cancel was 15 min 0–1 s after the job was queued (runs 49829503414, 49829002109, 49826290904).
`macos-26` is still a public-preview label (GitHub runner docs), so it has the smallest pool.

## Done in this PR

- `macos-tsan` (not a required check) now runs only on push to main and on PRs whose base is `main`
  (the daily release PR). Task PRs to `release/**` skip it. Each task PR now needs 2 Mac runners, not 3.
- Required checks, the gate and job names are unchanged.

## Not possible without an owner decision

1. **Docs-only PRs skip the Mac build.** The gate in `pr` mode on macOS always reads the xcresult of
   `macos-build-and-test` (`tooling/spec/gate.py` `stage_xcode` → `_xcresult_outcomes`; no xcresult is
   V-GATE-009, BLOCK). The Linux `pr` gate BLOCKs by design (V-GATE-008). So skipping the build job makes
   `quality-gate` fail, and skipping `quality-gate` too would weaken a required check. Doing this needs a
   gate change (an explicit "no app/Swift/Xcode change, no xcresult needed" rule), which is an owner call.
2. **Use macos-15.** The `macos-15` image (runner-images README, image 20261207) has Xcode up to 26.3,
   not 26.6, and macOS 15.8. Our app has `MACOSX_DEPLOYMENT_TARGET = 26.0`, so its tests cannot run on a
   macOS 15 host. TD-019 (owner) fixes CI at Xcode 26.6 on `macos-26`. A fallback to macos-15 would need
   a lower minimum macOS (product decision D-05) and a different Xcode. Not recommended.
