# UXC-QUIT-01: Quit while a save is hanging

**Author:** Nila (UX). **Status:** DRAFT for REL-1226-F1 (Karthik builds the timer and answers; Aravind shows the alert). **Date:** 2026-12-30.
**Traceability only (no AC changed):** FR-WS-005, AC-DOC-006, AC-DOC-010 (wording AC-DOC010-001). Decisions applied: AUTOSAVE-001, C18-QUIT-001, C18-QUIT-002, UNSAVED-DEFAULT-001.
**Not covered:** logout, restart, shutdown (C18-QUIT-002: no alert). A flush that *fails* (not hangs) uses the sheet of UXC-AUTOSAVE-01-L02.

## 0. Read first

- A UX contract, not an acceptance spec. A failing `UXC-QUIT-01-xxx` item is a design defect.
- Today the app waits for ever (`.terminateLater`). This contract adds a time limit, then asks.
- **Honest data rule.** AUTOSAVE-001 says there is no recovery copy. So the old C18 line "your changes are kept on this Mac" is **not true any more** and must not be shown. What is true: the **file** is never half written (safe save: it stays as it was, or it is fully new). The edits that are **not on disk yet** are only in the window. If the user quits anyway, those edits are lost.
- Because of that, the safe choices are Keep Waiting, Cancel Quit and **Save a Copy…** (owner chose to add it, 2026-12-30). Quit Anyway is the only choice that can lose typing, so it is never the default and its text says so.
- HIG evidence (UNVERIFIED: not read from developer.apple.com in this session; Aravind or Iniya to check against the live page): alerts say what happened and what will result from each button; the default button is the safe one; a destructive button is not the default; button names are verbs; Cancel sits next to the default; the system lays the buttons out, do not reorder by hand.

## 1. When it appears

| ID | Statement | Test |
|---|---|---|
| UXC-QUIT-01-T01 | Quit runs the normal flush first. If all saves end within the first wait (5 s local volume, 15 s network volume), the app quits with **no alert**. | UNIT, UI |
| UXC-QUIT-01-T02 | If a save is still running at the end of the first wait, **Alert 1** appears as a sheet on the front window (document-modal, warning style, app icon). The quit is still waiting. | UI |
| UXC-QUIT-01-T03 | Alert 1 stays until the user answers. After the **second wait** (another 15 s) with the save still running, the same alert changes to **Alert 2** in place (no new sheet, no flicker). | UI |
| UXC-QUIT-01-T04 | If every save ends while an alert shows, the alert closes by itself and the app quits. | UI, UNIT |
| UXC-QUIT-01-T05 | The alert never shows for a document that is not edited, and never for a normal quit. | UI |

## 2. Alert 1 (first wait ended)

- Title: `Saving "<name>" is taking a long time`
- Message: `The disk "<volume>" is slow or not answering. IYAL is still waiting. Your changes are still in the window.`
- Buttons, in this order in code (first = rightmost, default): **Keep Waiting**, **Cancel Quit**. No Quit Anyway yet (owner choice C18-QUIT-001: it comes after the second wait).
- Several documents: title `Saving <N> documents is taking a long time`; message `The disk "<volume>" is slow or not answering. IYAL is still waiting for:` then a list, 5 names at most, then `and <M> more`. Last line: `Your changes are still in the window.` If the documents are on different volumes, the message says `Some disks are slow or not answering.` and the list shows `<name> on <volume>`.

## 3. Alert 2 (second wait ended)

- Title: unchanged.
- Message (one document): `"<volume>" is still not answering. If you quit now, changes to "<name>" that are not saved will be lost. The file on "<volume>" stays as it was, or is fully saved. It is never half saved.`
- Message (several): `"<volume>" is still not answering. If you quit now, changes that are not saved will be lost in:` then the same list. Last line: `Each file stays as it was, or is fully saved. It is never half saved.`
- Buttons, in this order in code (first = rightmost): **Keep Waiting** (default), **Cancel Quit**, **Save a Copy…**, **Quit Anyway** (destructive style, the system puts it apart on the left).
- After a copy is saved for every stuck document, the message becomes (one document): `A copy of "<name>" is saved. If you quit now, nothing is lost.` and the buttons stay the same. If only some are saved, the list shows the ones still without a copy.
- VoiceOver: when Alert 2 appears, post the announcement `Quit Anyway is now available`.

## 4. Keys and focus

