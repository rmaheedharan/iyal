# UXC-FILEOPS-01: File Operations UX Contract

**Author:** Nila (UX). **Task:** NILA-02 / M1-02. **Status:** DRAFT for review (Iniya: testability; Aravind and Karthik: feasibility). **Date:** 2026-12-19.
**Feeds:** SHIP-11 (New Markdown file), SHIP-12 (rename, move, delete), M1-11 (sidebar polish). **Builds on:** UXC-SHELL-01 (sidebar, menus), UXC-EDIT-01 (unsaved edits), SYMLINK-001.

## 0. Read first

- This is a **UX contract**, not an acceptance specification. No `acceptance/**` text changes. Every `UXC-FILEOPS-01-xxx` ID is a UX item. Where it supports an AC, the AC ID is traceability only (D-02).
- It adds the "arrives with UX-21" content that UXC-SHELL-01 left out (S12, section 8.2 omitted items). It is the file-operations contract that name stands for.
- Fact labels: **[HIG: page]** = a Human Interface Guidelines habit from working knowledge, **UNVERIFIED** until a Mac with the macOS 26 SDK checks it. I used no network source. No HIG fact here is marked verified.
- Words follow the owner's rule: simple English. The quoted text in this contract is the UI text. Copy review may change words, not meaning.
- **Never** create files in the workspace other than the one the user asked for (AC-WORK-008, 009). A create adds exactly one file or folder. A rename, move or delete touches only the named items. No hidden files, no markers, no `.gitignore` change.

## 1. Owner questions (answer once, as a batch)

**Answered 2026-12-19: Q1 A, Q2 A, Q3 A, Q4 A, Q5 A. Q3 was changed by the owner on 2026-12-27 (FILEOPS-LINKS-002): IYAL asks first, shows a preview, then updates the links, as one undo. The sheet wording in L02 below is the 2026-12-19 text and Nila writes the new sheet and preview contract; until then the engine is built without UI.** (FILEOPS-WS-001, FILEOPS-CLASH-001, FILEOPS-LINKS-001, FILEOPS-MOVETO-001, FILEOPS-DELETE-001). The contract below stands as written. Recommended choice is first in the table. Where I had to write something, the recommended choice is written in the contract and tagged `[Q#]`.

| # | Question | Choices |
|---|---|---|
| Q1 | **AC-WORK-001, "create a workspace".** Is the open folder panel with its **New Folder** button enough? | A (recommended): Yes. "Open Folder..." uses the system panel with New Folder enabled. The user makes a new empty folder there and opens it. No second flow. B: Add a separate "New Workspace..." step that asks for a name and a place, then makes the folder. More to build; one more thing to learn. |
| Q2 | **Name clash on move (and on drop).** Finder offers "Replace". Replace destroys a file. | A (recommended): No Replace in IYAL for now. The sheet offers **Keep Both** (adds " 2") and **Cancel**. B: Offer Replace, which moves the old item to the Trash first (recoverable). C: Offer Replace and delete it for good. (Not recommended; data loss.) |
| Q3 | **Links to a file that is renamed or moved** (AC-WORK-007: keep references, or clearly identify them). | A (recommended): **Identify, do not rewrite.** Before the change, the sheet says "N documents link to this file" and lists them. IYAL does not edit any other document. B: Rewrite the links in those documents (typed, reviewable and reversible like an AI change). Larger and touches the user's other files. |
| Q4 | **Move To... menu item.** Finder has drag only (plus Cut and Paste in newer versions, UNVERIFIED). Drag does not work well for VoiceOver and Full Keyboard Access users. | A (recommended): Add **Move To...** (system folder panel, limited to the workspace) as well as drag. B: Drag only in M1. (The keyboard and VoiceOver path then does not exist for move; I advise against it.) |
| Q5 | **Delete confirmation.** Finder moves to the Trash without asking and relies on Undo. AC-WORK-007 says destructive actions have a confirmation and a way to recover. | A (recommended): Keep the confirmation sheet (required by the AC) **and** support Undo. B: Confirm only for folders and for open or edited files. (Changes the AC reading; needs owner approval.) |

## 2. Where things happen: target folder and selection

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-T01 | **Target folder for New.** If a folder row is selected, the new item goes in that folder. If a file row is selected, it goes in that file's parent folder. If nothing is selected, or the selection is empty, it goes in the workspace root. From the sidebar's empty area, it always goes in the root. | UI | FR-WS-003 |
| UXC-FILEOPS-01-T02 | The target folder is shown before the user commits anything: the new row appears inside that folder, which is expanded, and the row scrolls into view. No hidden target. | UI | AC-UX-003 |
| UXC-FILEOPS-01-T03 | Rename needs exactly one row. Move and Move to Trash accept one or many rows. With many rows selected, Rename is disabled (menu item present, greyed). | UI | |
| UXC-FILEOPS-01-T04 | The workspace root row cannot be renamed, moved or trashed from IYAL. The items are disabled with a tooltip: "This is the workspace folder. Use Finder to change it." | UI | |
| UXC-FILEOPS-01-T05 | **Menu items stay visible and are disabled when they cannot apply** (they exist in the product now, so M00a "never hide when unavailable" applies, unlike UXC-SHELL-01 section 8.2). | UI | |

