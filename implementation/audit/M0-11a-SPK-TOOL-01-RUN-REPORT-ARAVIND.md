# M0-11a SPK-TOOL-01 first run report (Aravind)

> Persisted by Arul, 2026-12-06. Branch `spike/tool-01` commit 38f5c05.

**SPK-TOOL-01: first run PASSED on the GitHub-hosted `macos-26` runner (unsigned).** The run URL is https://github.com/rmaheedharan/iyal/actions/runs/47581989365 (job 145868298192). Nothing here is claimed beyond what the log showed.

**Commit and push**
- I merged `m0/quality-gate` (577821d), which gave a merge fast-forward, then committed as **38f5c05** on `spike/tool-01`, and pushed with upstream set.
- The first commit attempt was BLOCKED (exit 11) by `S-WF-006`: my upload step used `if-no-files-found: warn`.
- I changed it to `error` in `/home/user/wt/tool/.github/workflows/spike-tool-01.yml`. The second attempt went through the hook with ALLOW (exit 0), reporting 134 known gaps and 2 deferred-to-CI. No `--no-verify`.
- I used the attribution lines from my harness instructions (Sonnet 5.5 plus the session link), not the Opus 5.5 line in your message.

**Run results**
- All steps concluded success: set up, checkout, select Xcode, build and test, xcresult summary, clean-tree assertion, upload.
- The run started 23:21:33Z and finished about 23:23:20Z. The job took about 1m45s (23:21:37Z to 23:23:19Z).
- `elapsed_seconds=67` for `xcodebuild build test` alone. That is far under the 10-minute criterion.
- First-try pbxproj success: the hand-written file opened and built with no fixes, so there were no retries.

**Versions printed**
- Xcode 26.6 (build 17F113), selected by name from `/Applications/Xcode_26.6.app`.
- macOS 26.7.2, `uname -m` printed `arm64`, Apple Swift 6.3.3.
- The runner also lists Xcode 26.0.1 through 26.5.

**Tests**
- Both tests passed with 0 failures and 0 skipped. The xcresult summary says `passedTests: 2`, `skippedTests: 0`, `result: Passed`.
  - `IYALTests.testBundleIdentifier` passed in 0.012 s.
  - `IYALUITests.testLaunchShowsWindow` passed in 4.93 s.
- **XCUITest launched on the hosted runner without code signing.** The log printed `SPK-TOOL-01 window title: IYAL Spike`. This settles the earlier UNVERIFIED point. The ad-hoc signing fallback was not needed.
- Build result: `** BUILD SUCCEEDED **`, then `** TEST SUCCEEDED **`.
- **Warnings seen:** repeated "not stripping binary because it is signed" for Xcode's own XCTest frameworks, and "Metadata extraction skipped. No AppIntents.framework dependency found".
  - Both are benign and come from the toolchain, not from our code.
  - There were no Swift compiler warnings or errors from our sources under Swift 6 with complete strict concurrency.
  - The UI-test log also showed `linkd.autoShortcut` XPC connection errors from the app, which look like noise from the runner (UNVERIFIED).
- The clean-tree assertion (`git status --porcelain --ignored`) passed.
- One artifact was uploaded: `spk-tool-01-47581989365-1`, 102,759 bytes, 14-day retention. I read the job log through the API but did not download the xcresult.

**Not yet shown**
- "Identical results" is only one run. A second run is needed to compare the test lists and warnings.
- I have not tested deployment-target variants. With a minimum of macOS 26 there is no N-1 to test.
- The personal Mac is not needed for this spike.

**Findings**
- Confirmed (observed): hosted `macos-26` runs the hand-written project plus XCUITest, unsigned, in about 1m45s.
- **Technical recommendation:** keep the hand-written pbxproj for now, with no XcodeGen or Tuist.
- **Deferred decision:** TD-019 and the minimum OS. The facts are that `macos-26` has Xcode 26.6 as default and SDKs up to 26.5. Local Xcode 27.2 is still ahead of the runner, so someone must pick the label.
- **Technical recommendation:** keep the CI step that checks the xcresult counts. It is what showed skipped = 0.

**Nila's input, accepted for SPK-SHELL-01.** `CleanReloadPolicy` takes "undo stack empty" as an input: reload automatically only if the undo stack is empty, otherwise ask. It is still one policy switch. P-1 and D9(b) remain with the owner.

**Next, awaiting your word**
- The branch `spike/tool-01` and the workflow stay on the remote. The branch can't be deleted through the proxy.
- If you want the repeat run, I can re-run via `gh api` on the same SHA. I did nothing further.
- I can start SPK-SHELL-01 on top of this project, using Nila's §16 numbers.
