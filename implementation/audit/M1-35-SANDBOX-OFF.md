# M1-35: App Sandbox OFF for the direct-download build (SBX-OFF-001)

Owner: Aravind. Review: Yazhini and Vignesh (security default change). The owner also approves the PR (CODEOWNERS on `spec/`, and the change goes to `main` only by the owner).
IDs: M1-35, SBX-OFF-001, D-06, ADR-005, XC-EXC-001, ENT-BOOKMARK-001, AC-WORK-008, AC-WORK-009, AC-WORK-004 (test change).
Why now: the real terminal needs it. PR #63 (SPK-TERM) showed that with the sandbox ON the shell gets no Ctrl-C and no resize. The SPK-SBX spike showed that with the sandbox ON every file IYAL saves gets a quarantine mark, so saved scripts cannot run.

## 1. What changed

| File | Change | Gate finding | Approval |
|---|---|---|---|
| `Apps/macOS/IYAL.xcodeproj/project.pbxproj` | App target, Debug and Release: `ENABLE_APP_SANDBOX = YES` becomes `NO`. Nothing else. | 2 x S-XC-004 (state) | `APPR-SBX-OFF-001-01`, `-02` |
| `Apps/macOS/IYAL/IYAL.entitlements` | Now an empty dictionary. Removed: `app-sandbox`, `files.user-selected.read-write`, `files.bookmarks.app-scope`. The last two only work inside the sandbox. | 1 x S-XC-004 (change: sandbox entitlement removed) | `APPR-SBX-OFF-001-03` |
| `spec/approvals.toml` | The three approvals above, `decision_log_ref = "SBX-OFF-001"`. | | owner review |

Unchanged on purpose: hardened runtime stays ON in every configuration (`ENABLE_HARDENED_RUNTIME = YES`, `OTHER_CODE_SIGN_FLAGS = "-o runtime"`), ad-hoc signing (D-07b), `CODE_SIGN_ENTITLEMENTS` still points to the same file, and no entitlement that weakens the hardened runtime is added (no `disable-library-validation`, `allow-dyld-environment-variables`, `allow-jit`, `allow-unsigned-executable-memory`, `get-task-allow`, `automation.apple-events`). The XC-REAL-001 approvals are untouched and still match.

## 2. What the app can reach without the sandbox (for the review)

| Area | With the sandbox (before) | Without the sandbox (now) | What still protects the user |
|---|---|---|---|
| Files | Only folders the user picked, through bookmarks | Every file the user's account can reach | App rules in section 3; macOS privacy prompts (TCC) still guard Desktop, Documents, Downloads, iCloud Drive, removable and network volumes |
| Network | OS refused every connection (no network entitlement) | Not refused by the OS | IYAL has no network code today; the offline test checks the core workflow (section 5) |
| Child processes (terminal) | Inherit the sandbox: no Ctrl-C, no resize, no `~/.zshrc` tools, saved scripts blocked | Run with the user's own rights, like Terminal.app | This is the product requirement (FR-TERM, ADR-005). CORE-T1 must add the PTY rules: scrubbed environment allow-list, no provider secrets, close-on-exec on app descriptors (YZ-14, VG-11.5) |
| App state | Inside the container `~/Library/Containers/io.github.rmaheedharan.iyal/…` | `~/Library/Application Support/io.github.rmaheedharan.iyal/` and the app's normal preferences | Still app-owned OS storage, never in the workspace (AC-WORK-008, 009, 010) |
| Other apps, camera, microphone, Apple Events | Blocked | Still blocked by the hardened runtime: no such entitlement and no usage strings | Hardened runtime, library validation ON |
| Saved files | Quarantine mark added to every write | No mark (SPK-SBX, sandbox-OFF column) | — |

## 3. Rules that replace the OS boundary (no code change in this PR; they already exist or are owned by later tasks)

1. **Touch only folders the user opens.** All file work goes through `WorkspaceFiles` / `WorkspacePath`. Links to a place outside the open folder, and dangling links, are refused for open, save and file operations (`linkOutsideWorkspace`, SYMLINK-001, Yazhini PR 22 Y1). The staging folder for safe save is app-owned and outside the workspace. New features must use the same path checks; a reviewer rejects any new direct `FileManager` access to a user path that skips them.
2. **App state only in app-owned storage.** `WorkspaceBookmarkStore.appStorageDirectory` already adds the bundle id folder, so without the container the record goes to `Application Support/io.github.rmaheedharan.iyal/`, never to the bare `Application Support` folder and never to the workspace.
3. **Terminal and AI.** The terminal shell is a real shell and can reach what the user can (that is the requirement, and the reason for SBX-OFF-001). What stays limited to the opened workspace is IYAL's own handling: the shell starts in the workspace folder, IYAL itself reads or writes files for terminal or AI features only inside the workspace, and the AI assistant never gets terminal input or output unless the user sends it (AC-TERM-017, AI invariants). CORE-T1 and M5 carry this as review conditions.
4. **No Full Disk Access request, ever** (ADR-005).
5. **A sandboxed build stays possible.** To go back: set `ENABLE_APP_SANDBOX = YES` in the two app configurations and put the three removed keys back into `IYAL.entitlements`; this needs new owner approvals. The security-scoped bookmark code is kept for this reason (section 4).