## 3. Commands, menus and shortcuts

Amends UXC-SHELL-01 section 8.2 (File menu) and S23 (context menu), S12 (removed: "not available in this slice"), K14 (Return).

| ID | Item | Where | Shortcut | Enabled when | Test |
|---|---|---|---|---|---|
| UXC-FILEOPS-01-M01 | **New Markdown File** | File menu (first group), sidebar context menu, empty-area context menu | Cmd+N | a workspace window is key  UI | UI |
| UXC-FILEOPS-01-M02 | **New Folder** | File menu, same context menus | Shift+Cmd+N (same as Finder) | a workspace window is key  UI | UI |
| UXC-FILEOPS-01-M03 | **Rename** | File menu, row context menu | Return when the sidebar has focus (same as Finder). Also F2 is **not** used. | exactly one non-root row  UI | UI |
| UXC-FILEOPS-01-M04 | **Move To...** `[Q4]` | File menu, row context menu | none | one or more non-root rows  UI | UI |
| UXC-FILEOPS-01-M05 | **Move to Trash** | File menu, row context menu | Cmd+Delete (same as Finder) | one or more non-root rows  UI | UI |
| UXC-FILEOPS-01-M06 | Edit > **Undo** and **Redo** name the last file action: "Undo New Folder", "Undo Rename", "Undo Move", "Undo Move to Trash". | Edit menu | Cmd+Z, Shift+Cmd+Z | when the sidebar has focus and an undoable action exists | UI |

Rules:

- Cmd+N means **New Markdown File** in IYAL. Native document apps use Cmd+N for "new document", and in IYAL a document is a file in the folder. A new window is made with Open Workspace (Cmd+O), not Cmd+N. Cmd+N is not used anywhere else in UXC-SHELL-01 (checked section 16.2). **UNVERIFIED** against the final shortcut map on a Mac.
- Return changes meaning in the sidebar from "move focus to content" to "rename" for a file row, as UXC-SHELL-01 K14 already said it would. **This is the amendment K14 asked for.** To move focus to the content, use Tab (the exact key is chosen in M1-11 by Aravind and Nila). Double-click and Space keep their UXC-SHELL-01 meaning. On a folder row Return renames; expand and collapse stay on Right and Left arrows.
- The context menu on a row keeps S23 items (Reveal in Finder, Copy Path, Copy Relative Path, Open with Default Application) and puts the new items first, a separator, then S23 items, then **Move to Trash** last, below a separator.
- Every item above also appears in the File menu so the keyboard and VoiceOver path does not depend on the right-click menu.
- Nothing here needs the mouse. Each action has a menu item and a shortcut path.

## 4. New Markdown File and New Folder

Flow (Finder "new folder" style, **create first, then name**). This is the choice UXC-SHELL-01 section 17 recommended (the file exists on disk from the first moment, so there is no "never saved" state).

1. The user chooses New Markdown File (or New Folder).
2. IYAL creates the item in the target folder at once, named **"Untitled.md"** (or **"untitled folder"** for a folder). If that name is taken, IYAL uses "Untitled 2.md", "Untitled 3.md" and so on (folder: "untitled folder 2"). The check ignores upper and lower case and Unicode form, because a Mac disk can treat them as the same name.
3. The new row is selected and appears with the **name in edit mode** (inline, in the sidebar). For a file only the part before ".md" is selected, so typing replaces the name and keeps the extension.
4. For a **file**, the empty document is opened in the content area and shown at once (selection drives content, S20). Keyboard focus stays in the name field until the user commits.
5. **Return** commits the name. **Esc** keeps the default name (the item already exists; Esc never deletes it). Clicking elsewhere commits. Empty name on commit means "keep the previous name".
6. After commit, for a file, keyboard focus moves to the document content so the user can type. For a folder, focus stays on the folder row.

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-N01 | The file is created **empty** (zero bytes). No front matter, no heading, no template. A single new file is the only change to the folder (AC-WORK-008, 009). | UNIT/UI* (listing and `git status --porcelain` before and after: the only difference is one untracked new file) | AC-WORK-008, 009 |
| UXC-FILEOPS-01-N02 | Creation **never overwrites** and never opens an existing file as if new. If another process made the same name first, IYAL picks the next free name and the user sees that name. (Core rule for Karthik: create with exclusive-create behavior.) | UNIT (race fake) | AC-WORK-007 |
| UXC-FILEOPS-01-N03 | A new file's name always ends in ".md". If the user types a name without an extension, ".md" is added. If the user types a different extension ("notes.txt"), the name becomes "notes.txt.md" and a short note under the field says so ("Markdown files end in .md.") **while the field has focus; it is removed when the name is committed or cancelled** (the test reads the note text from the field while focused, then checks it is gone after Return). No sheet. | UI | FR-WS-003 |
| UXC-FILEOPS-01-N04 | A name is checked **as the user types** with the rules in section 6. A bad name shows a short red message under the field and the Return key does nothing until the name is fixed or Esc is pressed. | UI | |
| UXC-FILEOPS-01-N05 | New items are made only where SYMLINK-001 allows (section 9). If the target folder is read-only, New is **disabled** with the tooltip "This folder can't be changed." | UI* | SYMLINK-001 |
| UXC-FILEOPS-01-N06 | Undo (Cmd+Z) after New is offered **only while the new item is still empty and unedited** (a file of zero bytes, or a folder with no children). It moves the item to the Trash. If the user typed anything, undo is not offered for the create. | UNIT | AC-WORK-007 |
| UXC-FILEOPS-01-U01 | **Undo Rename** puts the old name back. It is offered only if the item is still at the new name in the same folder, the old name is free (ignoring case and Unicode form), and the file has not been changed on disk since the rename (size and modified time equal to those right after the rename). Unsaved edits in the window do not block it (the edits stay). **Undo Move** puts the items back in their old folders. It is offered only if every item is still where the move put it, the old folder still exists, and no item there has the old name. Otherwise the Undo item is greyed and reads "Can't Undo Move" / "Can't Undo Rename". It never overwrites, never asks. **Redo** follows the same checks. Undo is kept for the window's session only (not stored in the workspace). | UNIT, UI | AC-WORK-007 |
| UXC-FILEOPS-01-N07 | If the create fails (section 7), no row is left behind and the sidebar looks as before. | UI | |
| UXC-FILEOPS-01-N08 | VoiceOver: on create, announce politely "New file Untitled.md created in <folder>. Editing name." On commit announce "Renamed to <name>." (one announcement per action, F25). | MAN | UXC-SHELL-01-A |

