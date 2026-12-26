# UXC-EDIT-01: Unsaved edits (Edited mark, Save / Don't Save / Cancel)

**Author:** Nila (UX). **Status:** DRAFT for SHIP-05 (Aravind builds), Iniya (testability review). **Date:** 2026-12-14.
**Task:** NILA-01 in `project/PLAN_5_DAYS_2026-12-14.md`. **Feeds:** SHIP-05.
**Traceability only (no AC changed):** FR-WS-005 (visible save state, part), AC-DOC-006, AC-DOC-010 (future autosave), UXC-SHELL-01-W02, W08, X22, X23; PR #6 follow-ups 1, 6, 9, 12. Related decisions: N1-SAVE (multi-file sheet only), C18 quit options.

## 0. Read first

- This is a **UX contract**, not an acceptance specification. It adds, removes or changes no acceptance criterion. A failing `UXC-EDIT-01-xxx` item is a design defect.
- It follows the **standard macOS document behaviour** (TextEdit, Preview, Xcode): an "Edited" mark in the title, and a Save / Don't Save / Cancel sheet before edits could be thrown away. No new UI is invented.
- **Autosave (M1-30):** `ux/contracts/UXC-AUTOSAVE-01-AUTOSAVE.md` changes the Edited dot and when the sheet appears when autosave is on. This file is still the contract for autosave off. See its section 8.
- **Interim model.** The app saves by hand today (Cmd+S). FR-WS-005 asks for autosave in M1/M2. When the autosave policy (AC-DOC-010) is approved, this contract will be revised: native autosave apps do not ask on close or switch. Until then, every path that could drop edits must ask.
- HIG facts are from working knowledge, not re-checked against the macOS 26 docs in this cloud session (**UNVERIFIED**, same rule as UXC-SHELL-01 section 0). Aravind confirms on the macOS CI build.
- Nothing in this contract writes into the workspace. "Don't Save" changes nothing on disk.

## 1. Terms

