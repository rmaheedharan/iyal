# UXC-AUTOSAVE-01: Autosave into the file

**Author:** Nila (UX). **Status:** DRAFT for M1-24 (Karthik, model; Aravind, window and sheet), M1-31 (Yazhini, safety review), Iniya (testability). **Date:** 2026-12-26.
**Task:** M1-30. **Feeds:** M1-24, M1-31.
**Traceability only (no AC changed):** FR-WS-005, AC-DOC-006, AC-DOC-010, AC-WORK-006. Decisions applied: AUTOSAVE-001 (owner, 2026-12-19), UNSAVED-DEFAULT-001, EXTCHG-DIRTY-001, READONLY-SAVE-001, SYMLINK-001.
**Changes in part:** UXC-EDIT-01 (Edited mark, sheet). Items it replaces are listed in section 8.

## 0. Read first

- This is a **UX contract**, not an acceptance specification. It adds, removes or changes no acceptance criterion. A failing `UXC-AUTOSAVE-01-xxx` item is a design defect.
- IYAL saves **straight into the file** after a short pause. There is no recovery copy (AUTOSAVE-001). Every autosave goes through the safe-save path, so a failed or refused save never damages the file.
- Apple HIG evidence (read from developer.apple.com, "File management", 2026-12-26):
  1. "In general, avoid making people take an explicit action to save their work. Instead, automatically perform periodic saves while they're editing and when they close a file or switch to another app." This is the base of sections 2 and 3.
  2. "When autosaving is on, showing a dot [on the close button] ... is confusing, because it implies that people need to take action to avoid losing their work." So with autosave on, **no dot**. (UXC-EDIT-01-E01 used the dot; this contract removes it for autosave on.)
  3. "Regardless of autosave status, you can append 'Edited' to the document's title ... but be sure to remove this suffix as soon as autosave occurs or when people explicitly save their work." This is the Edited rule in section 2.
  4. When autosave is off, "show that a document has unsaved changes and present a save dialog when people choose to close the document, quit your app, log out, or restart." This is section 7.