## 5. Rename, Move and Move to Trash

### 5.1 Rename

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-R01 | Rename uses the same inline field as New. A file selects the name without the extension. Return commits, Esc cancels and restores the old name. | UI | |
| UXC-FILEOPS-01-R02 | Renaming to the same name does nothing and shows no message. Renaming to a name that differs only by upper and lower case **is allowed** and works (the Mac disk is case-insensitive; the core must use a real rename and not "see a clash with itself"). | UNIT, UI | AC-WORK-007 |
| UXC-FILEOPS-01-R03 | **Clash:** if another item in the same folder already has the new name (compared ignoring case and Unicode form), the field stays open with the message "An item named "<name>" already exists in this folder. Choose a different name." Nothing is renamed, nothing is replaced. | UI | AC-WORK-007 |
| UXC-FILEOPS-01-R04 | **Changing the extension** of a file (the typed name ends with another extension, or the extension is removed): a sheet asks "Change the extension from .md to .<ext>?" with **Keep .md** (default, Return), and **Use .<ext>**. Text: "The file may no longer open as a Markdown document." Esc = Keep .md. | UI | [HIG: Managing files, UNVERIFIED] |
| UXC-FILEOPS-01-R05 | **The renamed file is open and clean:** it stays open, the window title and proxy icon update, the selection follows the row, and no banner shows (this is IYAL's own action; it must not look like the X05 "moved or deleted" banner). | UI | UXC-SHELL-01-X05 |
| UXC-FILEOPS-01-R06 | **The renamed file is open with unsaved edits:** a plain rename goes ahead and the edits stay in the window, now tied to the new name; the Edited mark stays. The next Save writes to the new name. (No save sheet for rename.) **Exception (L14):** if links need updating and the person chooses Update Links, the rename is blocked until the file is saved. Don't Update does the plain rename. | UI, UNIT | UXC-EDIT-01, L14 |
| UXC-FILEOPS-01-R07 | **A folder is renamed or moved while a file inside it is open:** the open file stays open and keeps its text and mark, tied to its new path. (With Update Links and unsaved edits inside, L14 blocks it.) | UI | L14 |
| UXC-FILEOPS-01-R08 | The name rules of section 6 apply. A name that is only changed by trailing spaces or a leading space is trimmed before the clash check. | UNIT | |

### 5.2 Move

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-V01 | **Drag and drop inside the sidebar** moves the dragged row(s) into the folder row under the pointer (or the workspace root when dropped on empty space below the list). This **amends UXC-SHELL-01 S26 and P-5**, which rejected drag **into** the sidebar for the slice. The default drag is a **move** inside the workspace. Dragging **out** (S26) is unchanged. Dropping files from Finder into the sidebar (a copy from outside) is **not** in this contract (see section 11). | MAN (real pointer) | UXC-SHELL-01 S26, P-5 |
| UXC-FILEOPS-01-V02 | While dragging, the folder under the pointer is highlighted by the system drop target look, and a folder opens after the system hover delay. A folder that cannot accept the item (the item itself, or a folder inside the item, or a read-only folder) shows the not-allowed cursor. | MAN | |
| UXC-FILEOPS-01-V03 | **Move To...** `[Q4]` opens the system folder panel as a sheet, starting in the item's parent folder, **limited to the open workspace**. Prompt button: "Move". A choice outside the workspace is refused with the message: "IYAL can only move items inside the workspace. Use Finder to move them out." | UI* | SYMLINK-001, AC-WORK-007 |
| UXC-FILEOPS-01-V04 | **Clash on move or drop** `[Q2]`: a sheet appears: Title "An item named "<name>" already exists in "<folder>"." Text "IYAL does not replace items. You can keep both." Buttons **Keep Both** (adds " 2" before the extension), **Cancel** (default, Esc). With many items, the sheet shows once per clash and has "Apply to All" only for Keep Both. | UI | AC-WORK-007 |
| UXC-FILEOPS-01-V05 | A move into the folder it is already in does nothing and shows nothing. A move of a folder into itself or into its own child is refused with: "A folder can't be moved into itself." | UNIT | |
| UXC-FILEOPS-01-V06 | After a move the moved rows stay selected in their new place, their new parent is expanded, and the first moved row scrolls into view. VoiceOver says "Moved <name> to <folder>." (several: "Moved N items to <folder>."). | UI, MAN | |

### 5.3 Move to Trash

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-D01 | Delete means **Move to Trash** only. IYAL never deletes for good and has no "Delete Immediately". The item goes to the user's Trash (the system trash), so Finder's **Put Back** works. | UNIT/UI* (macOS) | AC-WORK-007 |
| UXC-FILEOPS-01-D02 | A **confirmation sheet** is shown on the window `[Q5]`. Title: `Move "<name>" to the Trash?` (many: `Move N items to the Trash?`). Text: "You can get it back from the Trash." For a folder: "This folder and the N items inside it will be moved." Buttons: **Cancel** (default, Return and Esc) and **Move to Trash** (destructive style). The destructive button is not the default, so a fast Return does nothing harmful. Cmd+Delete on the sheet also confirms. | UI | AC-WORK-007; [HIG: Alerts, UNVERIFIED] |
| UXC-FILEOPS-01-D03 | The sheet **lists the links** that point at the item `[Q3]` (see section 8). | UI | AC-WORK-007 |
| UXC-FILEOPS-01-D04 | **An open document is trashed:** if it is clean, it closes and the content area shows "No Document Selected". If it has **unsaved edits**, the sheet adds the line "It has unsaved changes. They will be lost." The buttons stay **Cancel** (default) and **Move to Trash**; there is no third button. (This is the one place a user can lose typed text. If the owner wants a stronger guard, add UXC-EDIT-01's three-button sheet first. Flagged for Q5.) | UI | UXC-EDIT-01 |
| UXC-FILEOPS-01-D05 | After a trash the nearest row (the next one, else the previous one, else the parent) is selected, so keyboard use is not lost. | UI | |
| UXC-FILEOPS-01-D06 | **Undo** (Cmd+Z, "Undo Move to Trash") moves the items back to their old places. If the old folder is gone, or a new item now has the old name, undo is **not offered** (item greyed) and the user is told nothing; the Trash still holds the item. | UNIT | AC-WORK-007 |
| UXC-FILEOPS-01-D07 | Items that macOS cannot move to the Trash (for example on a volume with no Trash): a sheet "This item can't be moved to the Trash." with the reason, one button **OK**. IYAL does not offer to delete for good as a fallback. | UI* | |

## 6. Name rules (one table)

Applies to New, Rename, Keep Both and any typed name. Enforced in the core, shown in the field.

| ID | Rule | Message under the field | Test |
|---|---|---|---|
| UXC-FILEOPS-01-NR01 | Not empty after trimming leading and trailing spaces. | "Enter a name." (for Return on empty text in New or Rename: keep the old name instead, no message) | UNIT, UI |
| UXC-FILEOPS-01-NR02 | No "/" character. A ":" is allowed by the disk but Finder shows it as "/", so it is refused too. | "A name can't contain / or :." | UNIT, UI |
| UXC-FILEOPS-01-NR03 | Not "." or "..". | "That name isn't allowed." | UNIT, UI |
| UXC-FILEOPS-01-NR04 | At most 255 bytes in UTF-8 for the **whole name including the extension** (so the ".md" that N03 adds counts, 3 bytes). The disk limit; Tamil letters use 3 bytes each. Boundary: a full name of 255 bytes is accepted, 256 is refused. If typing a stem and adding ".md" makes it 256 or more, the name is refused too and the message shows. The field counts bytes, not letters, and the message says it in letters. | "That name is too long." | UNIT, UI |
| UXC-FILEOPS-01-NR05 | A name that starts with "." is allowed but warned (it will be hidden in Finder and probably in the sidebar). The warning is in yellow, and Return still commits. | "Names that start with a dot are hidden in Finder." | UNIT, UI |
| UXC-FILEOPS-01-NR06 | Control characters (including new lines) are refused. | "That name isn't allowed." | UNIT, UI |
| UXC-FILEOPS-01-NR07 | Tamil, emoji and other scripts are accepted as typed. Input methods (marked text) are not interrupted: the check waits until the marked text is committed. No change of Unicode form is made to what the user typed (display only follows S10). | MAN (Tamil input), UI |

## 7. Errors

All errors name the item and give the reason in plain words. They show as a **sheet on the window** with one button **OK** (default), except name problems, which stay in the field. Nothing is left half done: after an error the sidebar matches the disk. The "Details" text is optional and holds the system reason.

| ID | Case | Title | Text |
|---|---|---|---|
| UXC-FILEOPS-01-E01 | No permission | `"<name>" can't be changed.` | "You don't have permission to change this folder." Button **OK**; second button **Open Privacy Settings** only if the folder is protected by macOS (same as P15). |
| UXC-FILEOPS-01-E02 | Disk full | `"<name>" can't be created.` | "The disk is full." |
| UXC-FILEOPS-01-E03 | Source vanished (deleted or moved by another program) | `"<name>" is no longer there.` | "It was moved or deleted outside IYAL. The sidebar has been updated." |
| UXC-FILEOPS-01-E04 | Target folder vanished | `The folder "<folder>" is no longer there.` | "Nothing was changed." |
| UXC-FILEOPS-01-E05 | Link points outside the folder (SYMLINK-001) | `"<name>" can't be changed.` | "This is a link to something outside the workspace. IYAL does not follow it." |
| UXC-FILEOPS-01-E06 | File is not downloaded (cloud placeholder) | `"<name>" is not on this Mac yet.` | "Download it first, then try again." |
| UXC-FILEOPS-01-E07 | Anything else | `"<name>" can't be changed.` | The system's reason in plain words, or "Something went wrong." with **Details**. |
| UXC-FILEOPS-01-E08 | Many items, some fail | `N of M items could not be moved.` | A list of the names that failed with the reason. The ones that worked stay done. Undo applies to those that worked. |

| ID | Statement | Test |
|---|---|---|
| UXC-FILEOPS-01-E09 | An error never moves keyboard focus away from where it was. After OK, focus returns to the row (or to the name field, for a name problem). | UI |
| UXC-FILEOPS-01-E10 | VoiceOver reads the sheet title and text when the sheet opens (system behaviour for sheets). | MAN |

## 8. Links and references (AC-WORK-007) `[Q3]`

**Replaced 2026-12-29 (Nila) under FILEOPS-LINKS-002.** The old text ("IYAL does not change the links", "identify only") no longer applies. The old L01 to L05 are replaced by the rows below. Builds on `LinkUpdateSession` (prepare, preview, commit, undo). Words are the UI text; copy review may change words, not meaning.

AC-WORK-007 is met by **preserving** links: IYAL asks first, shows a preview, and after the person agrees it updates the links in one reversible step.

### 8.1 When the sheet shows

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-L01 | The flow starts for **Rename** (after R01 to R08 pass), **Move** (menu, Move To..., drag) and **Move to Trash** of a file or folder. IYAL calls `prepare` with the moves, off the main thread, with a cancel flag. Nothing is written by `prepare`. | UNIT, UI | AC-WORK-007 |
| UXC-FILEOPS-01-L02 | If the preview has **no changes** and nothing was left unchecked (`isEmpty` and `notChecked`, `notRead` empty), **no sheet shows**: the rename or move runs at once. If it has no changes but something was not checked, the sheet shows with only the warning of L11. | UNIT, UI | |
| UXC-FILEOPS-01-L03 | While `prepare` runs for more than 0.5 s, the window shows a small progress sheet "Checking links..." with **Cancel** (Esc). Cancel stops the check and **does nothing else**: no rename, no move. If it finishes in under 0.5 s no progress sheet shows. | UI | |
| UXC-FILEOPS-01-L04 | **Trash does not change links.** For Move to Trash the D02 sheet only lists the documents that link to the item (D03: "N documents link to this." and up to 5 names, "and N more"). Links stay as they are and may break. This follows FILEOPS-LINKS-002, which covers rename and move. | UI | D02, D03 |

### 8.2 The preview sheet (rename and move)

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-L05 | The sheet is a **sheet on the window**, with a fixed width (about 560 pt) and a list that scrolls. **Title:** `Update links to "<name>"?` (move of many: `Update links to N items?`). **Text:** "N links in M documents point to this. IYAL can update them now. You can undo this with one Undo." (one: "1 link in 1 document points to this.") | UI | AC-WORK-007 |
| UXC-FILEOPS-01-L06 | **Buttons:** **Update Links** (default, Return, prominent), **Don't Update** (second), **Cancel** (Esc). Update Links = rename or move and update links. Don't Update = rename or move, and **change no document** (same as FILEOPS-LINKS-001 before). Cancel = nothing happens, the old name stays, nothing moved. A move by drag that is cancelled puts the row back. | UI | FILEOPS-LINKS-002 |
| UXC-FILEOPS-01-L07 | **The list** is grouped by document (the path inside the workspace, folder part dimmed). Each document is a disclosure row, **collapsed when there are more than 5 documents, open otherwise**. Under it each change is one row: "Line <n>", the **old link** and the **new link** (monospace, two lines, old with a "was" label, new with "now"). Long links are cut in the middle and show in full as a tooltip and in the accessibility value. The list is read only. | UI | |
| UXC-FILEOPS-01-L08 | Up to **200 rows** show. After that: "and N more changes in M documents." The count in the text of L05 is always the true count. No row can be unticked in this slice (all or none). | UNIT, UI | |
| UXC-FILEOPS-01-L09 | **Not changed** links show in a short second block "N links will stay as they are." with a disclosure that lists them (document, line, link) and the reason in plain words: indented line = "It is in an indented block." ; odd escape = "It uses a special character form." Links in fenced code (Mermaid too), front matter and code spans are never changed and are **not listed**. | UI | FILEOPS-LINKS-002 |
| UXC-FILEOPS-01-L10 | **Undo line** on the sheet is part of L05. The sheet never says "safe" or "backed up". | UI | |

### 8.3 Honest warnings (nothing hidden)

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-L11 | When `notChecked` or `notRead` is not empty the sheet shows a yellow block (with the warning symbol) "IYAL could not check N items. Some links may not be updated." and a disclosure that lists each path and the reason: folder unreadable = "The folder can't be read."; too deep = "The folder is nested too deeply."; file unreadable = "The file can't be read."; file too big = "The file is too big to check." The sheet and the buttons still work. The text "no links found" is **never** shown when something was not checked. | UNIT, UI | |
| UXC-FILEOPS-01-L12 | When `unseenLinkCount` is above 0 the sheet adds one grey line "N links written as HTML are not checked." (same symbol rule as A07). | UI | |
| UXC-FILEOPS-01-L13 | If `prepare` fails: `tooManyDocuments`, `tooMuchData`, `tooManyEdits`, `tooManyMoves` = alert "IYAL can't update the links for this many items." Text "Move or rename fewer items at a time. Or choose Don't Update to continue without changing links." Buttons **Don't Update**, **Cancel** (default). `workspaceUnreadable` = E01 style error. `overlappingMoves`, `collidingDestinations`, `invalidPath` = E07 ("Something went wrong." with Details). | UNIT, UI | |

### 8.4 After the person agrees

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-L14 | **Open files with unsaved edits block Update Links.** Before `commit`, the app tells the core which paths are being edited (`isBeingEdited`). The core asks this for every changed document **and for every moved or renamed item itself**, so a renamed or moved file with unsaved edits also counts as busy. When the person chooses Update Links and any such file is busy, nothing is written. The sheet text of L05 gets the line "<name> has unsaved changes. Save it first, then try again." and the buttons become **OK** and **Don't Update**. **Don't Update** does a plain rename or move with no link changes, so R06 and R07 hold (the edits stay, tied to the new path). The safe choice here wins over R06 and R07 only for Update Links. A folder move also counts any open file inside it as busy, **including files that were not read**: this needs a core change (LINKS-UI-F2, Karthik, board). Until it lands, Aravind must also pass the open files inside a moved folder to `isBeingEdited` himself. | UNIT, UI | LINKS-UI-F1, LINKS-UI-F2, UXC-EDIT-01 |
| UXC-FILEOPS-01-L15 | **Open clean files** that are rewritten reload from disk after the commit, keep the caret and scroll, and show no "changed outside IYAL" banner (this is IYAL's own action, same rule as R05). | UI | UXC-SHELL-01-X05 |
| UXC-FILEOPS-01-L16 | **During the commit** the window is blocked by a short sheet "Updating links..." (no Cancel; the step is one atomic step). Done: the sheet closes, the moved rows stay selected (V06 and R05 apply), focus goes to the row (A03). VoiceOver: "Renamed <name>. Updated N links in M documents." | UI, MAN | A05 |
| UXC-FILEOPS-01-L17 | **One Undo.** The Edit menu says "Undo Rename and Update Links" or "Undo Move and Update Links". One Undo puts back the names **and** every document. Redo is not offered in this slice. If the file changed after the commit (`documentChanged`) or a related file is open with unsaved edits, undo is **not done** and a sheet says "Undo is not possible." with the reason ("<name> was changed after the links were updated." or "<name> has unsaved changes. Save it first.") and **OK**. Undo of a folder move asks the same about any open file inside it (LINKS-UI-F1). | UNIT, UI | LINKS-UI-F1 |
| UXC-FILEOPS-01-L18 | **Commit errors** (`LinkRewriteWriteError`) show as a sheet with **OK**. Where it says "Nothing was changed" the writer rolled back and the disk is as before. `editInProgress` = L14 text. `documentChanged` = "<doc> was changed while IYAL was working. Nothing was changed. Try again." `sourceMissing` = E03. `destinationExists` = R03 or V04 text. `destinationFolderMissing` = E04. `notAnOrdinaryFile`, `unsafeFolder` = E05. `hardLinked` = "<doc> has more than one name on disk, so IYAL did not change it. Nothing was changed." `unsafeBackupFolder`, `invalidPath` = E07 with Details. **Special cases, exact text:** see L18a to L18d. After any error the sidebar is reloaded from the disk. | UNIT, UI | |
| UXC-FILEOPS-01-L18a | `failedAndRolledBack`: Title "The links could not be updated." Text "Something went wrong, and IYAL put everything back. Nothing was changed." Details = step and message. Button **OK**. | UNIT, UI | |
| UXC-FILEOPS-01-L18b | `rollbackFailed` (**data may be changed**): Title "The links could not be updated, and IYAL could not put everything back." Text "Some documents may have changed. IYAL kept a copy of the old documents. Do not edit these documents yet. Quit and open IYAL again, and IYAL will try to put them back. If that does not work, the old copies are in this folder:" followed by the backup path (selectable) and a button **Show in Finder**. Buttons **OK** (default) and **Show in Finder**. This text never says "nothing was changed". The same text with the name of the step is under Details. | UNIT, UI | |
| UXC-FILEOPS-01-L18c | `recoverFirst`: Title "IYAL must finish an earlier update first." Text "An earlier link update did not finish. IYAL will finish it now. Then try again." IYAL runs `LinkRewriteWriter.recover` at once; if it works, the sheet closes and the person tries again; if it fails, L18d. **At every app launch** IYAL runs recovery before the first window opens; if it puts documents back, a sheet says "IYAL finished an earlier link update and put back N documents." (OK). | UNIT, UI | |
| UXC-FILEOPS-01-L18d | `manifestInvalid`: Title "IYAL can't finish the earlier update." Text "The record of the earlier update is damaged. IYAL did not change any document now. The old copies are in this folder:" backup path, with **Show in Finder** and **OK**. Link updates stay off until the folder is empty (the person removes it in Finder, or IYAL does after the person clicks **Discard Old Copies** in this sheet, which asks once more). | UNIT, UI | |

### 8.5 Access, keyboard, test

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-FILEOPS-01-L19 | **Keyboard:** Return = Update Links, Esc = Cancel, Tab reaches the list, the disclosures, and all 3 buttons (A08). Space or Right/Left Arrow opens and closes a disclosure. **Cmd+Delete is not used** on this sheet. | UI | A08 |
| UXC-FILEOPS-01-L20 | **VoiceOver:** the sheet title and text are read when it opens. Each change row reads "Line 12. Was ../a.md. Now ../b/a.md." The warning block (L11) is read before the buttons. Increase Contrast and Reduce Motion follow A07. | MAN | A05, A07 |
| UXC-FILEOPS-01-L21 | **Test support (Iniya):** a fixture workspace with links in a sibling, a child folder, a parent folder, an image, a fenced block, front matter, an indented line, an unreadable file and an HTML link covers L02, L05 to L13. An app test double for `isBeingEdited` covers L14 and L17. UI items need a Mac run on the GitHub runner. | UNIT, UI | AC-WORK-007 |

### 8.6 Where it is built

Aravind builds this as LINKS-UI (the sheet view, the call to `LinkUpdateSession.prepare` off the main thread, `commit` with the backup folder in application storage, and the undo entry). The core API is in `Packages/DocumentEngine/Sources/MarkdownParser/Links/`. Core follow-up for Karthik: **LINKS-UI-F2** (see L14). Not in this slice: per-link ticking, Redo, link updates for Trash, and updates of links in files outside the workspace.

## 9. Symbolic links (SYMLINK-001)

| ID | Statement | Test |
|---|---|---|
| UXC-FILEOPS-01-Y01 | **Rename** and **Move to Trash** of a link row act on **the link itself**, never on its target. Trashing a link does not trash the file it points to. | UNIT |
| UXC-FILEOPS-01-Y02 | **New** inside a folder reached through a link is allowed only when the final target of that folder is inside the workspace. Otherwise E05 and the New items are disabled for that folder. | UNIT |
| UXC-FILEOPS-01-Y03 | **Move** into a link-to-folder is judged by the final target of the link; a target outside the workspace is refused with E05. A link that points at nothing is refused too. | UNIT |
| UXC-FILEOPS-01-Y04 | Links that leave the workspace stay visible with the S09 badge but their rows disable New, Move To and Rename-inside. Trash of the link itself is allowed. | UI |

## 10. Focus and accessibility

| ID | Statement | Test |
|---|---|---|
| UXC-FILEOPS-01-A01 | **Focus order for New:** sidebar row (new item) in name edit mode. After commit: file, content area; folder, the folder row. After Esc: same as commit (the item exists). | UI |
| UXC-FILEOPS-01-A02 | **Focus order for Rename:** name field. After Return or Esc, focus returns to the same row. | UI |
| UXC-FILEOPS-01-A03 | **After a sheet:** focus returns to the row (or the new row) that started the action. After Move to Trash it goes to the next row (D05). | UI |
| UXC-FILEOPS-01-A04 | The inline name field has the accessibility label "Name", value = the current text, and help "Press Return to save the name, Escape to keep the old name." (for a new item: "...to keep the default name.") | MAN |
| UXC-FILEOPS-01-A05 | VoiceOver announcements (polite, one per action, F25): create, rename, move and trash as in N08, V06 and "Moved N items to the Trash." Error text is read as part of the sheet. Name field messages (section 6) are announced when they appear. | MAN |
| UXC-FILEOPS-01-A06 | Every action works with the keyboard alone and with VoiceOver without drag (menus, shortcuts, Move To... if Q4 = A). | MAN |
| UXC-FILEOPS-01-A07 | Reduce Motion: new rows appear and disappear with no animation. Increase Contrast: the red and yellow field messages also carry an SF Symbol (so colour is never the only signal). | MAN |
| UXC-FILEOPS-01-A08 | Full Keyboard Access: Tab can reach the sheet buttons; Return and Esc work as stated per sheet. | MAN |

## 11. Out of scope here (and where it goes)

- **Copy and Duplicate**, Cut/Paste of files, and **dropping files from Finder into the sidebar** (copy from outside): not in M1-02. A dropped outside file stays rejected (S26, P-5). Kaviya may add a task.
- **Delete of the workspace folder itself**, multi-root, and **Trash emptying**: not in the app.
- **Tabs and many open documents** (M1-13): this contract only says what happens to the one open document (R05, R06, D04). M1-13 must revisit D04 and R05 for several open documents.
- **Rewriting links** (Q3 B): the owner chose it on 2026-12-27 (FILEOPS-LINKS-002). The UI contract (preview sheet, buttons, undo wording) is still to be written by Nila.
- **Git:** IYAL does not run Git. A new, renamed or trashed file shows in Git as the user would expect (new file, rename or delete). That is the user's content changing, not an app file.

## 12. Answer to M1-02: "create a workspace" (AC-WORK-001)

`[Q1]` Recommended: **yes, a New Folder step in the open panel is enough.**

- The Open Folder panel (UXC-SHELL-01 P02, `NSOpenPanel`) already supports **canCreateDirectories** (shows the system "New Folder" button). Set it **true**. The user makes a folder and opens it. This is a small amendment to P02 ("native panel only" stays true).
- AC-WORK-001 says "create a workspace and select a local folder" and then "opens that folder as a workspace". A new empty folder opened this way meets it: IYAL shows the empty-folder state (P13) and the user can use New Markdown File.
- IYAL writes nothing in the new folder when it opens it (P04, AC-WORK-008).
- The welcome window text stays "Open Folder...". It may add one line: "To start fresh, choose New Folder in the panel." (copy to be decided by review.)
- If the owner chooses B in Q1, this contract needs a new section (a "New Workspace..." step). No other part of this contract changes.

## 13. Native Mac UX: what departs and what does not

Nothing here is a material departure that I decided alone. The items that differ from Finder are listed so the owner sees them:

| Item | Finder / system habit | This contract | Where |
|---|---|---|---|
| Replace on name clash | Offered | Not offered (Keep Both or Cancel) | Q2 |
| Confirmation before Trash | None (Undo only) | Sheet, Cancel is default | Q5 |
| Cmd+N | New window, or new document | New Markdown File | section 3 |
| Return in the sidebar | Rename | Rename (a change from UXC-SHELL-01 K14 "go to content") | section 3 |
| Move To... | Not in Finder | Added | Q4 |
| New item | Create first, then name | Same | section 4 |

## 14. Test responsibility summary (for Iniya)

| Type | IDs |
|---|---|
| UNIT (core rules, no UI) | N01, N02, N06, U01, R02, R06, R08, V05, D01, D06, NR01..NR06, L01, L03, L05, Y01..Y03 |
| UI (XCUITest on the macOS runner) | T01..T05, M01..M06, N03..N05, N07, U01, R01..R03, R04..R07, V03, V04, V06, D02..D05, D07, E01..E09, L01, L02, Y04, NR01..NR07, A01..A03 |
| MAN (Mac only, VoiceOver, drag) | V01, V02, A04..A08, E10, N08, NR07 (Tamil) |
| Process | L04 |

`*` after a type (for example UI*) means the test runs only on the macOS runner or a Mac, and needs the real system (panels, Trash, volumes); it is not run on Linux. An ID with two types (UNIT, UI) has both tests. Each ID is listed above under every type its row names. A MAN item is never reported as passed from a Linux run.

## 15. Open items and risks

- **Return key meaning (K14 amendment):** the key that moves focus to the document must be chosen in M1-11. Until then, Tab from the sidebar is the working path. Owner approval is not needed (it is a shell detail), Aravind confirms feasibility.
- **Undo across a save:** undo of a Trash or a move after the file was edited elsewhere is "not offered" (D06). Karthik confirms the system gives the trashed URL needed to move it back.
- **Link scan cost** (L01) on big workspaces: 2 s time limit is a proposal; Karthik tests it on a fixture of 5,000 files.
- **Case-only rename on a case-insensitive disk** (R02): needs a real test on macOS CI. Tests must build case-only paths in the git index, not on disk.

## 16. Finding classification

| Class | Items |
|---|---|
| Confirmed existing requirement | FR-WS-003, AC-WORK-007, AC-WORK-001, AC-WORK-008, AC-WORK-009, SYMLINK-001 |
| Technical recommendation | T01..T05, N01..N08, R01..R08, V01..V06, D01..D07, NR01..NR07, E01..E10, Y01..Y04, A01..A08 |
| Proposed product change (owner question) | Q1..Q5 |
| Deferred decision | Copy/Duplicate and drops from Finder, tabs (M1-13), return-key focus path (M1-11) |