- **Edited:** the text in the editor is different from the text last read from or saved to the file. Typing and then undoing back to the saved text makes the document **not** edited again (PR #6 item 9; a text compare or a change counter that also counts undo is fine).
- **Document name:** the same name the window title shows for the file (UXC-SHELL-01-W02).
- **Losing action:** any action that would replace the editor text: picking another file in the sidebar, closing the window, opening another folder in this window, quitting.

## 2. Edited mark (`-E`)

| ID | Statement | Test |
|---|---|---|
| UXC-EDIT-01-E01 | When the document is edited, the window shows the native edited state: the title reads `<name> — Edited` and the window's close button shows the dot (`NSWindow.isDocumentEdited = true`). | UI (title value); MAN (dot) |
| UXC-EDIT-01-E02 | The mark clears at once after a successful save, and when undo returns the text to the saved text. | UI, UNIT |
| UXC-EDIT-01-E03 | The mark is text in the title, not colour or the dot alone. VoiceOver reads it as part of the window title. | MAN (VoiceOver) |
| UXC-EDIT-01-E04 | File > Save (Cmd+S) is enabled only when the document is edited. | UI |
| UXC-EDIT-01-E05 | No other edited marks in this slice (no sidebar badge, no toolbar status). Only one document is open per window. | review |

## 3. The unsaved-changes sheet (`-S`)

Shown before any losing action when the document is edited. Not shown when the document is not edited.

**Presentation:** a standard `NSAlert` shown as a **sheet on the workspace window** (document-modal), not an app-modal panel. Warning style, app icon. [HIG: Alerts, Sheets] UNVERIFIED.

**Text:**
- Title: `Do you want to save the changes you made to "<name>"?`
- Message: `Your changes will be lost if you don't save them.`
- Buttons: **Save**, **Don't Save**, **Cancel**. Use the system's standard layout for these three; do not reorder them by hand.

**Keys:**
- Return = **Save** (default button). Owner chose this on 2026-12-14 (section 7, Q1).
- Esc = **Cancel**. Cmd+. = Cancel.
- Cmd+D = **Don't Save** (standard macOS shortcut; must be set explicitly on the button).
- With Full Keyboard Access, Tab moves between the buttons and Space presses the focused one.

| ID | Statement | Test |
|---|---|---|
| UXC-EDIT-01-S01 | The sheet appears for each losing action in section 4, only when the document is edited, with the exact text above. | UI |
| UXC-EDIT-01-S02 | **Save:** the app saves the file. If the save succeeds, the losing action continues. If it fails, the action stops, the edits stay, the Edited mark stays, and the save error (section 5) is shown. | UI, UNIT |
| UXC-EDIT-01-S03 | **Don't Save:** the edits are thrown away and the action continues. The file on disk is not touched (bytes and modification time unchanged). | UI, UNIT |
| UXC-EDIT-01-S04 | **Cancel / Esc:** nothing changes. The same file stays open with the same text, Edited mark, cursor position and scroll position. Keyboard focus returns to the editor. | UI |
| UXC-EDIT-01-S05 | Keys work as listed: Return = Save, Esc = Cancel, Cmd+D = Don't Save. | UI |
| UXC-EDIT-01-S06 | Only one sheet at a time. A second losing action while the sheet is up is ignored (the sheet stays). | UI |
| UXC-EDIT-01-S07 | VoiceOver reads the title, then the message, then the default button. The sheet is a standard alert, so no custom accessibility work is needed. | MAN (VoiceOver) |

## 4. Losing actions (`-L`)

| ID | Action | Behaviour | Test |
|---|---|---|---|
| UXC-EDIT-01-L01 | **Pick another file in the sidebar** | The sheet appears. While it is up, and after Cancel, the sidebar selection **stays on (or returns to) the edited file**; it must never show the new file selected while the old text is in the editor. After Save or Don't Save, the new file opens and is selected. Picking the file that is already open does nothing. | UI |
| UXC-EDIT-01-L02 | **Close the window** (close button, File > Close, Cmd+W) | The sheet appears. Save or Don't Save closes the window; Cancel keeps it open. After close, the app keeps running with no window (UXC-SHELL-01-W08). | UI |
| UXC-EDIT-01-L03 | **Open Folder… (Cmd+O) in this window** | The open panel comes **first**. Only if the user picks a folder does the sheet appear (so cancelling the panel never asks and never drops edits). Save or Don't Save then opens the folder; Cancel keeps the current folder and file. This replaces today's "Save (⌘S) before opening another folder." error. | UI |
| UXC-EDIT-01-L04 | **Quit** (Cmd+Q) | Same title, message, buttons and keys as the sheet. Quit is app-wide, so the current app-modal alert is acceptable in SHIP-05; it becomes a sheet per window when there is more than one window. Cancel cancels the quit. Hung saves and logout/restart follow C18 (`ux/C18-QUIT-OPTIONS.md`), not this contract. | UI |
| UXC-EDIT-01-L05 | **More than one window** | Each window has its own document and asks only for itself (one model per window, PR #6 item 6). Close All asks window by window. | UI |

## 5. Save error (`-F`)

| ID | Statement | Test |
|---|---|---|
| UXC-EDIT-01-F01 | When a save fails (from Cmd+S or from the sheet's Save), show a sheet on the window. Title: `The document "<name>" could not be saved.` Message: the system's reason in plain words (for example "You don't have permission." or "The disk is full."), then `Your changes are still in the window.` Button: **OK** (default, Return and Esc). | UI* (needs a fixture made read-only with `chmod` in a temp folder outside any repository) |
| UXC-EDIT-01-F02 | After a failed save the edits stay, the Edited mark stays, and any losing action that started the save is cancelled. A failed save never leaves the file half written (SHIP-06 safe save owns this). | UI*, UNIT |
| UXC-EDIT-01-F03 | Save As… and Retry buttons are not in this slice (UXC-SHELL-01-X22 lists them for later). | review |

## 6. Out of scope

Autosave and crash recovery (FR-WS-005, AC-DOC-010); external change while edited (UX-17, UXC-SHELL-01-X12); Save As and new untitled documents (X19); multi-file operation sheets (N1-SAVE); hung saves at quit and logout/restart (C18); tabs.

## 7. Owner decision

**Q1. Default button on the unsaved-changes sheet. ANSWERED by the owner on 2026-12-14: option A (Save is the default).** Kaviya records it in `spec/decisions.toml` and `project/DECISION_LOG.md` through PR #12.
- **A (recommended): Save is the default (Return).** This is what every standard Mac app does, so the Return key does what Mac users expect. Save does not lose anything: it writes what the user sees. Don't Save is never the default and needs a click or Cmd+D.
- B: Cancel is the default (Return and Esc both cancel), like N1-SAVE. Safer against a fast Return, but different from every other Mac app.

`project/PLAN_5_DAYS_2026-12-14.md` (SHIP-05 row) says "Cancel is the default", carried over from N1-SAVE. N1-SAVE was approved for the **multi-file operation** sheet, which can write edits the user did not ask to save. This sheet saves only the one document the user is looking at, so the standard Mac default fits. SHIP-05 builds option A.
