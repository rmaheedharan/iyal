# IYAL macOS app shell

Minimal shell only (M0-17). No product features yet.

## Layout
- `IYAL.xcodeproj` is hand-written (no XcodeGen or Tuist). One shared scheme `IYAL` builds and tests all targets.
- `IYAL/` app shell, `IYALTests/` unit tests (hosted by the app), `IYALUITests/` XCUITest.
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
Every CI run uploads `iyal-app-<short sha>` (a zip of the ad-hoc signed Debug `IYAL.app`, kept 14 days).
1. GitHub > Actions > open the run for the commit > Artifacts > download `iyal-app-<short sha>` and unzip it
   (GitHub gives a zip containing `IYAL-<short sha>.zip`; unzip that too).
2. The build is not notarized. First launch: right-click `IYAL.app` > Open > Open. If macOS still refuses,
   System Settings > Privacy & Security > "Open Anyway".
