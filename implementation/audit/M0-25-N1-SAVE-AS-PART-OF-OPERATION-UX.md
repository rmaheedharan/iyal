# M0-25 N-1 UX view: saving documents that hold unrelated unsaved edits (`.saveAsPartOfOperation`)

Author: Nila (UX). Date: 2026-12-06. Status: PROPOSED — HUMAN APPROVAL REQUIRED for items marked so. Kaviya writes the product view separately.
Source: Vignesh M0-09R re-review, note N-1. Related: UXC-SHELL-01 (dirty/conflict states arrive with UX-17/22; file operations with UX-21), P-1 (clean reload only when undo stack is empty).
HIG wording and page names below are recalled from memory and are UNVERIFIED against the live HIG.

## 1. The problem in plain words

A rename or move can rewrite links in other documents. Some of those documents may be open with unsaved edits that have nothing to do with the rename. To write the link change to disk, the app must write the whole file. That also writes the user's unrelated edits. The user may not want that yet.

## 2. What native macOS apps do

- **NSDocument apps (TextEdit, Pages).** A document has one buffer. Saving writes the whole buffer. There is no "save only part". Autosave writes unrelated edits too, but the user chose to edit and autosave is a known system behaviour. Users do not expect autosave to be surprising because the title bar shows "Edited" and Revert to Saved is available.
- **Xcode refactor (Rename).** Xcode shows a preview sheet listing every file and change. If affected files have unsaved changes, Xcode asks to save them first ("Save and continue" style prompt) and the refactor works on the saved text. The user sees the list before anything is written. Xcode never silently rewrites a file that has unsaved edits.
- **Finder rename or move.** Finder changes names only. It does not edit file contents, so the problem does not exist there. Apps that track a renamed file (NSDocument) keep the buffer and follow the file.
- **Lesson.** Native apps either (a) ask first and save the whole file, or (b) show a preview of the exact changes. None writes unrelated user edits without telling the user. Silent writing of unsaved edits is not native.

## 3. Options

| Option | What happens | Native fit | Risk |
|---|---|---|---|
| A. Save whole document as part of the operation (`.saveAsPartOfOperation`) | Operation edits are merged into the buffer, then the whole buffer is saved. Unrelated edits reach disk. | Good if the user is told first (Xcode pattern). | User's half-finished text is now on disk, possibly synced or committed by a tool. Undo of the operation must also cover the save. |
| B. Save only the operation's changes, leave other edits unsaved | Disk gets the file as on disk plus the link changes. Buffer keeps the unsaved edits and also gets the link changes. The document stays dirty. | Not native for NSDocument (one buffer, one save), but it is the safest result for the user. | More engineering: needs a three-way merge of disk text, buffer and link edits. Conflict possible when unsaved edits touch the same lines as a link. Disk and buffer then differ by design, which looks like an external change to the document. |
| C. Block the operation until the user saves or discards those documents | Sheet lists the documents; user saves them or cancels. | Very native (Xcode). | One more step, but no hidden writes. |

## 4. Confirmation sheet (Option A or C path)

Shown only when at least one affected document is dirty. If none is dirty, no sheet: the operation proceeds as the preview (UX-21) already described.

Presentation: document-modal sheet on the workspace window (never app-modal, never a floating alert).

Title (bold): `Save changes in 2 documents?`
(Singular: `Save changes in “Chapter 3.md”?`)

Body (secondary text):
`Renaming “Intro.md” updates links in these documents. They also have edits you have not saved yet. Saving them will write those edits too.`

List (a table, one row per document, native checkbox column is NOT used; all listed documents are treated together):
- `Chapter 3.md` and the detail `2 links updated · unsaved edits`
- `Notes/Plan.md` and the detail `1 link updated · unsaved edits`

Buttons, right to left in the macOS order:
1. `Save and Rename` (primary). Default button only if the product decision in section 8 says so.
2. `Cancel` (Esc). Nothing is changed.
3. `Review Changes…` (left side, secondary). Opens the existing operation preview (UX-21), listing exact link edits and, per document, a note that unsaved edits are included.

Default button: **`Cancel`-safe variant is proposed as default is NOT used.** Proposed rule: the default (Return, accent colour) is `Save and Rename` only when the user already has autosave on for those documents (see section 8). Otherwise there is no accent default and Return does nothing destructive; Space activates the focused button. This follows the HIG rule that a destructive-ish default must not be one keystroke away. PROPOSED — HUMAN APPROVAL REQUIRED.

Keyboard:
- Return: default button, if one is set. Esc: Cancel. Cmd-. : Cancel.
- Tab order: document list, Review Changes…, Cancel, Save and Rename. Initial focus: the list (so VoiceOver reads the documents first).
- Cmd-Return is not used.
- The sheet opens with full keyboard access honoured (system setting); buttons are reachable by Tab when "Full Keyboard Access" is on.

VoiceOver:
- Sheet announces on open: `Save changes in 2 documents? Renaming Intro.md updates links in these documents. They also have edits you have not saved yet. Saving will write those edits too.`
- List row label: `Chapter 3.md, 2 links updated, has unsaved edits`.
- Buttons: `Save and Rename`, `Cancel`, `Review Changes…`. No icon-only buttons.
- After the operation completes, a polite announcement: `Renamed Intro.md. Updated links in 2 documents and saved them.` On cancel: `Rename cancelled. No documents were changed.`