## 4. ENT-BOOKMARK-001: what happens to it

Team decision M1-35-ENT-001 (PROPOSED in `project/DECISION_LOG.md`; accepted when the reviewers approve this PR): the `files.bookmarks.app-scope` entitlement is removed, because without the sandbox it has no effect. The code keeps making and reading **security-scoped** bookmarks (`BookmarkCoder.securityScoped`), because macOS supports them outside the sandbox, they follow a moved folder, and they keep the sandboxed path open. The renamed test `testSecurityScopedBookmarkWorksInAppWithoutSandbox` proves on the macOS runner that they still work in the unsandboxed app.

Known one-time effect: the Open Recent list and "reopen the last folder" of an earlier (sandboxed) test build lived inside the container. The unsandboxed app reads its own record outside the container, so that list starts empty once. No document or user file is affected. No migration is added (only test builds exist).

## 5. Test changes (for Iniya and the reviewers)

| Test | Before | Now | Why |
|---|---|---|---|
| `OfflineCoreOperationTests.testSandboxedAppHasNoNetworkEntitlement` | Host must be sandboxed; no network entitlement | Renamed `testAppHasNoSandboxAndNoNetworkEntitlement`: host must NOT be sandboxed (proves SBX-OFF-001 is really in the build CI runs); still no network entitlement | The decision changed the expected state |
| `OfflineCoreOperationTests.testOSRefusesNetworkForThisProcess` | The sandbox refuses connect() | **Removed** | Without the sandbox the OS no longer refuses the network, so the behaviour it checked no longer exists by owner decision. This is a loss of evidence for AC-WORK-004, not a fix: follow-up M1-35-F1. AC-WORK-004 stays `planned`. |
| `OfflineCoreOperationTests.testCoreWorkflowWorksOfflineWithNoNetworkCall` | Layer 3 | Unchanged code; now the main evidence, with the known limits written in the file header | — |
| `WorkspaceBookmarkStoreTests.testSecurityScopedBookmarkWorksInSandboxedApp` | Host must be sandboxed | Renamed `testSecurityScopedBookmarkWorksInAppWithoutSandbox`: host must NOT be sandboxed; same bookmark checks | Section 4 |
| `spec/tests.toml` | Old case names | New case names; the removed case is taken out | Catalogue must match (V-TST-009) |

The D-17 allow-list item `com.apple.quarantine` is **not** changed here (Iniya owns that file): follow-up M1-35-F2.

## 6. Follow-ups (not in this PR)

- **M1-35-F1 (Iniya; Yazhini):** an OS-level offline check again for AC-WORK-004, now that the sandbox does not give one. For example a CI step that runs `OfflineCoreOperationTests` with outgoing traffic blocked on the runner, or a no-network test host. Until then the core-workflow check is the only evidence.
- **M1-35-F2 (Iniya; Yazhini):** after the first green Mac CI run on this change shows no quarantine mark on saved files, remove `com.apple.quarantine` from the D-17 allow-list (its own comment says so) and update `testAllowListHoldsOnlyTheApprovedItems`.
- **M1-35-F3 (Aravind; Yazhini):** the CI step "Verify signature, hardened runtime and entitlements" should also fail if the built app (Debug and the Release download) has the `app-sandbox` entitlement, and its step name should stop saying "sandbox".
- **M1-35-F4 (Iniya; owner Mac only if a runner cannot):** with the ad-hoc test build, open a folder inside Documents or Desktop, quit and relaunch: check whether macOS shows a privacy prompt and whether it comes back after each new build (TCC grants follow the code signature, and ad-hoc signatures change every build).
- **M1-35-F5 (owner, through Arul):** ADR-005 asks for Developer ID signing and notarization before a build leaves CI. That is not possible on the free Apple account (D-07b), and test downloads and releases already leave CI ad-hoc signed under TESTBUILD-001 and RELEASE-001. With the sandbox now OFF, confirm that this stays acceptable until the paid program is chosen.

## 7. First Mac CI run (run 50576646340, head 50d2520)

144 passed, 3 failed. The three failures had one cause: without the sandbox the temporary folder is `/var/folders/…`, and `/var` is a link to `/private/var`. Inside the sandbox container there was no link. IYAL compares real paths (SYMLINK-001), and these three tests built the expected path from the linked one: `NewMarkdownFileTests.testTargetFolderFollowsTheRow`, `WorkspaceFilesTests.testNewMarkdownFileIsEmptyAndTheOnlyChange`, `WorkspaceModelTests.testSwitchAsksAndCancelKeepsEverything`. Fix: those test files now make their folders under the real temporary path (`FileManager.realTemporaryDirectory`, in `WorkspaceFilesTests.swift`). No assertion changed. The sandbox-related tests (section 5) passed in that run.
Note for review (not changed here): when a folder is opened through a linked path, `WorkspaceFileOperations.newMarkdownFile` returns a URL under the linked path while the listing uses the real path. That was already true before (any linked folder); follow-up M1-35-F6 (Karthik) to decide one form.