- HIG sheets and alerts facts (document-modal sheet, Save / Don't Save / Cancel) stay as in UXC-EDIT-01.
- **No material native UX departure.** This is the standard macOS autosave behaviour (TextEdit, Pages). Two small gaps against those apps are listed in section 9 for the owner to know.
- Nothing here writes into the workspace except the user's own file.

## 1. Terms

- **Pause:** `2 seconds` after the last edit. Each new edit restarts the timer.
- **Longest wait:** `10 seconds` after the first unsaved edit, even if the user keeps typing. At that point the autosave runs without waiting for a pause.
- **Most text that can be lost** (crash, power loss, kill): the edits of the last `10 seconds` plus the time of one save (normally well under 1 second). Typing in a normal pause loses at most the last 2 seconds.
- **Edited:** same meaning as UXC-EDIT-01 section 1 (the text differs from what is on disk). Autosave makes the document not edited.
- **Blocked:** autosave may not write now. Blocked states are in section 5.
- **Flush:** an autosave that runs at once, without waiting for the pause.

## 2. Edited mark and Saved state (`-E`)

The "Saved" state is the **absence** of the mark. There is no "Saved" label, no "Saving…" text, no toolbar badge. Saving is silent, as in other Mac apps.

| ID | Statement | Test |
|---|---|---|
| UXC-AUTOSAVE-01-E01 | With autosave on, an edit changes the title to `<name> — Edited`. The close button shows **no dot** and the Window menu shows no dot. | UI (title); MAN (dot) |
| UXC-AUTOSAVE-01-E02 | When the autosave finishes, `— Edited` is removed from the title at once. A save that takes under 1 second shows no flicker beyond the title text change. | UI, UNIT |
| UXC-AUTOSAVE-01-E03 | While the user keeps typing, the mark stays on until a save finishes. A save that finishes while the user is typing clears the mark, and the next keystroke sets it again. | UI |
| UXC-AUTOSAVE-01-E04 | Typing then undoing back to the on-disk text clears the mark and cancels the pending autosave (nothing is written). **Race:** if the undo reaches the on-disk text while a save is running, the save result is what is on disk; the mark is set again against that result (the text now differs from disk), and one more autosave follows. | UI, UNIT |
| UXC-AUTOSAVE-01-E05 | The mark is text in the title. VoiceOver reads it as part of the window title. No sound and no VoiceOver announcement is made for each autosave. | MAN (VoiceOver) |
| UXC-AUTOSAVE-01-E06 | A **blocked or failed** autosave leaves `— Edited` on and shows the matching banner (section 5). The mark staying on is the user's signal that the work is not on disk. | UI |

## 3. When autosave runs (`-T`)

| ID | Statement | Test |
|---|---|---|
| UXC-AUTOSAVE-01-T01 | Autosave runs 2 seconds after the last edit, and at the latest 10 seconds after the first unsaved edit. | UNIT (clock injected), UI |
| UXC-AUTOSAVE-01-T02 | A flush runs before every losing action (switch file, close window, open folder, quit), when the app goes to the background (Cmd+Tab, another app active), and when the window is minimised or the Mac sleeps. | UI, UNIT |
| UXC-AUTOSAVE-01-T03 | **Marked text.** While input-method text is uncommitted (Tamil, Japanese, Chinese, dead keys), the timer waits. It restarts when the text is committed. On close or quit, if marked text is still open, the editor **commits it first** (as if the user pressed the commit key), then the flush runs; the user's typed text is kept, never dropped. The text on disk never contains half-composed input. | UI (IME fixture), UNIT |
| UXC-AUTOSAVE-01-T04 | **Undo is not touched.** An autosave does not clear, merge or break the undo stack. After an autosave the user can still undo past it. Undo then makes the document edited again and a new autosave follows. | UI, UNIT |
| UXC-AUTOSAVE-01-T05 | Cmd+S saves **now** (a flush) and is enabled only when the document is edited (UXC-EDIT-01-E04 stays). It gives the same result and the same errors as an autosave. | UI |
| UXC-AUTOSAVE-01-T06 | Autosave never moves the cursor, the selection or the scroll position, and never steals focus. It does not rewrite the editor text. | UI |
| UXC-AUTOSAVE-01-T07 | An autosave writes only if the text changed since the last write. Opening a file and not typing never writes the file (no modification-time change). | UNIT |

## 4. Closing, switching and quitting (`-L`)

With autosave on, the Save / Don't Save / Cancel sheet is **no longer the normal path**. The losing action flushes, and when the flush works the action just continues.

| ID | Statement | Test |
|---|---|---|
| UXC-AUTOSAVE-01-L01 | **Pick another file, close the window, open another folder, quit:** the app flushes first. If the flush succeeds (or nothing was edited), the action continues with **no sheet**. | UI |
| UXC-AUTOSAVE-01-L02 | If the flush is **blocked or fails**, the action stops and the sheet of UXC-EDIT-01 section 3 appears with the same title, message, buttons and keys (Return = Save, Esc = Cancel, Cmd+D = Don't Save, UNSAVED-DEFAULT-001). The sheet message adds one line: `Autosave could not save this document.` | UI |
| UXC-AUTOSAVE-01-L03 | On that sheet: **Save** tries again (a flush); on success the action continues, on failure the sheet closes, the action stops and the banner (section 5) stays. **Don't Save** throws away only the edits that are not on disk and continues; the file on disk is not touched. **Cancel** changes nothing. | UI, UNIT |
| UXC-AUTOSAVE-01-L04 | **Open Folder…:** the open panel still comes first (UXC-EDIT-01-L03). Cancelling the panel never flushes and never asks. | UI |
| UXC-AUTOSAVE-01-L05 | **Quit with more than one edited window:** flush each window. Only windows whose flush fails ask, one sheet at a time, window by window. Hung saves and logout follow C18, not this contract. | UI |
| UXC-AUTOSAVE-01-L06 | The unsaved-changes sheet is **never** shown for a document that is not edited, and never because of a normal pause (autosave on, healthy save path). | UI |

## 5. Blocked and failed autosave (`-B`)

Autosave must not interrupt typing. Blocked and failed states use the existing **banner** (inline above the editor, persistent, not a sheet), as the other file-state banners do. `— Edited` stays on in all of them. The banner text is plain and short; Aravind reuses the banner component of the deleted and external-change banners.

| ID | State | Autosave | Banner and actions | Test |
|---|---|---|---|---|
| UXC-AUTOSAVE-01-B01 | **Read-only file** (READONLY-SAVE-001), including a file that **turns read-only while open** | Never writes. No retry loop. If a Save-failed state (B05) was showing, retries stop and this banner replaces it (B07 order). | `The file is read-only. The file on disk was not changed.` Edits stay in the window. No permission change. | UI* |
| UXC-AUTOSAVE-01-B02 | **File changed on disk while edited** (EXTCHG-DIRTY-001, AC-WORK-006) | Stops. Never overwrites the other version. | The existing banner: **Keep My Version** or **Reload**. Keep My Version resumes autosave and the next write replaces the disk version (the user chose it). Reload first asks `Discard your changes?` with Cancel as default. | UI* |
| UXC-AUTOSAVE-01-B03 | **File deleted or moved while open** | Stops. Never re-creates the file by itself. | The existing deleted banner. Save is the user's choice (outside this contract). | UI* |
| UXC-AUTOSAVE-01-B04 | **Link target outside the workspace** (SYMLINK-001) | Never writes through the link. | Title `"<name>" can't be changed.` and message `This is a link to something outside the workspace. IYAL does not follow it.` (the text of UXC-FILEOPS-01-E05). | UI* |
| UXC-AUTOSAVE-01-B05 | **Save failed** (disk full, no permission, volume gone) | Tries again 10 seconds later, then every 30 seconds while the document stays edited. Edits stay in the window. | `The document "<name>" could not be saved. Your changes are still in the window.` plus the system reason in plain words. Button: **Try Again**. The banner clears at the first successful save. | UI*, UNIT |
| UXC-AUTOSAVE-01-B06 | **Brand-new file the user has not named** | Does not apply: New Markdown File creates a named file first (FILEOPS contract), so there is no unnamed document to autosave. | n/a | review |

- UXC-AUTOSAVE-01-B07: Only one banner at a time per window; the most serious wins (changed on disk, then deleted, then read-only, then save failed). A file that turns read-only while a save-failed banner shows moves to the read-only banner and stops the retries. A cleared state shows the next one. Test: UI.
- UXC-AUTOSAVE-01-B08: A failed or refused autosave never leaves the file half written (M1-31 and the fault-injection test for AC-NFR-004 own this). Test: UNIT.
- UXC-AUTOSAVE-01-B09: The banner is readable by VoiceOver when it appears, using the same announcement as the existing banners. Test: MAN.

## 6. Turning autosave off (`-O`)

| ID | Statement | Test |
|---|---|---|
| UXC-AUTOSAVE-01-O01 | Settings has one checkbox: `Save changes automatically` (on by default, AUTOSAVE-001). The Settings window is a placeholder today, so this is its first control. | UI |
| UXC-AUTOSAVE-01-O02 | The change takes effect at once, in every open window, and is kept between launches (app preference, never in the workspace). | UI, UNIT |
| UXC-AUTOSAVE-01-O03 | With the checkbox off, the old contract applies in full: no timer, the dot and `— Edited` show, Cmd+S saves, and the sheet appears before every losing action (UXC-EDIT-01 sections 2 to 4). This is also the "fast way to turn autosave off" asked for in M1-31. | UI |
| UXC-AUTOSAVE-01-O04 | Turning the checkbox off with an edit pending does not discard it. The document stays edited and the dot appears. Turning it on flushes at once. | UI |

## 7. Words (exact text)

- Title suffix: `<name> — Edited` (same as UXC-EDIT-01).
- Sheet: as UXC-EDIT-01 section 3, plus the second message line in L02.
- Save failed banner: `The document "<name>" could not be saved. Your changes are still in the window.` and the reason.
- Settings checkbox: `Save changes automatically`.
- Tamil strings for these are a localization task; the English text above is the source.

## 8. What this contract changes in UXC-EDIT-01

| UXC-EDIT-01 item | With autosave on | With autosave off (section 6) |
|---|---|---|
| E01 (title and dot) | Title only; no dot | As written |
| E02 (mark clears on save or undo) | Also clears on autosave | As written |
| E04 (Cmd+S only when edited) | Unchanged | Unchanged |
| S01, S02 (sheet for every losing action) | Sheet only if the flush is blocked or fails (L01, L02) | As written |
| S03 to S07, L01 to L05 | Same buttons, keys and sidebar rules, but reached only through L02 | As written |
| F01 to F03 (save error sheet) | Cmd+S keeps the sheet. Autosave uses the banner (B05), because a sheet would interrupt typing. | As written |

UXC-EDIT-01 section 0 ("interim model") gets a one-line pointer to this file. Its test IDs are not renumbered.

## 9. For the owner (information; one open question)

**ANSWERED 2026-12-26: option A (decision AC-DOC010-001).** Kaviya writes the new AC-DOC-010 wording in a follow-up task. The question as asked:

**Question (AC-DOC-010).** AC-DOC-010 says the app "offers recovery of unsaved work" after an abnormal termination. With autosave into the file there is no recovery copy and nothing to offer: after a crash the file simply holds the text up to the last autosave. Under this contract the most that can be lost is **10 seconds of typing**. The AC itself is **not changed here**; only the owner can approve a change. The options are on a decision card in the thread:
- **A (recommended): change the wording.** AC-DOC-010 becomes "Edits are saved into the file automatically; after an abnormal termination the file is valid and holds all edits up to the last autosave (at most 10 seconds lost); the file is never corrupted." No recovery screen.
- **B: keep the wording and add a tiny recovery copy** of only the unsaved last seconds in application storage (never in the workspace), offered on next launch. This goes against AUTOSAVE-001 ("no separate recovery copy") and adds the code and risk that choice avoided.

**Two small gaps against TextEdit and Pages** (not material departures, but the owner should know):
1. **No Versions / Revert To.** IYAL does not use the system document versions, so a user cannot go back to an older saved state after the app is closed. Undo works while the window is open. Git is the user's history for committed work.
2. **Files change while the user is typing.** A Markdown file in a Git folder can change on disk mid-sentence (noted in AUTOSAVE-001). The Settings checkbox in section 6 is the answer for users who do not want this.

## 10. Test summary

UNIT (clock injected): T01, T03, T04, T07, E02, E04, T02, L03, B05, B08, O02. UI: all others with `UI`. `UI*` needs a fixture made with `chmod`, a file edited from the test process, or a removed volume, in a temp folder outside any repository. MAN: E05, B09, dot check. Iniya owns the test files; this contract owns the wording.