| ID | Statement | Test |
|---|---|---|
| UXC-QUIT-01-K01 | **Return = Keep Waiting** (default). **Esc and Cmd+. = Cancel Quit.** Quit Anyway has **no** key shortcut (no Cmd+D here: it must not be hit by habit). | UI |
| UXC-QUIT-01-K02 | Tab order: Keep Waiting, Cancel Quit, Save a Copy…, Quit Anyway. Save a Copy… has no shortcut. Space presses the focused button (Full Keyboard Access). First focus when the alert opens is the default button. | UI |
| UXC-QUIT-01-K03 | No countdown text and no seconds anywhere in the alert (noisy for VoiceOver, and the numbers are not a promise). Progress is one indeterminate spinner with the label `Saving`. Reduced Motion: no animation when Alert 1 becomes Alert 2. | UI |
| UXC-QUIT-01-K04 | A second Cmd+Q while an alert shows does nothing (it does not press a button). | UI |

## 5. What each button does to data

| ID | Button | App | File on disk | Edits not on disk |
|---|---|---|---|---|
| UXC-QUIT-01-D01 | **Keep Waiting** | Stays in quit. The alert stays. Another wait starts (same length as the wait that ended, 5 s or 15 s). At its end the alert shows again (Alert 2 once the second wait has passed). No limit on how often. | Unchanged. The save goes on. | Kept, in the window. |
| UXC-QUIT-01-D02 | **Cancel Quit** | The quit is cancelled (`reply(false)`). The app and all windows stay open. The save goes on in the background and the normal autosave rules apply again. Documents keep their Edited mark. The banner of C18-QUIT-001 shows: `Couldn't finish saving "<name>" to "<volume>". Still trying.` (a second Cmd+Q starts again at T01). | Unchanged. If the save later ends it is fully new. | Kept, in the window. **No data loss.** |
| UXC-QUIT-01-D03 | **Quit Anyway** (Alert 2 only) | The app ends at once. The hung save is dropped. | Stays as it was, or is fully new. Never half written. Leftover temporary files are not a document and are not left in the workspace (Karthik: clean up on next launch, in app storage rules). | **Lost** for the stuck documents. Documents that already saved, or saved while the alert showed, lose nothing. This is why the text says it. |
| UXC-QUIT-01-D07 | **Save a Copy…** (Alert 2 only) | The alert stays. One save panel opens as a sheet on the window (title `Save a Copy`, name field `<name> copy`, same extension). The panel starts in the user's Documents folder on this Mac, never on the stuck volume. Several documents: one panel per document, one after the other; Cancel in a panel skips that document. After each success the list in the alert gets shorter. A failed copy shows the system reason and the alert stays; nothing else changes. | Unchanged. The copy is a new ordinary file written by safe save (never over an existing file without the panel's own replace question). It is the user's file, not app data. | The text in the window is written to the copy, so it is **not lost** if the user then quits. Edited mark stays. |
| UXC-QUIT-01-D04 | Nothing pressed | Nothing happens, for ever. The user decides. | Unchanged. | Kept. |

- UXC-QUIT-01-D05: Before Quit Anyway ends the app, every document that is **not** stuck must already be saved (the drain finishes those first). Quit Anyway never loses an edit of a healthy document.
- UXC-QUIT-01-D08: If the user picks the stuck volume in the panel, the copy may also hang. The copy has no time limit of its own; the user can press Cancel in the panel. (Karthik: run the copy off the main thread so the alert stays usable.)
- UXC-QUIT-01-D06: The only data that Quit Anyway can lose is the typing of the stuck documents since their last successful save (at most the autosave window of UXC-AUTOSAVE-01 section 1, plus what was typed while the save hung). Tests: UNIT (model), UI (text shown).

## 6. Text list (exact strings for Aravind)

- `Saving "%@" is taking a long time` / `Saving %d documents is taking a long time`
- `The disk "%@" is slow or not answering. IYAL is still waiting. Your changes are still in the window.`
- `"%@" is still not answering. If you quit now, changes to "%@" that are not saved will be lost. The file on "%@" stays as it was, or is fully saved. It is never half saved.`
- Buttons: `Keep Waiting`, `Cancel Quit`, `Save a Copy…`, `Quit Anyway`. Panel title `Save a Copy`. After copies: `A copy of "%@" is saved. If you quit now, nothing is lost.` Banner: `Couldn't finish saving "%@" to "%@". Still trying.` Announcement: `Quit Anyway is now available`.

## 7. Open points (not decided here)

1. **Owner decision C18-QUIT-001 chose a banner (A2), not a sheet.** This contract keeps A2's result under **Cancel Quit** and its "Quit Anyway after the second wait", but adds a sheet *before* the quit is cancelled, so the user can also wait. That is a small change to A2. Needs owner OK.
2. **Quit Anyway can lose typing** (see section 0). Owner chose on 2026-12-30 to add `Save a Copy…` (D07). Done in this contract.
3. The 5 s and 15 s numbers are Karthik's starting values from C18, not promises.
