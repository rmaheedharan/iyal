# IYAL macOS app shell

Minimal shell only (M0-17). No product features yet.

## Layout
- `IYAL.xcodeproj` is hand-written (no XcodeGen or Tuist). One shared scheme `IYAL` builds and tests all targets.
- `IYAL/` app shell, `IYALTests/` unit tests (hosted by the app), `IYALUITests/` XCUITest.
- The three folders are Xcode synchronized folders (XC-SYNC-001). Add, remove or rename a Swift file in a folder
  and Xcode builds it into that folder's target. Do not edit `project.pbxproj` for this.
- Every file in these folders goes into its target: Swift files are compiled, other files may be copied into the app.
  Put only source files there (plus `IYAL/IYAL.entitlements`). Docs and test data go elsewhere. Leaving a file out of
  a target needs an exception set in `project.pbxproj`, which needs owner review and the gate's Xcode checks.
- Bundle id `io.github.rmaheedharan.iyal`. macOS 26.0, arm64. Xcode 26.6.
- Swift 6, strict concurrency complete, warnings as errors.

## Build and test
```
xcodebuild build test -project Apps/macOS/IYAL.xcodeproj -scheme IYAL \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$TMPDIR/IYALDerivedData"
```
Keep DerivedData outside the repository. CI does this in `.github/workflows/quality.yml`.

## Signing
- Ad-hoc signing (`CODE_SIGN_IDENTITY = "-"`). No certificates, no secrets, no team id.
- Hardened runtime is ON (`ENABLE_HARDENED_RUNTIME = YES`). Xcode silently turns hardened
  runtime off for ad-hoc signed builds ("Disabling hardened runtime with ad-hoc codesigning").
  So the app target also sets `OTHER_CODE_SIGN_FLAGS = "-o runtime"`. CI checks the built app
  with `codesign -dvv` and fails if the `runtime` flag is missing.
- App Sandbox is ON. Entitlements: `app-sandbox` and `files.user-selected.read-write` only.
  Debug test builds get extra keys (`get-task-allow`, temporary exceptions) added by Xcode.
- Release signing and notarization are separate and need human approval.

## Rules
- No shell-script build phases, no scheme pre/post actions.
- Packages never import this app. The app links local packages from `../../Packages/<Name>`.

## Test build download (TESTBUILD-001)
CI uploads `IYAL-<short sha>.zip` (the zip itself, uploaded with `archive: false`, so the artifact takes the file name; it holds the ad-hoc signed Release `IYAL.app`, kept 14 days).
It is a Release build: a Debug build has a separate `IYAL.debug.dylib` that macOS 27 refuses to load from a
downloaded zip, so the app crashed at launch. CI fails if the zip has a `*.debug.dylib` or a signature that does
not verify with `codesign --verify --deep --strict`.
It is only produced after build, tests and the zero/skipped-test check pass, and not for pull requests from forks.
- Download only from runs on `main` or `m0/*` branches in this repository, never from fork PRs.
- arm64 (Apple silicon) only. Test build only: not for real work or real documents.
1. GitHub > Actions > open the run for the commit > Artifacts > download `IYAL-<short sha>.zip` and unzip it
   (one zip only; if GitHub still wraps it in a second zip, unzip that too).
2. The build is not notarized. Try to open `IYAL.app`, then System Settings > Privacy & Security > scroll down >
   "Open Anyway" for IYAL. This is the main step: right-click > Open no longer bypasses this since macOS 15.
