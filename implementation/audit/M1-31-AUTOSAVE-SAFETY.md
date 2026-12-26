# M1-31: Autosave safety note

**Author:** Yazhini (safety review of the plan, no code changed). **Date:** 2026-12-26. **For:** M1-24a (Karthik), M1-24c (Iniya), second reader Vignesh.
**Read:** `UXC-AUTOSAVE-01`, AC-DOC-010 (new wording, AC-DOC010-001), AUTOSAVE-001, EXTCHG-DIRTY-001, READONLY-SAVE-001, SYMLINK-001, and today's `WorkspaceModel.save()`, `WorkspaceFiles.save(...)` and `SafeSave`.
**Result:** the plan is safe to build **if the 3 gaps in section 2 are closed in M1-24a**. The rest is covered by the contract.

## 1. What is already safe

| Risk | Why it holds today |
|---|---|
| Corrupt or half-written file | `SafeSave` stages, fsyncs, then swaps. A failure leaves the old file. AC-NFR-004 fault injection already has a seam (`SafeSave` hook before the swap). |
| Overwriting a file another app changed | `save(..., expecting:)` compares the disk with the baseline twice, before the swap (SHIP-10-F3, F4). |
| Read-only file | `SafeSave` refuses with "The file is read-only." |
| Link outside the workspace | `WorkspacePath.resolve` refuses it, and checks again inside the coordinated block. |
| Engine says "saved" but disk differs | `confirmSaved` needs the read-back bytes to match. |
| No recovery copy | Nothing new is written outside the user's file. Keep it so (check S12). |

## 2. Gaps M1-24a must close (blocking for M1-24a, not for this note)

**G1. Marked text is committed by the save path.** `WorkspaceModel.save()` starts with `commitPendingEdit?()`. In the editor that ends in `unmarkText()`, which **commits** the Tamil or IME composition. If the autosave timer calls `save()`, it would force-commit half-written input every 2 seconds. This breaks T03 and AC-DOC-010 ("never writes unfinished input-method text"). Autosave must ask `hasMarkedText()` first and wait, and must not call `commitPendingEdit`. Only the explicit flush before a losing action may wait for the user's commit (never force it). Needs a small, read-only "is composing" signal from the editor to the model.

**G2. A missing file is put back.** `SafeSave` doc step 6: "A file that was already missing when the save started is put back." That is right for manual Save, but for autosave it would re-create a file the user (or `git checkout`, or Finder) deleted or moved. This breaks B03. Autosave needs a mode "write only if the file exists", checked inside the coordinated block (not only by the file watcher, which can be late). Same for a file that vanished during the save: no re-create.

**G3. Baseline and retry rules.** Autosave must always pass the real `diskBaseline` as `expecting`, never refresh it on its own. After `changedOnDisk`, `deleted`, read-only or `notAFile`, it must **stop** (no retry timer) until the user acts (Keep My Version, Reload, the file coming back) or the file watcher shows the state is clear. Only a plain failed write (B05) retries (10 s, then every 30 s). `notVerified` (bytes written, check failed) must take `written` as the new baseline, as manual Save does, or the next retry will report a false "changed on disk".

## 3. Loss bound: wording check (AC-DOC-010)

The wording "at most 10 seconds of typing plus the time of one save" is correct **for a healthy save path**. It is not true while autosave is blocked or failing, while marked text is open, or on a slow volume where one save takes long. This is by design (the file must not be damaged and user input must not be cut), and the banner and `— Edited` mark show it. Two things to keep honest:

- UXC T01 says "at the latest 10 seconds", T03 says the timer waits for marked text. Read together: the 10 s bound applies while no blocked state or open composition exists. Tests (S04) must state that.
- A network or slow volume can make one save much longer than "well under 1 second". The note is not a defect; the test for the bound must use a fast local temp folder and a clock, not wall time.

Non-blocking: Kaviya may add "while autosave is not blocked" to the UXC wording. The AC text itself needs no change.

## 4. Other risks (non-blocking, record only)

