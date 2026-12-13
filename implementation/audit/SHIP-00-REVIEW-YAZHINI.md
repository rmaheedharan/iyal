# Yazhini review: PR #5 (TESTBUILD-001) and PR #6 (M0-SHIP-01). Round 1 (SHIP-DAILY-001)

Reviewed: origin/m0/ship-00-test-build @ 8866af2 and origin/m0/ship-01-skeleton @ e4e12c5, each compared with origin/main.
Nothing here is exploit-level, so there is no private note in iyal-security.

---

## PR #5 m0/ship-00-test-build: APPROVE WITH FOLLOW-UPS

Checked and fine:
- Trigger is `pull_request`, not `pull_request_target`. Workflow `permissions: contents: read` is unchanged, and no secrets are used. A fork PR builds with a read-only token, so untrusted code gets no extra rights.
- `actions/upload-artifact` is pinned to the same full SHA as the existing xcresult upload (cf430e0, v7.0.2).
- The zip step runs only after build+test and the codesign check succeed (no `if: always()`), so a failed build is not published.
- The artifact is the ad-hoc signed Debug `IYAL.app` only. It comes from `$RUNNER_TEMP`, so the checkout stays clean. It contains no credentials or private data. It does contain runner build paths and debug symbols, which is fine for a public repo.
- The README does not tell users to run `xattr -cr`, turn off Gatekeeper, or use `spctl --master-disable`. It uses the normal per-app "Open Anyway" path.

Blockers: none.

Follow-ups:
1. (Medium, supply-chain hygiene) In a public repo, fork-PR runs also upload `iyal-app-<sha>`, and the README asks testers to bypass Gatekeeper for whatever they download. Add one README line: "Download only from runs on `main` or an `m0/*` branch of rmaheedharan/iyal, never from a fork PR run." Optionally, gate the upload step with `if: github.event_name == 'push' || github.event.pull_request.head.repo.full_name == github.repository`.
2. (Low, reliability) Re-running the job in the same run can fail on an artifact name conflict, because the name `iyal-app-<short sha>` has no run attempt in it. Add `-${{ github.run_attempt }}` or set `overwrite: true`.
3. (Low, accuracy) Since macOS 15, right-click > Open no longer bypasses Gatekeeper. Make System Settings > Privacy & Security > "Open Anyway" the main instruction. Also state that the build is arm64-only and needs a recent macOS.
4. (Low) The Debug build may carry `get-task-allow`, which lets a debugger attach. That is fine for a test build. Note it in the README ("test build, not for real documents you cannot afford to lose") and do not reuse this artifact as a release.
5. (Low) The upload happens before the "fail on skipped/zero tests" summary step, so a run with zero tests can still publish a build. Move the upload after that step if it matters.

---

## PR #6 m0/ship-01-skeleton: CHANGES REQUIRED (one small blocker)

Checked and fine:
- **Non-UTF-8:** `WorkspaceFiles.read` uses `String(contentsOf:encoding: .utf8)`, which throws on invalid UTF-8. When it throws, `select` shows an error and does not set `selection`, so the file can never be saved and its bytes are never touched. **No data loss on non-UTF-8.**
- **Opening does not write:** saving requires `isEdited`, so opening and selecting a file never rewrites it (AC-WORK-002).
- **Atomic save:** `Data.write(.atomic)` writes a complete temp file and then renames it over the target. A crash leaves either the old file or the new one, never a partial file. If the save fails, `savedText` is not updated, so the edits stay marked as unsaved.
- **Temp file location:** In a sandboxed app (and this app is sandboxed), Foundation puts the atomic-write temp file in the `NSItemReplacementDirectory` for the target volume, which is outside the workspace. A crash mid-save leaves the leftover there, not in the workspace. `testSaveLeavesNoExtraFiles` covers the success path, and its enumerator includes hidden files. See follow-up 4 for edge cases.
- **Symlinks:** `FileManager.enumerator` does not descend into symlinked directories. `isRegularFileKey` is read from lstat, so file symlinks are excluded from the list. No listed file points outside the folder. An atomic rename replaces the directory entry and does not write through a link. A TOCTOU swap would need local write access inside the user-selected folder, and the sandbox limits it to that scope.
- **Entitlements:** only `app-sandbox` and `files.user-selected.read-write`. There is no network entitlement.
- **Persistence:** nothing is saved anywhere (no bookmarks, no state), so the workspace gets no app files. Calls to `startAccessingSecurityScopedResource` are balanced on the next open.

### Blocker B1: Open Folder silently throws away unsaved edits
- File: `Apps/macOS/IYAL/WorkspaceModel.swift:23-32` (`open(folder:)`).
- Failure: the user edits a file and presses Cmd-O to pick a folder. `open` sets `text = ""` and `selection = nil` without checking `isEdited`, so the typed work is lost with no warning. `select(_:)` already guards this case. `open` does not.
- Exact fix: make the first line of `open(folder:)` the same guard that `select` uses:
  ```swift
  if isEdited { errorMessage = "Save (\u{2318}S) before opening another folder."; return }
  ```
  Better: also check `model.isEdited` in `presentOpenFolderPanel` before showing the panel. Add one unit test: set `text` on a selected file, call `open(folder:)`, and assert that `text` and `selection` are unchanged.

### Follow-ups
1. (High, AC-WORK-006, not claimed by this PR) Save does not check for external changes. If git, the terminal or another editor changes the file while it is open, Cmd-S overwrites those changes with no warning. Before writing, compare the modification date and size (or a hash) captured at read time, and show reload/overwrite. This must be done before AC-WORK-006 is claimed.
2. (Medium) Closing the window or quitting with unsaved edits discards them with no prompt (no `NSDocument` and no `isDocumentEdited` handling). Add a close/quit confirmation or autosave. This is related to the abnormal-termination recovery AC.
3. (Medium, resource) Both the full recursive scan (`listMarkdownFiles`) and the full-file read run synchronously on the main actor. A huge folder (a home folder, node_modules) or a multi-hundred-MB `.md` file will hang the UI, and a huge file loaded into `TextEditor` can exhaust memory. Move the scan off the main actor, cap the number of entries, and refuse files above a size limit (for example 10 MB) with a message.
4. (Medium, workspace isolation) Make the temp location explicit instead of relying on Foundation internals. If `.itemReplacementDirectory` is unavailable, Foundation falls back to a hidden sibling temp file in the same folder, which a crash would leave inside the workspace. On a non-boot volume, the replacement directory is `<volume>/.TemporaryItems`, which is inside the workspace if the user opens the volume root. Use `FileManager.url(for: .itemReplacementDirectory, appropriateFor:)` plus `replaceItemAt` (or `rename`) yourself, and test it in a temp folder.
5. (Low, fidelity) The UTF-8 BOM and CRLF line endings may not round-trip: the String decode drops the BOM, and line-ending handling inside `TextEditor` is unverified. Add tests that a BOM file and a CRLF file are saved byte-identical when only one character changes.
6. (Low) Atomic replace gives the file a new inode: hard links are broken, and xattrs/Finder tags/ACLs are lost (permissions are kept). Document this or use `replaceItemAt`, which keeps more metadata.
7. (Low) `_ = folder.startAccessingSecurityScopedResource()` ignores the result, so a later `stop` call can be unbalanced. Store the Bool and call `stop` only if `start` returned true.
