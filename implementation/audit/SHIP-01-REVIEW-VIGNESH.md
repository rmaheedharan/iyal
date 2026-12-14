# Review: PR #6, SHIP-01 walking skeleton (Open Folder / sidebar / editor / Save)
Reviewer: Vignesh (correctness, architecture). Round 1 of at most 2 (SHIP-DAILY-001).
Head reviewed: e4e12c51e8acea10ac1455f435786dbee9f73693 (origin/m0/ship-01-skeleton vs origin/main)
CI for that SHA (REST check-runs): macos-build-and-test success, macos-tsan success, g8 success; gate-parity / quality-gate were still running when I looked.

## Verdict: CHANGES REQUIRED (one small blocker; everything else is a follow-up)

## Blocker

### B1. ⌘O silently throws away unsaved edits (data loss)
- File: Apps/macOS/IYAL/WorkspaceModel.swift, `open(folder:)` (lines ~23-32 of the new file); the caller is `presentOpenFolderPanel` in WorkspaceView.swift.
- Evidence: `select(_:)` refuses to switch files when `isEdited`, but `open(folder:)` has no such check. It sets `text = ""` and `savedText = ""` straight away. Repro: open a folder, select a file, type, press ⌘O, pick any folder (even the same one). The edits are gone with no prompt.
- Impact: the user loses typed content. The invariant this PR itself sets up (do not switch files while edited) can be bypassed.
- Acceptance: AC-DOC-006 (edit then save then reopen keeps content), AC-WORK-004 (edit/save).
- Fix (one line, same pattern as `select`): at the top of `open(folder:)` add
  ```swift
  if isEdited { errorMessage = "Save (\u{2318}S) before opening another folder."; return }
  ```
  It is better to also check `model.isEdited` in `presentOpenFolderPanel` before `runModal()`, so the panel never opens. Add one model-level test (see F3) that proves `open` is refused while edited.

## Follow-ups (numbered, non-blocking)

1. **Quit or window close with unsaved edits loses data.** Nothing hooks into `applicationShouldTerminate` or window close. Add an `NSApplicationDelegateAdaptor` that prompts or refuses termination while `isEdited`, or move to a real document/autosave model. Do this before the editor feature ships. (AC-DOC-006)
2. **Safe-save semantics.** `Data.write(.atomic)` replaces the inode. That drops xattrs, Finder tags and possibly ACLs/permissions, and it breaks hard links. A crash mid-write can also leave a temporary sibling in the workspace. Switch to `FileManager.replaceItemAt(_:withItemAt:)` with a temp file from `url(for: .itemReplacementDirectory, ...)`, wrapped in `NSFileCoordinator`. The coordinator is also needed for file watching (AC-WORK-006). The comment "no extra file remains on success or failure" overstates things: it does not hold for a crash.
3. **WorkspaceModel has no tests.** The edited flag, the select-while-edited guard, read-failure handling (selection unchanged, errorMessage set), save-failure handling (savedText unchanged, still edited) and B1 are all untested. Add `@MainActor` XCTest cases against a temp folder. Currently only WorkspaceFiles is covered.
4. **Security scope bookkeeping.** `startAccessingSecurityScopedResource()` is called and its result ignored, but `stop` is always called on the previous root. Only call stop when start returned true. Persisting a bookmark for reopen (AC-WORK-003 permission model) belongs in app-owned storage. That is future work.
5. **Listing runs synchronously on the main actor.** For large repos, `listMarkdownFiles` in `open(folder:)` blocks the UI. Move it to a detached task or a nonisolated async function and hand the result back to the main actor. Tie this to the file-watching work. Enumerator errors are also dropped silently (`errorHandler` is nil). Surface them or at least count them.
6. **Single shared model for every window.** `@State` in `IYALApp` is shared by all `WindowGroup` windows (for example the tab bar "+" button). Two windows would mirror one document. Use `Window` (single instance) for now, or create one model per window scene.
7. **Acceptance claims.** The tests.toml mapping (AC-WORK-002, AC-DOC-006) is fine as partial evidence. However: AC-WORK-002 says "without rewriting their contents", and no test asserts that listing/opening leaves bytes and mtimes unchanged. Add that assertion. AC-DOC-006 is a WorkspaceFiles round-trip only, not edit, close and reopen through the model. AC-WORK-003 and AC-WORK-004 appear only in source comments, have no test evidence, and are correctly absent from tests.toml. Label the comments "partial / not yet evidenced" so nobody counts them as met. AC-WORK-004 (offline) needs an explicit no-network check later.
8. **Edited detection is an O(n) full-string compare on every render.** Fine for a skeleton. The editor feature should switch to a change counter or undo-manager-based dirty tracking.
9. **Encoding/line endings.** Non-UTF-8 files fail with an alert, which is good (no lossy decode). Add tests that a UTF-8 BOM and CRLF survive an open/save round trip byte for byte (AC-DOC-007 adjacent).
10. **Testability seam for the next features.** `WorkspaceFiles` is a static enum over `FileManager.default`. Before file watching, introduce a small protocol or struct for file I/O so the model can be tested with injected failures.

## Checked and fine
- pbxproj: 4 new PBXFileReference IDs (…1021-1024) and 4 PBXBuildFile IDs (…2021-2024) are unique and consistent. The 3 app sources are in the IYAL group and the app Sources phase. The test file is in the IYALTests group and the test Sources phase. Nothing was added to the UI-test target. CI build passed.
- Concurrency: the model is `@MainActor @Observable`, `presentOpenFolderPanel` is `@MainActor`, `WorkspaceFile` is `Sendable`, and `WorkspaceFiles` is nonisolated and pure. TSan job is green. No races found.
- Sandbox entitlement `files.user-selected.read-write` matches NSOpenPanel use (AC-WORK-003). Nothing is written into the workspace except the saved file (product invariant).
- Read and save failures surface as alerts, keep the prior state, and do not clear `savedText`, so the document stays marked Edited after a failed save. This is correct.
- Window title is still "IYAL" with no folder open, so the existing APP-SHELL-002 UI test still holds.
- Symlinked .md files are excluded (isRegularFile is false for links), which avoids saving through a link.