Reduced motion and appearance: standard sheet animation only (system handles reduced motion). Uses system colours; works in light, dark and increased contrast. Text wraps; sheet resizes with Dynamic-Type-like larger text settings; list scrolls after 6 rows.

States:
- Saving in progress: buttons disabled, sheet stays, indeterminate progress text `Saving 2 documents…` shown only after 1 s (matches X21).
- A save fails for one document: sheet closes, a persistent banner on that document says `Not saved: <reason>` with Retry and Save As… (matches X22). The operation is reported as partially applied with a list; Undo restores the previous state of every file that was written.
- A document changed on disk meanwhile: operation stops before writing that file, reports `“Plan.md” changed on disk. Nothing was written to it.` (see section 6).

## 5. The alternative: save only the operation's changes (Option B)

Wording if offered as a second action in the same sheet:
- Secondary button `Save Only Link Changes` (instead of Review Changes… if space is short; the operation preview remains reachable from the menu).
- Result: disk file = disk text plus link edits only. The editor buffer receives the same link edits and stays marked Edited. Title bar shows Edited. VoiceOver: `Updated links in Chapter 3.md. Your other edits are still unsaved.`

UX assessment:
- It is the best outcome for the user and the least surprising for Git or sync tools.
- It is more complex than Option A. It needs a merge rule. If the user's unsaved edits overlap a link line, the app cannot do it safely: fall back to blocking that document (Option C wording: `Save or discard your edits in “Plan.md” first`).
- The document now differs from disk by more than the app's own save path knows. The conflict model (disk state vs dirty flag, UXC-SHELL-01 section 12) must treat this as ordinary dirty, not as an external change. Needs Karthik's confirmation.
- Undo: one undo step in the editor reverts the link edits in the buffer; disk is reverted by the operation's own undo. Both must be one user-visible Undo (`Undo Rename`).

## 6. Crash recovery

- The operation writes a journal (app-owned storage only, never in the workspace) with the plan fingerprint (content hashes of every file before and after).
- At launch, if a journal shows an unfinished operation, the app does **not** write anything automatically over a file that may have changed.
- For each pending file: complete the write only if the file on disk still matches the plan fingerprint (`mustMatch(plan fingerprint)`). If it does not match, skip that file and do not write.
- Result is shown, not silent. Non-modal banner on the workspace window (not an alert):
  `A rename was interrupted. 1 of 2 documents were updated. “Plan.md” changed since then and was left untouched.` Buttons: `Show Details`, `Undo Rename`, `Dismiss`.
- Status in the Partially Applied report (`partiallyApplied`): lists applied files, skipped files and the reason. VoiceOver announces the banner politely on window appear; the banner is focusable and reachable with Tab.
- Unsaved buffer edits in dirty documents are recovered through the normal autosave/recovery path and never merged by the journal.
- Never offered: any button that forces the write over a changed file. The user can open the file and fix links by hand or run the operation again.

## 7. Recommendation

1. **Default: ask first (Option C / A with the sheet above), never write unsaved user edits silently.** If the user confirms, save whole documents (Option A). It is native (Xcode pattern), simple and honest.
2. **Offer Option B as an improvement, not the first release.** Build it once the merge rule is proven. Until then the sheet is the only path.
3. Recovery never overwrites a changed file; interrupted work is reported as partially applied with Undo.

## 8. Decisions needed

| ID | Decision | Proposal | Status |
|---|---|---|---|
| N1-D1 | Is the confirmation sheet required whenever an affected document is dirty? | Yes, always. | PROPOSED — HUMAN APPROVAL REQUIRED (it is a data-handling default) |
| N1-D2 | Which button is the default (Return)? | None by default; `Save and Rename` becomes default only where the user has chosen autosave for documents. Esc = Cancel. | PROPOSED — HUMAN APPROVAL REQUIRED |
| N1-D3 | Offer "Save Only Link Changes" (Option B)? | Later, after merge rule is specified and tested; not in M1. | PROPOSED — HUMAN APPROVAL REQUIRED |
| N1-D4 | Overlapping edits fall back to blocking that document | Yes. | PROPOSED — HUMAN APPROVAL REQUIRED |
| N1-D5 | Recovery banner wording and no force-write button | As in section 6. | PROPOSED; engineering side (`mustMatch`) is already required by Vignesh N-1 |
| N1-D6 | Does the `Save and Rename` write count as autosave for dirty-state and Quit warnings? | No: it is an explicit user-confirmed save. | PROPOSED — Karthik to confirm |

## 9. Acceptance hooks for Iniya (proposed, not new ACs)

- With a dirty affected document, the sheet appears; Esc changes nothing on disk.
- Without a dirty document, no sheet.
- VoiceOver reads the title, body and row labels as in section 4.
- Interrupted operation plus a modified file: relaunch writes nothing to that file and shows the partially applied banner.
- Sheet is fully operable by keyboard alone.
