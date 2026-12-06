# M0-17 Product Xcode project and CI plan (Aravind)

Status: PLAN only. Nothing here is built or run. Written 2026-12-06 from the SPK-TOOL-01 result (run 47581989365, commit 38f5c05). Nothing is committed on this branch by me.

## 0. SPK-TOOL-01 repeat run (evidence)

Re-run of run 47581989365 (attempt 2, job 145959900036), same commit 38f5c05, via the rerun API, no push. Conclusion success. Job 04:59:21Z to 05:00:37Z (about 1m16s; attempt 1 was about 1m45s). `xcodebuild build test` elapsed 50 s (attempt 1: 67 s). Counts identical: passedTests 2, skippedTests 0, failedTests 0; same two tests passed (IYALTests.testBundleIdentifier, IYALUITests.testLaunchShowsWindow); BUILD and TEST SUCCEEDED; `SPK-TOOL-01 window title: IYAL Spike` printed; 20 warnings in both logs (all "not stripping binary because it is signed" for Xcode test frameworks). Repeatability criterion met for 2 runs. Logs read through the API; xcresult not downloaded.

## 1. Product Xcode project

| Item | Value | Source |
|---|---|---|
| Path | `Apps/macOS/IYAL.xcodeproj` (hand-written pbxproj, no XcodeGen/Tuist) | TOOL-001 |
| Targets | `IYAL` (app), `IYALTests` (unit tests, hosted by app), `IYALUITests` (XCUITest) | SPK-TOOL-01 |
| Scheme | one shared scheme `IYAL` in `xcshareddata/xcschemes` (builds and tests all three) | SPK-TOOL-01 |
| Bundle id | `io.github.rmaheedharan.iyal` (tests: `...iyal.tests`, `...iyal.uitests`) | task |
| Minimum macOS | 26.0 (`MACOSX_DEPLOYMENT_TARGET = 26.0`), arm64 only | TD-019, D-05 |
| Toolchain | Xcode 26.6 on `macos-26` (never Xcode 27-only features) | TD-019 |
| Swift | `SWIFT_VERSION = 6.0`, `SWIFT_STRICT_CONCURRENCY = complete`, `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` on every target (C18 item 1; the spike had NO) | C18 |
| Signing in CI | `CODE_SIGNING_ALLOWED=NO` (proved to run XCUITest) | M0-11a |
| Info.plist | `GENERATE_INFOPLIST_FILE = YES`; no entitlements file yet | SPK-TOOL-01 |
| Sandbox / hardened runtime | OFF in M0 (as in the spike). Open: N3 below | D-06/D-07b |

Source folders: `Apps/macOS/IYAL/` (app shell only), `Apps/macOS/IYALTests/`, `Apps/macOS/IYALUITests/`. The app target holds presentation and state coordination only. No document model lives here.

### How `Packages/` core modules link

- `Packages/` holds Swift packages with a `Package.swift` each (Karthik owns the domain ones). They build and test with `swift test` on Linux where they do not import Apple frameworks.
- The Xcode project references them as **local package references** (`XCLocalSwiftPackageReference`, `relativePath = ../../Packages/<Name>`). The app target links the package products. The test targets do not re-link them.
- No remote package dependencies in M1 (major dependency = human approval). So `Package.resolved` is not needed and `-resolvePackageDependencies` stays only as a cheap check.
- Rule: Packages never import `Apps/macOS`. The dependency arrow goes app -> packages only. UI-only Apple code (AppKit/SwiftUI) stays in the app target or in a separate `Packages/IYALUI` package that Karthik's core modules do not import.
- The Swift settings (language mode 6, strict concurrency) are set in each `Package.swift` with `swiftSettings: [.swiftLanguageMode(.v6)]`. `unsafeFlags` is NOT used (it blocks use as a dependency). Warnings-as-errors for packages is passed at the CI command line (`-Xswiftc -warnings-as-errors` for `swift build`) and via the Xcode setting for the app.
- Package test files must be mapped in `spec/tests.toml` (V-TST-007).