- **More saves, more exposure to known limits.** A hard link is split by the swap (known limit in `SafeSave`). Autosave makes this happen sooner, on a file the user did not save on purpose. Follow-up: refuse or warn on a file with more than one link (link count above 1).
- **Git and sync folders.** An autosave changes the file mid-sentence under a watcher or a sync tool. Accepted by AUTOSAVE-001. The off switch is the answer.
- **Nothing to write.** T07 (no write when unchanged) protects the modification time and Git status. It must compare to the last written bytes, not only to a flag.
- **Quit and sleep.** `saveForQuit` and the sleep and background flush run on the main actor; they must wait for the composition rule (G1) and must not hang the quit. A hung save follows C18.
- **Privacy.** Autosave adds no log lines with file content or paths in release builds, no telemetry, and no network.

## 5. Safety checks (testable)

Each check names the test level. **U** = unit with injected clock and fake `SafeSave` hooks, **F** = fault injection (AC-NFR-004), **I** = UI (M1-24c), **R** = code review.

| ID | Check | Level |
|---|---|---|
| S01 | Edit, then 2 s of quiet: exactly one write. Edit every 1 s for 25 s: writes at 10 s and 20 s (longest wait), none between. | U |
| S02 | Worst case loss: edit at t=0, keep typing, block the save path. Healthy path: the last edit not on disk is never older than 10 s plus the save time. | U |
| S03 | No edit, or edit then undo to the disk text: **no write**, modification time unchanged (T07, E04). | U |
| S04 | While marked text is open: no write at 2 s, 10 s or 60 s. After commit: the write runs, and the file never holds the composing text. The 10 s bound is tested only without a composition. | U, I |
| S05 | Autosave does **not** call `commitPendingEdit` or `unmarkText`. A flush before a losing action waits for the user's commit and never forces it. | U, R |
| S06 | Disk changed by another process after open: autosave writes nothing, banner of B02 shows, no retry timer runs. Keep My Version then resumes. Reload asks first. | U, I |
| S07 | Disk changes in the short gap after the autosave starts (use the `SafeSave` hook before the swap): nothing is written, `changedOnDisk` is shown, the other version is intact. | F |
| S08 | Read-only file (`chmod 444`): no write, no retry loop, B01 banner, edits stay. | U, I |
| S09 | Link to a file outside the workspace, and a link changed during the save: no write through the link. Same text as manual Save. | U, F |
| S10 | File deleted or moved while edited: autosave does **not** re-create it (G2), B03 banner. File deleted during the save: still not re-created. | U, F |
| S11 | No selected file, or a folder or non-Markdown file selected: autosave never writes and never creates a file. | U |
| S12 | After a full autosave run in a temp workspace: the folder holds only the user's files. No new file, folder or `.gitignore` entry. Nothing new in app storage that holds document text (no recovery copy). | U, R |
| S13 | Fault injection at 3 points (before the swap, during staging, after the swap): the file is exactly the old bytes or exactly the new bytes, never a mix, never truncated. The staged copy is removed. `confirmSaved` is not called on failure. | F |
| S14 | Failed write (disk full, no permission): edits stay, `— Edited` stays, retry at 10 s then every 30 s, banner clears on the first success. After `notVerified`, the baseline is the written bytes (G3). | U |
| S15 | Autosave and Cmd+S at the same time, or two timers: only one save runs at a time; the second sees the new baseline and does nothing. | U |
| S16 | Undo stack and selection are the same before and after an autosave. Cursor, scroll and focus do not move (T04, T06). | U, I |
| S17 | Switch file, close window, quit while an autosave is running: the action waits for it, then flushes once. A failed flush shows the sheet of L02 and the action stops. | I |
| S18 | Setting off: no timer, no write, dot and sheet as UXC-EDIT-01. Turning off with an edit pending keeps the edit. The setting is stored in app preferences, never in the workspace. | U, I |
| S19 | Kill the app (force quit) after the pause, during typing, and during a save: the file opens, is valid UTF-8, and holds the edits up to the last completed autosave. No recovery screen appears. | I (M1-24c) |
| S20 | No log line, error text or banner shows document content; paths shown are the user's own file name only. | R |

## 6. Hand-off

- **M1-24a (Karthik):** close G1 to G3, then build S01 to S16 and S18 as unit and fault tests. M1-24a may start now.
- **M1-24c (Iniya):** S17 and S19, and the UI side of S04, S06, S08, S16, S18. She does not change AC-DOC-010.
- **Follow-ups (new tasks, not blocking):** hard-link refusal (section 4); add "while autosave is not blocked" to UXC T01 (Kaviya).
- **Review:** Vignesh reads this note against the code paths named above. No owner decision is needed.
