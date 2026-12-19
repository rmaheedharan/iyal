# M1-12: Shell check against UXC-SHELL-01

**Author:** Nila (UX). **Date:** 2026-12-19. **Checked:** `Apps/macOS/IYAL/*.swift` on `release/2026-12-19` by reading the code. **Not checked:** the running app. Anything marked *Mac check* needs a look on a real Mac or the macOS CI run. This note changes no contract, no requirement and no acceptance criterion. Requirements: FR-WS-001, FR-WS-002.

## 1. Already matches the contract

- P15 "IYAL Can't Access This Folder" with Choose Folder Again and Open Privacy Settings.
- P17..P19 "Folder Not Found" with Locate Folder, Retry and Close Window (shown in the window, not at launch).
- P13 empty folder, P06 Open Recent (10 entries, Clear Menu last), S23 context menu, S06 other file types shown (not disabled).
- X05/X06 deleted-file banner: not modal, no focus change, polite announcement, text kept.
- X01 "Updated from disk" in the subtitle for 5 s. Sidebar selection survives live updates.

## 2. Gaps, as tasks

Priority: **H** = user sees it on every launch. **M** = noticeable. **L** = polish.

| Task | Gap (contract ID) | Evidence | Owner | Pri |
|---|---|---|---|---|
| M1-12a | No welcome state with one default **Open Folder…** button (P01, P10, K20). Today the sidebar says "No Folder Open" and the content says "Select a file". Cmd+O works. | `SidebarView.swift` emptyState; `WorkspaceView.swift` detail | Aravind | H |
| M1-12b | The quit alert (`IYALApp.swift`) is app-modal on purpose (UXC-EDIT-01 L04), so it is not a gap. Open panel is app-modal (`runModal`). Contract: a sheet on the window when one exists (3.1 step 2, K05). | `presentOpenFolderPanel`, `presentLocateFolderPanel` | Aravind | M |
| M1-12c | Minimum size is 520 x 320. Contract W03/W05: default 1180 x 760, minimum 760 x 480, content never under 480. No default size is set. | `.frame(minWidth: 520, minHeight: 320)` | Aravind | M |
| M1-12d | Title: contract W02 says file name as title and workspace name as subtitle. Today the title is the relative path (plus "— Edited"), and the subtitle is only used for the status notice. No real conflict: E01 only adds the Edited suffix. Follow W02 (file name as title, workspace name as subtitle) and keep the suffix. | `windowTitle` | Nila (decide), Aravind | M |
| M1-12e | Placeholder wording: "Select a file" should be "No Document Selected" / "Select a Markdown file in the sidebar." (P12). Unsupported file: "IYAL can't display this type of file yet." with Open with Default Application and Reveal in Finder (D06). | `WorkspaceView.swift` | Aravind | L |
| M1-12f | Read failure shows a modal alert "Could not open …". Contract D08: inline error with Try Again and Reveal in Finder, no modal. D04 (empty file), D07 (not UTF-8) and D09 (render failure) wording not seen in code. | `WorkspaceModel.swift:369-370` | Aravind | M |
| M1-12g | Menus missing: Reveal in Finder, Open with Default Application, Close All, Copy Path / Copy Relative Path (M13..M15, M26). Already in M1-11 F3, so link, do not duplicate. View items missing: Focus Sidebar/Document (Cmd+1/2), Next/Previous Region, Text Bigger/Smaller/Actual Size (M33..M36, A34). Settings window (M02) missing. | `IYALApp.swift` commands | Aravind | M |
| M1-12h | Toolbar and sidebar toggle: no explicit toolbar and no sidebar commands in code. NavigationSplitView may supply both. *Mac check* that the toggle exists, its label flips Show/Hide, and Ctrl+Cmd+S works (T01..T03, M30, M51). | grep `.toolbar`, `SidebarCommands`: none | Iniya (check) | M |
| M1-12i | Restoration: only the last folder reopens. Selected file, sidebar width and visibility, scroll position are not restored (R01, S28, R07). Needs app-owned storage, not the workspace. | `restoreAtLaunch` only | Karthik (state), Aravind | M |
| M1-12j | Accessibility identifiers `shell.*` (A37) do not exist; only `external-change-banner`. UI tests: one (`testLaunchShowsWindow`). Needed before any UI test of this list. Joins M1-25. | `accessibilityIdentifier` grep | Aravind, Iniya | M |
| M1-12k | Keyboard map in the sidebar and Tab / F6 focus loop (K02..K04, K10..K14) not verified. *Mac check*. | no custom key handling | Iniya | L |

Note: the contract was written for a read-only slice. The app now edits (plain text, monospaced). D-state rows about rendered Markdown are not due until M1-21. The rows above are the ones that still apply.

## 3. Review N4 from PR 58: save error sheet and banner together

**Decision (Nila): keep both. Shorten the sheet text.**

Before Aravind builds M1-12l, Nila amends UXC-EDIT-01 F01 in a small contract PR, because F01 fixes the sheet text today (Vignesh, PR 61).

- The sheet is required by UXC-EDIT-01 F01. The user pressed Save, so they need an answer right now: "could not be saved, your changes are still here". A banner alone is easy to miss.
- The banner is the lasting state. It says what happened to the file and what to do (Try Again, Close, or File > Save). It stays after the sheet is closed.
- So the two messages do different jobs. Showing both is correct. It must not look like two different errors.

Small fixes (task **M1-12l**, Aravind, L):

1. When a banner is also showing, the sheet text ends with "The message at the top of the window says what to do." The sheet keeps the system reason only once, and does not repeat the banner advice.
2. Do not post the banner's VoiceOver announcement while the sheet is open. Post it when the sheet closes, so the sheet is read first.
3. Keep OK as the default button. Focus goes back to the text after OK.
4. Iniya adds one UI test: failed save with a deleted file shows the sheet, then the banner remains after OK.

## 4. Decision for the contract (Nila)

Menu title: keep **Open Folder…** (as built). The contract says "Open Workspace…". Folder is the word on the open panel and on the welcome sentence. Nila will amend the contract text in a small docs PR. No acceptance criterion is affected.