Project-level exit checks for M0-17: opens in Xcode 26.6, scheme builds clean, a trivial test in each target, `git status --porcelain --ignored` empty after the run, no `xcuserdata` or `.DS_Store` committed (no app-specific `.gitignore` is required for end users; this is the repo's own hygiene).

## 2. Workflow `.github/workflows/quality.yml`

Design points:
- Triggers: `pull_request` to `main` and `push` to `main`. No `pull_request_target`, no `workflow_run`, no `issue_comment` (S-WF-001, 009). No `workflow_dispatch` input use.
- `permissions: contents: read` at top; no job-level write (S-WF-002, 008).
- No `secrets.*` anywhere (S-WF-003, 007). The artifact upload uses the automatic runtime token, not a secret.
- Every `uses:` pinned to a full 40-hex SHA (S-WF-004). Both SHAs below were re-verified today with `git ls-remote` (tags are lightweight, so the tag SHA is the commit):
  - `actions/checkout` v6.1.0 = `d23441a48e516b6c34aea4fa41551a30e30af803`
  - `actions/upload-artifact` v7.0.2 = `cf430e030ddbb5b0abf93d22962f4752f3646cd9`
- `persist-credentials: false` on every checkout (S-WF-005).
- Upload uses `if-no-files-found: error` (S-WF-006).
- Concurrency group per workflow and ref. `cancel-in-progress` only for pull requests (S-WF-014): `${{ github.event_name == 'pull_request' }}`. Pushes to `main` are never cancelled.
- Timeouts: gate job 15 min, macOS job 45 min.
- Nothing from `github.event.*`, `github.head_ref` or `inputs.*` is used inside a `run:` (S-WF-010). The PR head SHA is used only in `with: ref:`, and values reach scripts through `env:`.
- `runs-on` is only GitHub-hosted: `ubuntu-24.04` for the gate and portable tests, `macos-26` for Xcode (S-WF-011). No docker actions (S-WF-012). `ACTIONS_ALLOW_UNSECURE_COMMANDS` not set (S-WF-013).
- Xcode is chosen by name (`/Applications/Xcode_26.6.app`) and fails loudly if absent. The runner image default is never trusted.
- Checks: clean-tree assertion after the build (`git status --porcelain --ignored`), xcresult summary with an explicit check that `skippedTests` is 0 and `passedTests` > 0.

### Draft YAML

```yaml
# Quality workflow for IYAL. Routine PR checks only: no secrets, no signing.
# Lint rules: tooling/spec/static_checks.py (S-WF-001..014).
name: quality

on:
  pull_request:
    branches: [main]
  push:
    branches: [main]

permissions:
  contents: read

concurrency:
  group: quality-${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  gate:
    name: quality-gate
    runs-on: ubuntu-24.04
    timeout-minutes: 15
    env:
      BASE_REF: ${{ github.base_ref }}
    steps:
      # actions/checkout v6.1.0 (git ls-remote 2026-12-06)
      - name: Check out PR head with full history
        uses: actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803 # v6.1.0
        with:
          ref: ${{ github.event.pull_request.head.sha || github.sha }}
          fetch-depth: 0
          persist-credentials: false

      - name: Run gate selftest
        shell: bash
        run: |
          set -euo pipefail
          python3 --version
          ./scripts/quality-gate selftest

      - name: Run gate in pr mode against the merge-base
        shell: bash
        run: |
          set -euo pipefail
          if [ -n "${BASE_REF}" ]; then
            git fetch --no-tags origin "+refs/heads/${BASE_REF}:refs/remotes/origin/${BASE_REF}"
            BASE=$(git merge-base "origin/${BASE_REF}" HEAD)
          else
            # push to main: compare with the previous commit
            BASE=$(git rev-parse HEAD^)
          fi
          echo "merge-base: ${BASE}"
          ./scripts/quality-gate pr --base "${BASE}"

      - name: Assert checkout is clean (including ignored files)
        if: always()
        shell: bash
        run: |
          set -euo pipefail
          out=$(git status --porcelain --ignored)
          if [ -n "$out" ]; then
            echo "::error::working tree not clean after gate"
            echo "$out"
            exit 1
          fi

  macos-build-and-test:
    name: macos-build-and-test
    runs-on: macos-26
    timeout-minutes: 45
    env:
      XCODE_APP: /Applications/Xcode_26.6.app
      PROJECT: Apps/macOS/IYAL.xcodeproj
      SCHEME: IYAL
    steps:
      - name: Check out exact commit
        uses: actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803 # v6.1.0
        with:
          ref: ${{ github.event.pull_request.head.sha || github.sha }}
          persist-credentials: false

      - name: Select Xcode and record environment
        shell: bash
        run: |
          set -euo pipefail
          test -d "$XCODE_APP" || { echo "::error::$XCODE_APP not present"; ls -d /Applications/Xcode*.app; exit 1; }
          sudo xcode-select -s "$XCODE_APP"
          xcodebuild -version
          sw_vers
          uname -m
          swift --version
          xcodebuild -list -project "$PROJECT"

      - name: Swift package tests (core modules)
        shell: bash
        run: |
          set -euo pipefail
          for pkg in Packages/*/; do
            [ -f "${pkg}Package.swift" ] || continue
            echo "== ${pkg}"
            swift test --package-path "${pkg}" -Xswiftc -warnings-as-errors
          done

      - name: Build and test app (unsigned)
        shell: bash
        run: |
          set -o pipefail
          START=$(date +%s)
          xcodebuild build test \
            -project "$PROJECT" \
            -scheme "$SCHEME" \
            -destination 'platform=macOS,arch=arm64' \
            -derivedDataPath "$RUNNER_TEMP/DerivedData" \
            -resultBundlePath "$RUNNER_TEMP/IYAL-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}.xcresult" \
            CODE_SIGNING_ALLOWED=NO \
            2>&1 | tee "$RUNNER_TEMP/xcodebuild.log"
          echo "elapsed_seconds=$(( $(date +%s) - START ))" | tee "$RUNNER_TEMP/timing.txt"

      - name: Summarise xcresult and fail on skipped or zero tests
        if: always()
        shell: bash
        run: |
          set -euo pipefail
          shopt -s nullglob
          found=0
          for b in "$RUNNER_TEMP"/*.xcresult; do
            found=1
            xcrun xcresulttool get test-results summary --path "$b" > "$RUNNER_TEMP/xcresult-summary.json"
            xcrun xcresulttool get test-results tests --path "$b" > "$RUNNER_TEMP/xcresult-tests.json"
            cat "$RUNNER_TEMP/xcresult-summary.json"
            python3 - "$RUNNER_TEMP/xcresult-summary.json" <<'PY'
          import json, sys
          s = json.load(open(sys.argv[1]))
          passed, skipped, failed = s.get("passedTests", 0), s.get("skippedTests", 0), s.get("failedTests", 0)
          print(f"passed={passed} skipped={skipped} failed={failed}")
          if passed == 0 or skipped != 0 or failed != 0:
              sys.exit("xcresult counts not acceptable")
          PY
          done
          [ "$found" = 1 ] || { echo "::error::no xcresult produced"; exit 1; }

      - name: Assert checkout is clean (including ignored files)
        if: always()
        shell: bash
        run: |
          set -euo pipefail
          out=$(git status --porcelain --ignored)
          if [ -n "$out" ]; then
            echo "::error::working tree not clean after build/test"
            echo "$out"
            exit 1
          fi

      # actions/upload-artifact v7.0.2 (git ls-remote 2026-12-06)
      - name: Upload xcresult and logs
        if: always()
        uses: actions/upload-artifact@cf430e030ddbb5b0abf93d22962f4752f3646cd9 # v7.0.2
        with:
          name: iyal-xcresult-${{ github.run_id }}-${{ github.run_attempt }}
          path: |
            ${{ runner.temp }}/*.xcresult
            ${{ runner.temp }}/xcodebuild.log
            ${{ runner.temp }}/timing.txt
            ${{ runner.temp }}/xcresult-summary.json
            ${{ runner.temp }}/xcresult-tests.json
          if-no-files-found: error
          retention-days: 14
```

Known weak points in the draft (to fix when written for real):
1. The `python3` heredoc inside `run:` is indented for YAML; check the Python sees no leading spaces (YAML `run: |` strips the common indent, so it should be fine, but it must be tested on the runner).
2. Artifacts are public (N1): only synthetic fixtures in tests.
3. The `ref:` expression uses `github.event.pull_request.head.sha` in `with:` only, not in `run:`. The S-WF-010 lint must accept that; if it is a plain regex on the whole file it may need to be scoped to `run:` blocks.
4. Fork PRs: the repo is owner-only today. With fork PRs GitHub gives a read-only token and no secrets, which matches this workflow.

### Check against S-WF-001..014

| Rule | Meaning (from `M0-09F` and `static_checks.py`) | Draft |
|---|---|---|
| 001 | no `pull_request_target` | pass |
| 002 | top-level `permissions` present, not `write-all` | pass (`contents: read`) |
| 003 | no `secrets.*` | pass |
| 004 | actions pinned to full SHA | pass (2 pins, verified) |
| 005 | checkout has `persist-credentials: false` | pass (both checkouts) |
| 006 | upload `if-no-files-found` is `error` | pass |
| 007 | no secrets reference incl. `secrets: inherit` | pass |
| 008 | no job-level write / `write-all` / `id-token: write` | pass |
| 009 | no `workflow_run`, `issue_comment`, `pull_request_review*` | pass |
| 010 | no `github.event.*`, `github.head_ref`, `inputs.*` in `run:` | pass (only in `with: ref:` and `env:`). See weak point 3 |
| 011 | no `self-hosted` | pass |
| 012 | no `docker://` without digest | pass (none) |
| 013 | no `ACTIONS_ALLOW_UNSECURE_COMMANDS` | pass |
| 014 | `cancel-in-progress: true` only for PRs | pass (expression is PR-only). The lint may read the literal; a lint that wants the literal `true` plus a condition should accept the expression form. To check when B5 lands |

Rules 007 to 014 are not yet in `static_checks.py` on this branch (only 001 to 006 are). I checked 007 to 014 by reading, not by the tool. Once B5 is merged the draft must be run through `./scripts/quality-gate static`.

## 3. Required checks (for the owner's ruleset, M0-10)

Required status checks on `main` (job names must stay exactly as written, or the ruleset breaks):
1. `quality-gate` (job `gate`) - Linux, runs `./scripts/quality-gate pr --base <merge-base>`.
2. `macos-build-and-test` - Xcode build, package tests, unit and UI tests.

Not required: nothing else yet. No release or signing workflow here; those need human approval and are separate files.

Preconditions before setting them required (do not set early or all PRs are blocked):
- `CODEOWNERS` exists on `main` and covers `.github/**` and the security paths (SEC-R4).
- Workflow file reaches `main` through a human-approved PR (CODEOWNERS blocks `.github/**`, N4). The check names only exist after the workflow has run once.
- All gate fixes G-2..G-11, B2, B4, B5 merged, or the required `quality-gate` job would fail or be weak (GATE-REVIEW-001).
- Gate behaviour G-7: a `DEFERRED_TO_CI` result in `pr` mode or with `GITHUB_ACTIONS=true` BLOCKS. So the gate job as drafted will block while any test is catalogued as deferred to CI. See open question Q1.

## 4. Open questions for Arul and the owner

- **Q1 (blocking design):** The gate job on Linux cannot run Xcode tests, but G-7 blocks deferred results in CI. Options: (a) the gate in CI consumes the macOS job's xcresult (needs `needs: macos-build-and-test`, artifact download, and a gate input for structured results, which is G-6); (b) the gate job runs on `macos-26` too (slower, simpler). I lean to (a) in a later PR and (b) for M0-17. Karthik/Arul decide.
- **Q2:** Hardened runtime (N3): ad-hoc signing with hardened runtime ON for the product project? Owner decision D-06/D-07b. The plan keeps it OFF until decided.
- **Q3:** Is `swift test` for Packages on macOS needed when the gate already runs them on Linux? I kept it because AppKit-free code can still behave differently on Apple platforms. Cost is small.
- **Q4:** Should the gate job on `push` to `main` use `HEAD^` as base (squash merges make this fine; merge commits make it wrong)? A better base for pushes is `github.event.before`, passed through `env:`. Needs the rule S-WF-010 to allow `env:`.
- **Q5:** Repository Actions variables from the old template (`MACOS_XCODE_PROJECT`, `MACOS_XCODE_SCHEME`) are replaced by plain `env:` in the workflow, so they do not need to be set. OK to drop the template's variables?
- **Q6:** Repeat-run result for SPK-TOOL-01 is in Arul's report; M0-17 should not start until it is recorded.

## 5. Order of work for M0-17

1. Create `Apps/macOS/` by copying the spike project structure; set strict settings; add one trivial test per target. Local check is impossible on Linux, so the first proof is the CI run.
2. Add `quality.yml`, run on a throwaway branch `m0/m0-17-ci` by `push` trigger temporarily NOT allowed (the final file has no such trigger). Use a PR to a non-main base, or a temporary branch-scoped copy like the spike. Decision for Arul.
3. Run twice for repeatability; record counts.
4. PR to `main` with CODEOWNERS review, then the owner sets the required checks.

---

## 6. C18 UI countersign (Aravind)

Read: M0-08b part 1 (section 3 minimum C18 content, items 1 to 12), M0-08c (R-1..R-11, verdicts), DECISION_LOG CONTRACT-V0 and its conditions. I did not see the full C18 text from Karthik beyond these review summaries; this countersign covers the UI side of what they require. Everything about runtime behaviour is **unverified** until it runs on `macos-26`.

**Result: COUNTERSIGN WITH CONDITIONS** for the non-editor shell slice. It is not a blanket signature for editor code (D10 hold point) or for the terminal (D6 is not blocking until M6).

I accept as UI obligations:
- **Item 1** (Swift 6, strict concurrency, warnings as errors): yes; in section 1 above. Exceptions list is kept in one file with justification and reviewer.
- **Item 3 / D1a, D1c** (keystroke path synchronous, no `await`; patches on MainActor): yes for the shell. The shell does not edit text in M0/M1 shell slice; the `NSTextView` scaffold is not AC-DOC evidence (D10).
- **Item 4** (version-checked results, drop stale): yes. UI applies results only on an equal version and shows nothing for dropped ones.
- **R-3 / R-4 termination:** I will implement `applicationShouldTerminate` returning `.terminateLater`, an async drain with the C18 timeout policy, then `reply(toApplicationShouldTerminate:)`. The drain must never wait on the MainActor in a way that blocks it. I need the timeout value and what the user sees when it expires (a Nila question).
- **Item 7** (cancellation): `CancellationError` is never shown. The UI maps it to no message.
- **C7 split:** `CommandRegistry` stays MainActor for menus and key routing; any async work goes through typed `AppCommand` handlers. I confirm the split.
- **`diskState` split and extra UI states (M0-08b asks me to confirm):** confirmed. The UI needs distinct states for: clean, dirty, conflict, `savedDisplacedExternal` (with notice and `RecoveryRef`), indeterminate (re-stat in progress), volume gone, permission lost, deleted/moved. Nila owns the wording (UXC-SHELL-01). I will not invent text.
- **`keepMine(seen:)`:** UI passes the fingerprint it displayed. If it is stale, the action is refused and the banner refreshes.
- **P-1/D9(b):** `CleanReloadPolicy` takes "undo stack empty" as input, with the "ask" policy as default until implemented as accepted; the reload also clears undo and says so, and a visible restore command stays. VoiceOver announcement is part of the done criteria.
- **Streams (item 8):** the UI subscribes through one adapter per window, handles `.rescanRequired` by re-stating open documents, and finishes subscription on window close.

Conditions and objections:
1. **O-1 (Major):** C18 must give me the numbers I need and I cannot invent: termination drain timeout, per-volume stall timeout, and save-in-flight timeout. Until given, I use named constants in one file marked `PROVISIONAL`, and I will not claim them as product behaviour.
2. **O-2 (Major):** R-2 asks whether rename saves open dirty sessions as part of the operation. The UI needs the answer for the confirmation sheet text (impact list). I will not build the rename confirmation until C2 plan/execute is final. This blocks that one UI slice only.
3. **O-3 (Minor):** Items 5 and 12 (file coordination, deadlock/TSan/termination tests) can only be shown on `macos-26`. I agree they are "verify on the macOS runner". The TSan job is **not** in the draft above: it needs a separate job (`-enableThreadSanitizer YES`, UI tests excluded or run separately). I propose adding it as a non-required job first, to be required before M1 exit as DECISION_LOG says. It will need a decision on whether XCUITest runs under TSan on the hosted runner (UNVERIFIED).
4. **O-4 (Minor):** UI isolation rows in the isolation table (R-10) must include the app delegate, window controllers, `NSFilePresenter` objects (nonisolated `NSObject` on the exception list) and the termination handler. I will review the table when Karthik revises it.
5. **O-5 (Info):** The countersign should be recorded as the E2-01 section or an ADR (M0-08c). I suggest an ADR section so it has a stable ID. Arul decides; I will not edit contract files myself (cross-module contracts need Karthik and Arul).
6. **O-6 (Info):** M1 production code still waits for the owner's go (D-01). Nothing in this plan starts production Swift.

This countersign does not waive Vignesh's review or Iniya's acceptance tests, and I changed no acceptance criteria.
