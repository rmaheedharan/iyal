# UXC-TABS-01: Native Window Tabs Contract

**Author:** Nila (UX). **Task:** TABS-0. **Decision:** TABS-WINDOW-001 (2026-12-29, owner). **Status:** DRAFT for review (Vignesh; Aravind and Karthik for feasibility). **Date:** 2026-12-29.
**Traces:** FR-WS-004, AC-WORK-016. **Feeds:** TABS-1 (Karthik: model; Aravind: windows). **Builds on:** UXC-SHELL-01 (W02, W08, P05), UXC-EDIT-01 (unsaved edits), UXC-FILEOPS-01 (rename, move, trash).

This is a UX contract, not an acceptance change. Words in quotes are the UI text; copy review may change words, not meaning. HIG facts are **UNVERIFIED** until a Mac with the macOS 26 SDK checks them.

## 1. The model (one sentence)

**One window per open document, and the system joins the windows of one workspace into tabs.** IYAL does not draw its own tab bar. It uses `NSWindow` tabbing (`tabbingMode`, `tabbingIdentifier`) so the Mac tab bar, Window menu, and View > Show Tab Bar work as in other Mac apps.

## 2. Rules

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-TABS-01-T01 | Each open document has its **own window**. All windows of the same workspace share one `tabbingIdentifier` (made from the workspace folder identity), so the system merges them into one tab group. Windows of different workspaces never merge. | UI | FR-WS-004 |
| UXC-TABS-01-T02 | **Opening a file from the sidebar:** a click selects it and shows it in the **current tab** (as today, UXC-EDIT-01-L01 applies). **Double-click**, **Cmd+Return**, or **Open in New Tab** (context menu and File menu, Cmd+T is not used for this) opens it in a **new tab** in the same window group, next to the current tab. If the file is already open in a tab, that tab is selected and no second tab is made. | UI | AC-WORK-016 |
| UXC-TABS-01-T03 | **Each tab keeps its own** text, unsaved edits, selection, scroll position, undo history, and Edited mark. Switching tabs changes none of them. | UI, UNIT | AC-WORK-016; UXC-EDIT-01 |
| UXC-TABS-01-T04 | **Switching by keyboard** uses the system shortcuts only: Ctrl+Tab and Ctrl+Shift+Tab, Cmd+Shift+] and Cmd+Shift+[, and Window > Select Next/Previous Tab. IYAL adds **Cmd+1 to Cmd+8** (tab 1 to 8) and **Cmd+9** (last tab) only if the system does not already own them; Aravind checks and records the result. Switching by mouse: click the tab. | UI, MAN | AC-WORK-016 |
| UXC-TABS-01-T05 | **Tab title** = the file name (truncated in the middle). The Edited mark shows as the system dot in the close button and the title reads `<name> — Edited` (UXC-EDIT-01-E01 to E03 apply to each tab). Two tabs with the same file name from different folders show the folder name as the window subtitle (W02). The window title and proxy icon follow the **selected** tab. | UI, MAN | W02; UXC-EDIT-01 |
| UXC-TABS-01-T06 | **Sidebar:** one sidebar row is selected: the row of the **selected tab**. Switching tabs moves the selection and keeps the folder expanded. An open file shows no extra mark in the sidebar. Files open in other tabs stay plain rows (no badges in this slice). | UI | UXC-EDIT-01-E05 |
| UXC-TABS-01-T07 | **Selection sync:** when the sidebar selection changes because of a tab switch, no "unsaved changes" sheet shows (nothing is lost, the other tab keeps its edits). | UI | UXC-EDIT-01-L01 |

## 3. Closing

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-TABS-01-C01 | **Cmd+W closes the selected tab** (the window). The close button of a tab does the same. If it is the last tab, W08 applies (app keeps running, no window). Option+Cmd+W (Close All) closes all windows of the group, one after another. | UI | W08 |
| UXC-TABS-01-C02 | **A tab with unsaved edits asks first** with the UXC-EDIT-01 sheet (Save, Don't Save, Cancel). The sheet is shown on **that tab's window**: the tab is brought to the front first, then the sheet shows. Other tabs are not changed. | UI | AC-WORK-016; UXC-EDIT-01 |
| UXC-TABS-01-C03 | **Close All, or Quit, with several edited tabs:** one sheet at a time, each tab brought to the front when its turn comes. **Cancel on any sheet stops the whole close or quit**; tabs already closed stay closed (their choice was made); the rest stay open with their edits. | UI | UXC-EDIT-01 |
| UXC-TABS-01-C04 | After closing a tab the system selects its neighbour. Keyboard focus goes into the editor of the now selected tab. The sidebar selection follows (T06). | UI | |
| UXC-TABS-01-C05 | **Closing the workspace** (File > Close Workspace, if present, or closing the last tab) does not delete or write anything in the workspace folder. | UI | AC-WORK-008 |

## 4. File changes while tabs are open

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-TABS-01-F01 | **Rename or move of an open file (also inside a folder):** its tab stays open, keeps text and edits, and the title follows the new name (UXC-FILEOPS-01-R05 to R07). Exception: Update Links is blocked while the file has unsaved edits (UXC-FILEOPS-01-L14). | UI | UXC-FILEOPS-01 |
| UXC-TABS-01-F02 | **Move to Trash of an open file:** the tab of a clean file closes. For a file with unsaved edits the Trash sheet says so (UXC-FILEOPS-01-D04), and the tab closes on confirm. Closing happens on the file's own window, and focus goes to the next tab. | UI | D04 |
| UXC-TABS-01-F03 | **File changed or deleted outside IYAL:** the banner of UXC-SHELL-01 (X05) shows **in that tab only**. Other tabs are not touched. A background tab shows the banner when it is selected. | UI | UXC-SHELL-01-X05 |

## 5. Restoration, opening, limits

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-TABS-01-R01 | **Restoring** after a restart reopens the workspace and the **tabs that were open, in the same order, with the same selected tab**. Only file identity and order are kept, in application storage (never in the workspace). A file that no longer exists is skipped without a message. Unsaved edits are restored only as far as UXC-AUTOSAVE-01 says. | UI, UNIT | AC-WORK-006 |
| UXC-TABS-01-R02 | **Opening the same workspace twice** still focuses the existing window group (P05). Opening a file from Finder or Dock that is inside an open workspace opens it as a **new tab** in that workspace; outside any open workspace it follows UXC-SHELL-01. | UI | P05 |
| UXC-TABS-01-R03 | **Limit:** no hard limit on tabs. With 20 or more tabs open, IYAL keeps only the **selected tab's** rendered view alive in full; others keep their text and state. (Memory limits are Aravind's note; this contract asks only that switching stays instant.) | UNIT | |
| UXC-TABS-01-R04 | **Dragging a tab out** makes it its own window; dragging a tab back merges it (system behaviour, tested as a smoke check). Tabs from different workspaces cannot merge (T01). | MAN | |
| UXC-TABS-01-R05 | **Full screen and tiling:** tabs work in full screen and in tiled windows. The tab bar is shown or hidden by the system View > Show/Hide Tab Bar. IYAL has no setting that hides it. | MAN | |

## 6. Menus and keyboard summary

File: **Open in New Tab** (Cmd+Return on a sidebar row), **Close Tab** (Cmd+W), **Close All** (Option+Cmd+W). Window (system): Select Next/Previous Tab, Move Tab to New Window, Merge All Windows. View (system): Show/Hide Tab Bar. Cmd+T is **not** "new tab with a new file" in this slice (New Markdown File stays as in UXC-FILEOPS-01).

## 7. Access

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-TABS-01-A01 | Every action works with keyboard alone and with VoiceOver (no drag needed). VoiceOver reads each tab as "<name>, tab, N of M" and "edited" when it has unsaved edits (system tab bar behaviour). | MAN | A06 of UXC-FILEOPS-01 |
| UXC-TABS-01-A02 | After a tab switch focus goes to the editor of the selected tab. VoiceOver says the new file name once (polite). | UI, MAN | |

## 8. Not in this slice

Split view of two files, pinned tabs, tab badges in the sidebar, and a tab list for different workspaces. Native tabs for the terminal or AI panel are not covered (they are not documents).

## 9. Test responsibility (for Iniya)

UNIT (Karthik, Linux): the tab model (open once per file, order, selected tab, restore list, neighbour on close). UI (macOS runner): T01 to T07, C01 to C05, F01 to F03, R01, R02. MAN: R04, R05, A01, shortcuts of T04. Windows with a case-only rename of an open file are covered by UXC-FILEOPS-01-R02.

## 10. Open items

1. T04: whether Cmd+1 to Cmd+9 are free (Aravind to check and record).
2. T05: proxy icon per tab (W02 is UNVERIFIED for the non-NSDocument model).
3. R01: edits restored after restart depend on UXC-AUTOSAVE-01 and the autosave audit (M1-31).
