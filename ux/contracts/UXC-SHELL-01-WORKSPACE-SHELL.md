# UXC-SHELL-01: Workspace Shell UX Interaction Contract

**Author:** Nila (UX). **Status:** DRAFT for Aravind (feasibility), Iniya (test mapping), Kaviya (scope). **Date:** 2026-12-05.
**Feeds:** SPK-SHELL-01 (M0), then M1 shell work. **Baseline:** macOS 26 minimum, Apple Silicon (D-05 working assumption; confirm in SPK-TOOL-01).

## 0. Status of this document (read first)

- This is a **UX contract**, not an acceptance specification. Every `UXC-SHELL-01-xxx` ID below is a UX contract item. **None of them adds, removes or changes any acceptance criterion** in `acceptance/**` (D-02: approved wording never changes). Where an item supports an existing AC, the AC ID is cited as traceability only. Iniya may map tests to these IDs; a failing UXC item is a design defect, not an AC failure, unless the cited AC is also failed on its own wording.
- It does not rewrite `ux/screens/UX-01`, `UX-03`, `UX-04`. It refines them for one vertical slice. Where this document is more specific than a screen spec, the screen spec's wording still stands and this document is the detailed reading of it. Conflicts are listed in section 14.
- Fact labels used below: **[HIG: page name]** = a Human Interface Guidelines convention; **UNVERIFIED** = I could not confirm it against the live HIG or SDK in this cloud session (no network access to developer.apple.com was used; HIG facts are from my working knowledge of the guidelines and must be re-checked on a Mac with the macOS 26 SDK docs before SPK-SHELL-01 exits). No HIG fact is marked verified in this document.
- Tags in section 15 follow the brief: Confirmed existing requirement / Technical recommendation / Proposed product change / Deferred decision.

### 0.1 Slice scope

In scope: choose and open a workspace folder; file-tree sidebar; open a Markdown file and show it **read-only or with basic display** (headings, paragraphs, lists, emphasis, code, links as text; no editing, no tables or diagrams rendering requirement); selection and open-document state; window restoration; menu bar; keyboard focus; VoiceOver for those elements.

Out of scope for this slice (own contracts later): editing, save/dirty (UX-22), conflict resolution UI (UX-17), file operations (UX-21), inspector, AI panel, terminal, command palette, tabs, Home/recents screen (UX-02), onboarding steps beyond the folder pick (UX-01 step 2 only), Preferences content (a Settings window may exist but is empty/placeholder).

### 0.2 Model-neutral rule

SPK-SHELL-01 has not yet chosen the document/window model (AR-01/AR-02 options A/B/C in M0-03). This contract is written for **one window per workspace, with a sidebar (leading) and a content area**, and does not depend on `DocumentGroup`, `NSDocument` or hand-rolled windows. Native window tabbing is out of the slice (M0-02 F30 option A or B decided later). Nothing here may be satisfied by creating files inside the workspace (ADR-004, AC-WORK-013/014); every state below is stored in app-owned storage (CLAUDE.md invariant, AC-WORK-010).

## 1. Element inventory and ID scheme

| Prefix | Area |
|---|---|
| `-W` | Window, sizing, full screen, title area |
| `-P` | Workspace open/pick flow and workspace-level states |
| `-S` | Sidebar file tree |
| `-D` | Document content area (read-only/basic display) |
| `-T` | Toolbar |
| `-M` | Menu bar |
| `-K` | Keyboard and focus |
| `-A` | Accessibility (VoiceOver, appearance, motion) |
| `-R` | Window and state restoration |
| `-X` | External change while a document is shown (D9(b) behaviour) |

Test column legend: **UI** = XCUITest-capable on the GitHub-hosted `macos-26` runner; **UI*** = XCUITest with caveats (stated); **SNAP** = screenshot comparison at defined sizes (Iniya owns baselines); **MAN** = manual check on a Mac with the stated tool (VoiceOver, Full Keyboard Access, Instruments); **UNIT** = non-UI structural/logic test (view model, no AppKit needed, can run on Linux if Karthik/Aravind keep the logic in portable modules; otherwise macOS CI). Never claim a MAN item passed from a Linux run.

## 2. Window (`-W`)

Closes: M0-02 F33 (toolbar/glass contract), F31 (minimums, partial), F38 (restoration, with section 11), UX-F30 deferred part.

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-W01 | The workspace window uses the standard macOS title bar, traffic-light controls, standard zoom/minimise/close behaviour, and system full screen. No custom window chrome or custom title bar drawing. | UI (window buttons exist, full screen toggles); MAN (visual) | UX-03 Layout; UX spec 4; HIG: Windows, Toolbars |
| UXC-SHELL-01-W02 | The window title is the workspace folder name when no document is open, and the document file name when one is open. The subtitle shows the workspace folder name when a document is open. The title area shows the proxy icon for the open file (native proxy-icon drag/Cmd-click path menu). If the file name is long it truncates in the middle, not the end. | UI (title/subtitle value); MAN (proxy icon path menu) | F33; HIG: Windows (title). Proxy-icon behaviour with a non-NSDocument model: UNVERIFIED, Aravind to confirm feasibility; if infeasible record as a defect against W02 not a silent drop |
| UXC-SHELL-01-W03 | Default window size 1180 x 760 pt; minimum content size 760 x 480 pt; there is no maximum. These are **proposals** to be tuned in SPK-SHELL-01 and approved by Iniya/Kaviya as the AC-UX-006 "approved sizes" (see section 14, open item OI-1). | UI (assert `frame` at launch, and that resize below minimum clamps) | AC-UX-006 (traceability only); M0-03 Q on approved sizes |
| UXC-SHELL-01-W04 | Test sizes for AC-UX-006 mapping: Compact 760 x 520, Standard 1180 x 760, Large 1800 x 1100, Full screen (display native), and a tiled half-screen window (system tiling, about half of a 1440 x 900 display). | UI* (set window size via accessibility; full screen and tiling require a real window server, which the GitHub macOS runner has but with a virtual display of unknown size, UNVERIFIED); SNAP; MAN for tiling | AC-UX-006; UX spec 13 |
| UXC-SHELL-01-W05 | At every test size the document content area is at least 480 pt wide. When the window is narrowed, the order of collapse is: (1) sidebar shrinks to its minimum width (200 pt); (2) the sidebar auto-collapses (user can re-show it; the collapse is not persisted as the user's choice); no other panel exists in this slice. The content area never drops below 480 pt while the sidebar is visible; if it would, the sidebar overlays or collapses per system split-view behaviour. | UI (read frames at W04 sizes) | UX-03 Behavior "useful minimum document canvas"; F31 |
| UXC-SHELL-01-W06 | Window resizing does not lose the selected sidebar row, the open document, scroll position or keyboard focus. | UI (focus element identity before/after resize) | UX-03; AC-UX-003 |
| UXC-SHELL-01-W07 | Sidebar and toolbar use the system split-view sidebar item and system toolbar. No custom background, blur or tint is painted behind the toolbar or sidebar; no extra blur is stacked on system Liquid Glass. Content in the sidebar uses system materials only. | MAN (visual, Light/Dark, Increase Contrast, Reduce Transparency); code review check (no custom `NSVisualEffectView` behind toolbar) | F33; HIG: Materials, Sidebars, Toolbars (Liquid Glass wording for macOS 26 UNVERIFIED) |
| UXC-SHELL-01-W08 | Cmd+W closes the window. If the workspace window is the last window, the app stays running with the standard no-window state (menu bar present, Dock icon, File > Open Workspace enabled) unless the user quits; the Open-folder flow (section 3) is shown by reopening via Dock click or File > Open. This matches native document-style apps. Closing the last window is the working assumption for UX-24 and is **provisional** pending the terminal lifecycle decision (F38). | UI (app not terminated after last window closes; menu items enabled) | F38; UX-24 (not yet authored) |

## 3. Workspace open flow and workspace-level states (`-P`)

Closes: M0-02 F09 (permission, volume rows), F38 (revalidate on open). Refines UX-01 flow step 2, states "Folder access denied" and "Unsupported or read-only folder"; AC-WORK-001/002/003.

### 3.1 Flow

1. First launch, no workspace: the app shows a single **welcome window** (UX-02 reduced form) with a title, one sentence ("Open a folder of Markdown files. Your files stay ordinary files."), and two buttons: **Open Folder...** (default, prominent) and a secondary link-style **Learn about workspaces** only if help content exists (otherwise omit the secondary). No account, AI or privacy step appears before the first document can be read (UX-01 AC "reach a blank document without configuring AI"; in this slice read-only display counts as reaching a document).
2. Open Folder... uses `NSOpenPanel` (canChooseDirectories true, canChooseFiles false, allowsMultipleSelection false, prompt "Open"). Message text: "Choose a folder to use as your workspace." The panel is document-modal as a sheet on the welcome/workspace window where a window exists, otherwise app-modal (the only legitimate app-modal case, F35). **Native panel only; no custom folder browser.** (AC-WORK-003.)
3. On success the window becomes the workspace window (the welcome window is the same window, replaced in place, not a second window). Sidebar loads (section 5) and selection is empty (no document auto-opened except on restoration, section 11).
4. File > Open Workspace... (Cmd+O) while a workspace window is open opens the picked folder in a **new window**, unless that folder is already open, in which case the existing window is brought forward (no duplicate windows for one root). Opening a folder nested inside, or a parent of, an open workspace is allowed as a separate window (no merge). **Multi-root ("Add Folder to Workspace") is not in approved specs and is not in this contract** (see PROPOSED section, P-2).
5. Drag-and-drop: dropping a folder on the Dock icon, or on the welcome window, opens it as in step 3. Dropping a folder on an existing workspace window's sidebar does nothing in this slice (no file operations, M0-02 F36 deferred) and the cursor shows the not-allowed state. A dropped file is rejected with the not-allowed cursor in this slice (avoids creating an implicit workspace; decision deferred, OI-3).

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-P01 | First launch with no stored workspace shows the welcome window with exactly one default action, "Open Folder...", reachable by Return and by Cmd+O. | UI | UX-01 flow 2; AC-WORK-001 |
| UXC-SHELL-01-P02 | Folder selection is the system open panel. The app never presents a custom path text field as the primary way to choose a folder. | UI* (the open panel is out-of-process; XCUITest can drive it via the app's panel and set the path with Cmd+Shift+G; test for panel existence and result) | AC-WORK-003 |
| UXC-SHELL-01-P03 | Cancelling the panel returns to the previous state with no change, no alert, and focus returned to the control that opened it (button or menu has no focus target; for menu invocation focus returns to the previously focused element in the window). | UI | AC-UX-003 |
| UXC-SHELL-01-P04 | Opening a folder never writes, renames or creates anything inside it. Verified by comparing a directory listing and `git status --porcelain` of the fixture before/after. | UNIT/UI* (script; runs on macOS CI and on Mac) | AC-WORK-002, 013, 014; ADR-004 |
| UXC-SHELL-01-P05 | Opening the same folder twice focuses the existing window instead of opening a second one. | UI | Section 3.1 step 4 (Technical recommendation) |
| UXC-SHELL-01-P06 | Open Recent (File menu) lists up to 10 workspaces from app-owned storage, most recent first, with "Clear Menu" last. Recent entries are display names with full path in the tooltip, and VoiceOver reads "name, path". An entry whose folder is missing shows state P-ERR-MISSING (below) when chosen, and is not silently removed. | UI (menu items); the recents data lives outside the workspace (AC-WORK-010) | PRD P1 recents; F09; HIG: Menus (Open Recent). Provide only if Karthik's registry exists in the slice; otherwise the submenu shows "No Recent Workspaces" disabled |

### 3.2 Workspace-level states

Each state appears in the **content area** of the workspace window (and as the sidebar's empty/placeholder content where noted), as native empty-state content (centered, SF Symbol, title, one-line explanation, at most two buttons). Not an alert, except where stated. Text is the contract; wording may be refined by copy review but must keep meaning.

| State | Trigger | Sidebar | Content area | Actions | ID |
|---|---|---|---|---|---|
| Welcome (none open) | No workspace | n/a (welcome window) | See flow | Open Folder... | UXC-SHELL-01-P10 |
| Loading | Folder chosen, enumeration > 250 ms | Indeterminate progress indicator (spinner) with text "Loading <name>..." and the folder name already in the title | "Loading" placeholder is blank (no flashing) | Cancel button appears only after 2 s and returns to previous state | UXC-SHELL-01-P11 |
| Populated, nothing selected | Loaded | Tree | Placeholder: "No Document Selected" / "Select a Markdown file in the sidebar." | none | UXC-SHELL-01-P12 |
| Empty folder | Loaded, zero visible entries | "No Files" text row | "This folder is empty." | Reveal in Finder | UXC-SHELL-01-P13 |
| No Markdown files | Entries exist but none `.md`/`.markdown` | tree shows entries | "No Markdown documents here." | Reveal in Finder | UXC-SHELL-01-P14 |
| Permission denied (initial) | OS denies enumeration (for example macOS privacy protection on Desktop, Documents, Downloads, iCloud, removable volumes; or POSIX denial) | "Access Needed" row | Title "IYAL Can't Access This Folder"; text "macOS did not allow access. Choose the folder again, or allow access in System Settings > Privacy & Security > Files and Folders." (exact pane path UNVERIFIED for macOS 26) | **Choose Folder Again...** (default), **Open Privacy Settings** | UXC-SHELL-01-P15 |
| Permission revoked while open | Enumeration or read starts failing | Existing tree remains visible but marked stale: banner at top of content area "Access to this folder was removed." | Open document stays displayed (buffer retained in memory) | Reconnect (same as P15 primary) | UXC-SHELL-01-P16 |
| Folder missing or moved | Path no longer exists at open or at restoration; or removed while open | Sidebar replaced by "Folder Not Found" row with the last known name | Title "Can't Find "<name>""; text "The folder was moved, renamed or deleted. Last known location: <path>." | **Locate Folder...** (opens the system panel pre-set to the parent folder, relink; default), **Close Window**; **Remove from Recents** only in the recents context | UXC-SHELL-01-P17 |
| Volume unavailable | Path on unmounted or offline volume (external disk, network share) | Sidebar shows workspace name with "Unavailable" secondary text | "<Volume> is not available. Reconnect it and IYAL will refresh automatically." | Locate Folder..., Retry | UXC-SHELL-01-P18 |
| Not a folder / file replaced folder | Path is now a file | as P17 | as P17 with wording "This location is no longer a folder." | Locate Folder... | UXC-SHELL-01-P19 |
| Read-only folder | Not writable | Normal tree | **No banner in this slice** (read-only display is the slice behaviour). From the editing milestone onward a read-only notice is required (F09), recorded here so it is not forgotten | none | UXC-SHELL-01-P20 |
| Cloud placeholder (not downloaded) | iCloud/File Provider item not local | Row shows a cloud-download SF Symbol with accessibility label "Not downloaded" | Selecting shows progress with Cancel while downloading, or an error state D-ERR-READ | Download | UXC-SHELL-01-P21 (deferred if the platform check is not feasible in the slice; mark as DEFERRED not omitted) |

- All states above are recoverable without quitting; none uses a modal alert except the first-launch open panel.
- The state change is announced to VoiceOver (section 10) and the first focusable control of the state (the default button) is the initial focus target after the state appears **only if the user had no focus elsewhere in the window**; otherwise focus is left where it is and VoiceOver is notified (avoid stealing focus).
- For P15, P17, P18 the window title still shows the folder's last known name, so window identity is stable.

## 4. Toolbar (`-T`)

Closes: M0-02 F33 (toolbar contract). HIG: Toolbars (macOS 26 toolbar item grouping with Liquid Glass: UNVERIFIED).

Items (slice), left to right in the system toolbar:

1. **Sidebar toggle** (system sidebar toggle item, SF Symbol `sidebar.leading`; use the system-provided `toggleSidebar` item rather than a custom button). Label "Show/Hide Sidebar".
2. (Flexible space; document title area is system provided.)
3. **Reveal in Finder** (SF Symbol `folder`/`arrow.right.circle` style per system convention; **UNVERIFIED symbol name, designer to choose from SF Symbols app on Mac**). Enabled only when a document or folder is selected. Tooltip "Reveal in Finder". Only if Aravind judges it high-frequency; otherwise omit (Technical recommendation: omit from toolbar, keep in menu and context menu to keep the toolbar minimal). **Default decision: omit.** The slice toolbar therefore contains the sidebar toggle only. This is deliberate: "toolbar contains high-frequency actions only" (UX spec 4).

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-T01 | The toolbar contains only the system sidebar-toggle item in the slice. Future items are added only with a menu bar equivalent (F14 rule: every toolbar action also exists in the menu bar with identical enablement). | UI (toolbar button count) | UX spec 4; F14 |
| UXC-SHELL-01-T02 | Every toolbar item has a visible tooltip, an accessibility label, and an `NSToolbarItem` label for customization; the toggle's label changes between "Show Sidebar" and "Hide Sidebar" to reflect the next action, matching the menu item title. | UI (label values) | HIG: Toolbars; AC-UX-002 |
| UXC-SHELL-01-T03 | The sidebar toggle never takes keyboard focus away from the content area when activated by mouse (toolbar clicks do not change first responder). Keyboard focus follows section 9 when activated by keyboard. | UI (first responder before/after) | UX-04 AC "No focus loss after toolbar/menu operations" (adjacent) |
| UXC-SHELL-01-T04 | Toolbar customization and "Reduce toolbar" states: none required in the slice (a single item). If the system provides Customize Toolbar the menu item exists and is enabled; if not, the item is disabled, not hidden. | UI (menu item state) | HIG: Toolbars; Appendix A rule: never hide, disable |

## 5. Sidebar file tree (`-S`)

Closes: M0-02 F12 (empty states, partial), F09 (row states), F19 (focus), F25 (VoiceOver). Refines UX-03 "Leading sidebar".

### 5.1 Structure

- Native sidebar, source-list style, as the leading split-view item (SwiftUI `List` with `.sidebar` style on `OutlineGroup`/children, or `NSOutlineView` source list; framework decided in SPK-SHELL-01; the contract is framework-neutral).
- One section header per workspace root (the workspace name, with the standard collapsible header). **Single root in this slice.** The root header is not a selectable file row.
- Rows: disclosure triangle (folders only), SF Symbol icon (folder, document, generic file, image), name, no trailing badges in this slice except the cloud and symlink badges in states below.
- Sort: folders first, then files, each case-insensitive, locale-aware natural numeric sort ("2.md" before "10.md"). Hidden files (names beginning with a dot) and the `.git` directory are not shown. Package-like directories are shown as folders (not opened as packages). No user control in this slice.
- File display names are the real file names including extension (UX principle: documents are ordinary files); do not strip `.md`.
- Width: default 240 pt, minimum 200 pt, maximum 400 pt; user-resizable; the width is restored (section 11).
- Row height and font are the system sidebar default for the user's Sidebar icon size setting (System Settings > Appearance); the app does not override.

### 5.2 Row states

| State | Visual and behaviour | ID |
|---|---|---|
| Default | Name, icon | UXC-SHELL-01-S01 |
| Hover | System hover feedback only; no custom hover colour. Tooltip with full name after delay when truncated, and full relative path | UXC-SHELL-01-S02 |
| Selected, sidebar focused | System accent selection highlight (follows user Accent Color and "Sidebar icon size") | UXC-SHELL-01-S03 |
| Selected, sidebar not focused | System inactive selection (grey), selection must remain **visible** and be preserved | UXC-SHELL-01-S04 |
| Keyboard focus | Selection and focus are the same in a source list (focus ring shown as system draws for the table/outline when Full Keyboard Access is on) | UXC-SHELL-01-S05 |
| Disabled | **No disabled rows.** Unsupported file types are shown normally and select to the unsupported placeholder (D11). Rationale: disabled rows are skipped by VoiceOver and keyboard in some controls, hiding that the file exists | UXC-SHELL-01-S06 |
| Loading children | A folder with children still enumerating shows an inline small progress indicator in place of its disclosure triangle only if enumeration > 250 ms; row remains operable | UXC-SHELL-01-S07 |
| Unreadable child folder | Folder row shows a warning SF Symbol and accessibility label "Can't be read"; expanding shows a single non-selectable "Access Needed" child row (wording matches P15) and does not break siblings | UXC-SHELL-01-S08 |
| Symlink / alias | Badge SF Symbol arrow overlay; accessibility label "<name>, alias to <target-name>"; selecting a symlink to a file displays the target; symlink to folder is expandable with cycle protection (never recurse into an ancestor; show the row with "Cycle" detail label and not expandable). Save-through-link is not relevant in read-only slice | UXC-SHELL-01-S09 |
| Name collision/Unicode | Names are shown as the file system provides (NFC/NFD normalised for display only), Tamil and emoji names render with system fallback fonts and are never truncated at a grapheme cluster | UXC-SHELL-01-S10 |
| Very large folder | Lazy enumeration; the tree for 500 files must expand in < 300 ms p95 (SPK-SHELL-01 gate); for > 5,000 entries in one folder show a footer row "Showing first 5,000 of N" (N known after count) with VoiceOver label; threshold is a **proposal** pending benchmarks (F08) | UXC-SHELL-01-S11 |
| Rename/delete/new | **Not available in this slice.** Context menu items for these are absent in the slice and listed as "arrives with UX-21". Do not show disabled stubs | UXC-SHELL-01-S12 |

### 5.3 Behaviours

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-S20 | Single click on a Markdown file row selects it and displays it in the content area (selection drives content, as in Notes and Finder column preview). No double-click is required. Double-click on a file does the same (no second action). Double-click on a folder toggles expansion. | UI | UX-03 |
| UXC-SHELL-01-S21 | Selecting a different row replaces the content-area document; selection of the previous row is not retained as a tab (tabs are out of slice). Per-document scroll position is remembered for the session (and restored per section 11 for the last selected). | UI | UX-03 "preserve selection and scroll position" |
| UXC-SHELL-01-S22 | Selecting a folder row only selects it; the content area keeps showing the previously displayed document (selection of a folder never blanks the content). The Reveal/Copy Path commands act on the selected row. | UI | Technical recommendation |
| UXC-SHELL-01-S23 | Context menu on a row (right-click, Ctrl-click, and the Menu key / Shift+F10 equivalent: Ctrl+Return is not used): **Reveal in Finder**, **Copy Path** (full POSIX path), **Copy Relative Path**; for a file also **Open with Default Application**. Same enablement as the equivalent File/Edit menu items. Context menu on blank sidebar area shows only Reveal Workspace in Finder. | UI (menu items) | F14 rule; HIG: Context menus |
| UXC-SHELL-01-S24 | Sidebar updates when the file system changes (add, remove, rename by Finder/terminal/Git) within 2 s of the OS event, **without losing the current selection or scroll position**; if the selected file was removed, see X05. Updates do not animate rows unless Reduce Motion is off, and then only the system's default row insertion/removal animation. | UI* (touch files from the test process; timing depends on the CI runner file events) | AC-WORK-006 related; F29 |
| UXC-SHELL-01-S25 | Empty section states per section 3.2 (P13/P14). The sidebar never shows a blank white or empty list without text. | UI | F12 |
| UXC-SHELL-01-S26 | Drag out of the sidebar (to Finder or the Dock) is permitted as the system standard file drag (copy semantics, the file URL), no custom drag in the slice; drag **into** is rejected (P-5). | MAN (drag with real pointer) | F36 deferred |
| UXC-SHELL-01-S27 | The sidebar does not become a second content canvas: it contains no previews, thumbnails or snippets of document text in the slice. | MAN (review) | UX-03 AC |
| UXC-SHELL-01-S28 | Sidebar scroll position, expansion state and selection are restored per section 11, and changing the user's sidebar visibility is restored as a user choice. | UI* (relaunch test) | UX-03 restoration |

### 5.4 Keyboard behaviour in the sidebar

Conventions follow the system outline/source list behaviour. **HIG: Sidebars, Outline views, Keyboard** convention recalled; key-by-key verification against the macOS 26 AppKit behaviour is UNVERIFIED and is an explicit SPK-SHELL-01 exit check.

| Key | Behaviour | ID |
|---|---|---|
| Up/Down | Move selection to previous/next visible row; selection change opens the document (live open) | UXC-SHELL-01-K10 |
| Right | On collapsed folder: expand. On expanded folder: move to first child. On file: no-op | UXC-SHELL-01-K11 |
| Left | On expanded folder: collapse. On collapsed folder or file: select parent folder | UXC-SHELL-01-K12 |
| Option+Right / Option+Left | Expand / collapse all descendants of the selected folder (Finder list view convention; UNVERIFIED for outline view in SwiftUI). If infeasible, omit; do not substitute another key | UXC-SHELL-01-K13 |
| Return | On file: move keyboard focus to the content area (document is already displayed). On folder: toggle expansion. (Not "rename": rename is out of slice; when UX-21 arrives Return becomes rename, as in Finder, and this row must be revised via a contract amendment, not silently.) | UXC-SHELL-01-K14 |
| Space | Reserved for Quick Look; **unassigned in the slice** (no action, no beep other than the system's) | UXC-SHELL-01-K15 |
| Home / End / Page Up / Page Down | Standard list navigation | UXC-SHELL-01-K16 |
| Type-select | Typing characters selects the next row whose name begins with the typed string (system behaviour, 1 s reset). IME composition is not intercepted | UXC-SHELL-01-K17 |
| Cmd+Down | Move focus to the content area (Finder "open" analogue is Cmd+Down; here it is the same as Return on a file). UNVERIFIED as a convention in a source list; treated as a proposal, otherwise omit | UXC-SHELL-01-K18 |
| Esc | No effect in the sidebar (nothing to dismiss) | UXC-SHELL-01-K19 |

## 6. Content area: document display (`-D`)

Closes: M0-02 F06 (display part of Clean state), F08 (large, partially), F09 (non-text states). Refines UX-04 for **read-only/basic display**. The editing contract is UX-04 and a later contract.

### 6.1 Layout

- Content area is a single scrolling column of rendered text, centered, with a readable line length of at most 72 em (about 700 pt at body size) and side margins that grow with window width; below 760 pt content width the column fills the width with 24 pt margins. (Design-system number; confirm in the design-system typography work, section 9 of DESIGN_SYSTEM is not yet numeric.)
- Typography: system fonts and text styles for the slice (design system section 3 says editorial type scale is defined later; the slice uses System Font body 14 pt-equivalent and the user's text-size preference where the framework supports it; **macOS does not have iOS Dynamic Type, see F22**, so "Make Text Bigger/Smaller" (View menu, Cmd+ plus and Cmd+ minus) is the in-app text-size control and its value is restored).
- Source syntax is not shown (headings are styled, emphasis is italic/bold, no `#` or `*` characters) for supported baseline constructs. **Unsupported or unrenderable constructs** (tables, diagrams, HTML blocks, footnotes, front matter) are shown in a clearly labelled **source-preserving block**: monospaced, bordered by a subtle system separator, with an accessibility label "Unsupported content, shown as source" and no editing. This keeps UX-04 "unsupported syntax survives" and "safe fallback" visible rather than silently dropped. In the read-only slice nothing is saved so preservation is trivially met; the **display** requirement is the contract.
- Text is selectable and copyable (Cmd+C copies the plain text of the selection, Cmd+A selects all in the document). No editing, no caret. Links are shown with link styling and activate on Cmd+click only in the slice (plain click does nothing, so reading is not disrupted; click on a link shows the destination in the status tooltip). External URLs open in the default browser **only after an explicit user action** (Cmd+click); no automatic fetch of any remote content, including images (images with remote URLs show a placeholder with the alt text and no network request) - privacy invariant: no unexpected data transfer. Relative images inside the workspace render; images that cannot be found show "Image not found: <path>" placeholder.
- Read-only indication: the content area has a persistent, quiet text label in the title/subtitle region "Read Only" is **not** shown in the slice (the whole slice is read-only and the label would be noise); when editing arrives, the document-level read-only state follows F09. The slice's known limitation is shown once in Help (not in UI).

### 6.2 States

| State | Presentation | ID |
|---|---|---|
| No selection | "No Document Selected" placeholder (P12) | UXC-SHELL-01-D01 |
| Loading | If parse/render > 250 ms: inline indeterminate progress centered with the file name; if > 1 s add Cancel; cancelling leaves the previous document displayed and the sidebar selection reverted to the previous row | UXC-SHELL-01-D02 |
| Populated | Rendered document, scrolled to top (or remembered position) | UXC-SHELL-01-D03 |
| Empty file (0 bytes) | "This document is empty." (secondary text) | UXC-SHELL-01-D04 |
| Large file | Above a threshold (TBD from benchmarks, F08; proposal 2 MB or 20,000 lines) display an inline banner at top of the content area: "Large document: some features are reduced." No feature list in the slice because no reduced features exist yet; the banner is only for the editing milestone. In the slice the contract is that the document still opens and scrolling stays responsive (AC-NFR-001) | UXC-SHELL-01-D05 |
| Unsupported file type (not Markdown) | Centered: icon, name, "IYAL can't display this type of file yet." Buttons: **Open with Default Application** (default), **Reveal in Finder**. Images (png, jpg, svg, gif, pdf) are **also** treated as unsupported in the slice (asset browser UX-13 is later) | UXC-SHELL-01-D06 |
| Binary or non-UTF-8 `.md` | "This file isn't valid UTF-8 text, so IYAL won't open it as a document." Buttons as D06. Never guess an encoding and never rewrite (F09) | UXC-SHELL-01-D07 |
| Read error | File deleted between selection and read, permission denied, I/O error: error text with the specific reason class ("The file no longer exists" / "You don't have permission to read this file" / "The file could not be read") and **Try Again** and **Reveal in Finder**. No modal alert | UXC-SHELL-01-D08 (D-ERR-READ) |
| Render failure | Parser or renderer throws: show the whole file as plain monospaced source with a banner "This document couldn't be displayed as formatted text. Showing it as plain text." Never an empty window | UXC-SHELL-01-D09 |
| Disabled | The content area is not disabled in any state; text is always selectable if present | UXC-SHELL-01-D10 |
| Unsupported placeholder wording for directories | Selecting a folder never changes the content area (S22) | UXC-SHELL-01-D11 |
| Focus | See section 9; content area is a single Tab stop and shows a system focus ring only when Full Keyboard Access/keyboard focus is on it; scrolling keys work (Space, Shift+Space, Page Up/Down, Home/End, arrows) | UXC-SHELL-01-D12 |
| Selection | System text selection colour; inactive-window selection follows the system | UXC-SHELL-01-D13 |
| Hover | Links show pointing-hand cursor only with Cmd held; otherwise I-beam. Images show default arrow | UXC-SHELL-01-D14 |

## 7. External file change while displayed (`-X`) and D9(b)

Contract for the read-only slice; the dirty/conflict variants arrive with UX-17/22 (do not implement here). Refs: AC-WORK-006 (traceability), M0-02 F06, M0-16b section on autosave and external reload.

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-X01 | **Clean document, file content changed on disk** (the only possible case in the read-only slice): the app refreshes the displayed content without a modal, **and tells the user non-modally** (see section 12 D9(b) recommendation): status text "Updated from disk" in the window subtitle (replaces the folder name subtitle for 5 s, then reverts), a polite VoiceOver announcement "<name> updated from disk", and Edit > Undo Reload is **not** offered in the read-only slice (nothing to undo). Scroll position is preserved by anchoring to the nearest heading, falling back to the same relative offset; text selection is preserved if its range still exists, otherwise cleared with no error. | UI* (modify file from the test process; assert subtitle and refreshed text); MAN (VoiceOver announcement) | F06; AC-WORK-006 |
| UXC-SHELL-01-X02 | Changes are debounced: the display waits for 300 ms of quiescence (and a hard cap of 2 s) so a tool streaming writes (an AI TUI, `git checkout`) does not cause flicker or a half-written display. If the content read at refresh time fails to parse or is mid-write (size shrinks to 0 while a replacement write is in progress), the previous display is kept and the refresh retried once after 500 ms. | UNIT (fake file source) | Technical recommendation |
| UXC-SHELL-01-X03 | Reload never moves focus, never resets sidebar selection, never scrolls to top unless the file is shorter than the scroll offset. | UI | AC-UX-003 |
| UXC-SHELL-01-X04 | Two or more changes inside the display window do not stack announcements: at most one VoiceOver announcement per 3 s per document. | MAN | F25 |
| UXC-SHELL-01-X05 | **Displayed file deleted or moved on disk:** the displayed content stays (it is the user's buffer), the sidebar row disappears or updates on the next event, and an inline banner is shown at the top of the content area: "<name> was moved or deleted. This is a copy of what was last on disk." with buttons **Reveal in Finder** (only if a moved target is known) and **Close**. Close returns to the "No Document Selected" placeholder. | UI* | F06 (externally deleted/moved) |
| UXC-SHELL-01-X06 | The banner in X05 is not modal, does not move focus, and is announced politely. | MAN | F35 |

## 8. Menu bar (`-M`)

Closes: M0-02 F14 (menu bar, slice subset), F16 (validation, slice subset), Appendix A rule set. Refines UX spec section 9. **HIG: The menu bar, Menus, Keyboard (standard shortcuts)**; macOS 26 specifics (for example menu item icons that Apple added in macOS 26): UNVERIFIED. Every item below has one **action path** shared with toolbar or context menu where one exists (F16).

Rules for every menu item (UXC-SHELL-01-M00): (a) never hidden when unavailable, it is disabled; (b) title is a verb phrase in Title Case with ellipsis only when more input is required; (c) no Ctrl+letter alone shortcut (reserved, F15); (d) no shortcut requires the function row; (e) the menus listed below exist even if all of their non-slice items are absent: **standard system menus are always present**: App, File, Edit, View, Window, Help (Format, Insert, Diagram, AI and Terminal menus are **not present** in the slice; they must not appear as empty menus).
Test for M00: UI (enumerate menu bar items and item enablement).

### 8.1 App menu "IYAL"

| Item | Shortcut | Enabled when | ID |
|---|---|---|---|
| About IYAL | none | always | UXC-SHELL-01-M01 |
| Settings... | Cmd+, | always. Opens the Settings window (placeholder with a single text "No settings yet" is acceptable in the slice) | UXC-SHELL-01-M02 |
| Services | none | system provided; enabled per context | M03 |
| Hide IYAL / Hide Others / Show All | Cmd+H / Opt+Cmd+H / none | always (system) | M04 |
| Quit IYAL | Cmd+Q | always | M05 |

Settings placement and the Cmd+, shortcut are standard **[HIG: The menu bar, Settings]**. The app-menu title is the app name.

### 8.2 File

| Item | Shortcut | Enabled when | ID |
|---|---|---|---|
| Open Workspace... | Cmd+O | always (including with no windows) | UXC-SHELL-01-M10 |
| Open Recent | submenu | enabled when at least one recent exists; otherwise a single disabled "No Recent Workspaces" item. Last item "Clear Menu" | M11 |
| Close | Cmd+W | a window is key | M12 |
| Close All | Opt+Cmd+W | at least one window | M13 |
| Reveal in Finder | Cmd+Opt+R (**proposal**; Finder uses Cmd+R for "Show Original", Safari uses Cmd+Opt+R; verify for conflict) | a row is selected or a document is displayed | M14 |
| Open with Default Application | none | selected row is a file | M15 |
| Copy Path / Copy Relative Path | none | Edit menu alternative: **placed in Edit**, not File, to avoid duplication, see 8.3 | - |

Items **not present** in the slice (no disabled stub): New Document, New Folder, Save, Revert, Rename, Move To, Export, Print, Page Setup. **Rationale for omitting rather than disabling:** the rule "never hide when unavailable" (M00a) applies to commands that exist in the product at that milestone; commands that do not exist yet are absent, and Iniya's menu matrix is limited to the slice items. Save and Revert **appear with the editing contract**. (If Aravind's NSDocument hybrid supplies them for free in disabled state, that is acceptable; record in the SPK-SHELL-01 report.)

### 8.3 Edit

| Item | Shortcut | Enabled when | ID |
|---|---|---|---|
| Undo / Redo | Cmd+Z / Shift+Cmd+Z | **Disabled** in the slice (read-only display has no undoable action); titles remain "Undo"/"Redo" | UXC-SHELL-01-M20 |
| Cut | Cmd+X | disabled (read-only) | M21 |
| Copy | Cmd+C | text selection exists in the content area, or the sidebar has a selected row (copies the file reference) | M22 |
| Paste, Paste and Match Style, Delete | standard | disabled | M23 |
| Select All | Cmd+A | content area focused: selects the document text; sidebar focused: selects the visible row (single selection list: no-op and disabled) | M24 |
| Find | Cmd+F and submenu: Find... Cmd+F, Find Next Cmd+G, Find Previous Shift+Cmd+G, Use Selection for Find Cmd+E, Jump to Selection Cmd+J | Find is **in the slice if the text view provides the standard find bar** (system `NSTextFinder`/find navigator); otherwise the Find submenu is present and all disabled with an OI note. Document search with the find bar must not require the editor milestone | M25 |
| Copy Path / Copy Relative Path | none | a row is selected | M26 |
| Spelling and Grammar, Substitutions, Transformations, Speech | system | disabled in read-only content; the items still exist in the system-provided Edit menu | M27 |
| Start Dictation, Emoji and Symbols | system | Disabled with no editable text (system managed) | M28 |

### 8.4 View

| Item | Shortcut | Enabled when | ID |
|---|---|---|---|
| Show/Hide Sidebar | Ctrl+Cmd+S (system convention for apps with a sidebar) | a workspace window exists; title toggles Show/Hide to match the next action | UXC-SHELL-01-M30 |
| Show/Hide Toolbar | Opt+Cmd+T | window is key (system) | M31 |
| Customize Toolbar... | none | per T04 | M32 |
| Make Text Bigger / Make Text Smaller / Actual Size | Cmd++ / Cmd+- / Cmd+0 | document is displayed | M33 |
| Move Focus to Next Region / Previous Region | F6 / Shift+F6 **UNVERIFIED** as the current system convention. Also reachable as View menu items so the shortcut can change without losing the command | workspace window key | M34 |
| Focus Sidebar | Cmd+1 (proposal) | sidebar is visible or can be shown (showing it as a side effect) | M35 |
| Focus Document | Cmd+2 (proposal) | a document is displayed | M36 |
| Enter/Exit Full Screen | Ctrl+Cmd+F (system) | window key | M37 |

Shortcut proposals M35, M36, M14, M34 must be conflict-checked on a Mac before approval (UNVERIFIED for conflicts with system and third-party screen readers or app shortcuts). They are **names that must exist**; the keys may change without a contract amendment.

### 8.5 Window and Help

| Item | Behaviour | ID |
|---|---|---|
| Window: Minimize Cmd+M, Zoom, Fill/Move & Resize (macOS 15+ tiling items, system), Bring All to Front, open window list | System-provided menu through the standard `NSApp.windowsMenu`; workspace windows listed by workspace name | UXC-SHELL-01-M40 |
| Help: search field (system, via the registered help book or `NSApp.helpMenu`), IYAL Help (disabled if no help content), Keyboard Shortcuts (**not in the slice** unless the keyboard map exists), Accessibility (not in the slice) | Help menu has the system search field | M41 |

### 8.6 Validation matrix (the 4 x N matrix for SPK-SHELL-01)

Focus targets: (1) welcome window or no window; (2) sidebar with a file row selected; (3) sidebar with a folder row selected; (4) content area with text selection; (5) content area no selection; (6) Settings window key. Cells that must be enabled: Open Workspace (1-6 all enabled); Close (1 enabled if a window exists, 6 enabled closes Settings); Copy: (2 enabled, 3 enabled, 4 enabled, 5 disabled, 1 disabled); Reveal in Finder: (2, 3, 4, 5 if a document is displayed; 1 and 6 disabled); Show/Hide Sidebar: (2-5 enabled, 1 and 6 disabled); Make Text Bigger: (4, 5 if a document is displayed; others disabled); Undo/Cut/Paste: all disabled everywhere in the slice; Focus Sidebar: (3, 4, 5 enabled; 2 enabled (no-op)); Focus Document: (2, 3 enabled if a document is displayed; 4, 5 enabled (no-op)).
ID: UXC-SHELL-01-M50. Test: UI (iterate focus targets and read `isEnabled`), and UNIT for the validation function.

| ID | Statement | Test |
|---|---|---|
| UXC-SHELL-01-M51 | Menu item titles that vary by context (Show/Hide Sidebar) update **before** the menu opens, and the key equivalent shown matches the active shortcut. | UI |
| UXC-SHELL-01-M52 | Menu commands operate through the responder chain / one action path; the toolbar and context menu invoke the same actions and share enablement. A mismatch (menu enabled, toolbar disabled) is a defect. | UI + code review |
| UXC-SHELL-01-M53 | Every shortcut listed above works when the corresponding menu is not opened; every menu command in the slice is invocable by keyboard (via shortcut or the Help menu search / Full Keyboard Access menu navigation). | UI* (key events through XCUITest `typeKey`); MAN (Full Keyboard Access) |

## 9. Keyboard and focus (`-K`)

Closes: M0-02 F13, F19 (focus map, slice subset). Refines UX-03 AC "Keyboard focus is predictable and restorable". Traceability: AC-UX-001, AC-UX-003 (**no AC changed**).

### 9.1 Focus order (slice)

Tab order within the workspace window, forward:

1. Sidebar (the outline: one Tab stop; arrow keys move within)
2. Document content area (one Tab stop; scroll keys inside)

Shift+Tab reverses. The toolbar is not part of the Tab loop (system convention: reach the toolbar with the system "Move focus to the toolbar" Control+F5 / Fn+Ctrl+F5 or via Full Keyboard Access; **UNVERIFIED for macOS 26**) and the app does not remap it. With Full Keyboard Access on, Tab also visits toolbar buttons (system behaviour).
The window's region cycling (F6 / View > Move Focus to Next Region) cycles Sidebar -> Content -> (Toolbar if system) -> Sidebar. Future regions (inspector, AI, terminal) are appended in the order given in F19 by later contracts.

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-K01 | Initial focus: on opening a workspace the sidebar is first responder (selection empty: first row gets focus ring on keyboard use). On restoration with a document, the sidebar remains first responder unless the user had the content area focused at quit (then content area). | UI | UX-03 |
| UXC-SHELL-01-K02 | Tab from sidebar moves to the content area; Tab from the content area moves to the sidebar (two-stop loop); Shift+Tab reverse. No keyboard trap: either region can be left with Tab, Shift+Tab, F6 or a menu command. | UI | AC-UX-003 |
| UXC-SHELL-01-K03 | Focus walk repeatability: scripted walk (Tab, Tab, Shift+Tab, F6 via menu) visits regions in the documented order in 20 of 20 trials. | UI (SPK-SHELL-01 gate) | M0-03 6.3 |
| UXC-SHELL-01-K04 | Hiding the sidebar (menu, toolbar, shortcut) while it has focus moves focus to the content area. Showing the sidebar via View > Show Sidebar moves focus into it **only when invoked from the menu or shortcut**, not from the toolbar mouse click (T03). | UI | F19 hidden panels |
| UXC-SHELL-01-K05 | Opening the open panel and cancelling or confirming returns focus to the previously focused element in the invoking window (or to the sidebar of the new workspace on success). | UI | AC-UX-003 |
| UXC-SHELL-01-K06 | Sidebar auto-collapse due to window narrowing (W05) when it contains focus moves focus to the content area and announces nothing intrusive. | UI | F19 |
| UXC-SHELL-01-K07 | Window deactivation and reactivation (Cmd+Tab away and back) restores first responder and selection exactly. | UI | AC-UX-003 |
| UXC-SHELL-01-K08 | Focus is visible: keyboard focus is shown with the system focus ring (not custom), and remains visible with Increase Contrast. | MAN (Increase Contrast), SNAP | F19 |
| UXC-SHELL-01-K09 | Esc has no application-level meaning in the slice except dismissing sheets/panels and the cancelable loading state (D02). Esc never discards or navigates. | UI | UX spec 9 |
| UXC-SHELL-01-K20 | Return on the welcome window triggers **Open Folder...** (default button); Esc does nothing; Cmd+W closes the window. | UI | P01 |
| UXC-SHELL-01-K21 | Full Keyboard Access (System Settings > Keyboard) on: all buttons in empty/error states (P15 to P19, D06 to D08, X05) are reachable by Tab and operable by Space; the Tab loop includes them after the content text; order in each state is: primary button, secondary button. | MAN | F19; HIG: Accessibility |
| UXC-SHELL-01-K22 | Standard text-field-less window: type-to-select in sidebar must not conflict with menu key equivalents (a plain letter never triggers a menu command). | UI | F15 |
| UXC-SHELL-01-K23 | Content area scroll keys: Space and Shift+Space page; Page Up/Down; Home/End jump to top/bottom; arrows scroll by line; Cmd+Up/Down jump top/bottom. | UI* | HIG: Scroll views |

## 10. Accessibility (`-A`)

Closes: M0-02 F21 (embedded surface access, for the slice's text display), F23, F25, F26 (reduced motion inventory, slice). Traceability: AC-UX-002, 004, 005 (**no AC changed**). HIG: Accessibility, VoiceOver, Color and Effects, Motion (names recalled; wording UNVERIFIED).

### 10.1 Roles, labels and announcements

| Element | Role | Label / value | Notes | ID |
|---|---|---|---|---|
| Window | window | Title = window title (workspace or document name) | Standard | UXC-SHELL-01-A01 |
| Sidebar region | Group/landmark ("sidebar" via the system split-view item) | "Sidebar" (system supplied) is acceptable; if custom, "Workspace files" | VoiceOver reports navigating into it | A02 |
| Section header (workspace root) | Heading / header | "<workspace name>, workspace" | Collapsible: value "expanded" / "collapsed" | A03 |
| Folder row | Outline row / tree item, disclosure | "<name>, folder, <N> items" (N only when known), value "expanded"/"collapsed", level reported by outline (for example "level 2") | VO command to expand/collapse (VO-Right/Left or Right/Left with Quick Nav) | A04 |
| File row | Outline row | "<name>, Markdown document" (type text from file kind; for unknown "document"), plus "selected" state | State announced on change | A05 |
| Symlink / not downloaded / unreadable | row with state | "<name>, alias to <target>", "<name>, not downloaded", "<name>, can't be read" | S08, S09, P21 | A06 |
| Content area | Scroll area with static text (AXTextArea read-only) | Label: "<file name>, document" ; value: text | Headings exposed as headings (rotor "Headings"), links as links (rotor "Links"), lists as lists (rotor "Lists") if the renderer supports it; **hard gate** for the display component: VoiceOver can read by line/paragraph and navigate by heading in the slice (F21 gate 1, read-only part) | A07 |
| Unsupported source block | static text group | "Unsupported content, shown as source", then the text | | A08 |
| Placeholder/empty/error states | static text + buttons | Title as heading; explanation as text; buttons labelled by their visible title | State change announced (below) | A09 |
| Toolbar button | button | per T02 | | A10 |
| Progress indicator | progress indicator | "Loading <name>" (indeterminate) | Announced once when it appears; not repeatedly | A11 |

### 10.2 Announcements (policy: polite, no more than needed, F25)

| Event | Announcement (polite unless stated) | ID |
|---|---|---|
| Workspace opened | "<name> opened, <N> items" (N = top-level count) | UXC-SHELL-01-A20 |
| Document selected | The system speaks the changed content area; additionally announce "<file name>, <N> headings" is **not** required. No custom announcement beyond VoiceOver's selection reading | A21 |
| Workspace-level error state appears | Title text announced as an alert-class announcement **only** for P15 to P19 (state blocks the workspace); others polite | A22 |
| External refresh X01 | "<name> updated from disk" (polite, rate-limited X04) | A23 |
| Displayed file removed X05 | "<name> was moved or deleted" (polite) | A24 |
| Sidebar toggled | No custom announcement (system) | A25 |

### 10.3 Appearance, contrast, motion

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-A30 | Light and Dark appearance: all text, symbols and separators use system semantic colours; no hard-coded colours in shell chrome. Verified at Standard size in both appearances. | SNAP + MAN | AC-UX-004 (traceability); design system 2 |
| UXC-SHELL-01-A31 | Increase Contrast and Reduce Transparency: sidebar, toolbar, banners and the source block remain legible and keep visible separators and focus rings. | MAN | F23; the numeric contrast ratios are **not asserted here** (WCAG 4.5:1 for text is the proposed target, M0-02 F23, requires Kaviya/human acknowledgement as an accessibility numeric target) |
| UXC-SHELL-01-A32 | Status is never colour-alone: warnings and errors carry an SF Symbol and text (P15 to P19, S08, X05). | SNAP + MAN | F24 |
| UXC-SHELL-01-A33 | Reduce Motion: sidebar show/hide, row expand/collapse and the "Updated from disk" subtitle change use the system default (which already respects Reduce Motion) or are instantaneous; no custom animation exists in the slice. If any custom animation is added, it must read `accessibilityDisplayShouldReduceMotion` and use a cross-fade or no animation. | UI* (launch with the launch argument that forces the Reduce Motion preference is **UNVERIFIED**; otherwise MAN) | AC-UX-005 traceability; F26 |
| UXC-SHELL-01-A34 | Text size: View > Make Text Bigger/Smaller changes content text from 100% by 10% steps between 70% and 300%, restored on relaunch. System sidebar icon size setting respected. | UI (value), MAN | F22 (macOS has no Dynamic Type; **HIG: Typography** recalled, UNVERIFIED for macOS 26) |
| UXC-SHELL-01-A35 | Hit targets: toolbar and empty-state buttons use system control sizes (regular); no custom smaller controls. | MAN | HIG: Buttons, Accessibility |
| UXC-SHELL-01-A36 | Tamil and other Indic scripts: file names and document text containing Tamil render with correct shaping and are not clipped vertically in sidebar rows; VoiceOver reads them in the system voice if available, otherwise by letters (known system limitation, not an app defect). Fixture: a folder named "இயல்" and a file "குறிப்பு.md". | UI* (existence/labels), SNAP, MAN (VoiceOver voices) | F28; BRAND-001 |
| UXC-SHELL-01-A37 | Accessibility identifiers (not labels) are stable for XCUITest: `shell.sidebar`, `shell.sidebar.row.<relative-path>`, `shell.content`, `shell.toolbar.sidebarToggle`, `shell.state.<state-id>`, `shell.state.<state-id>.primary` and `.secondary`. These are test hooks, never shown to users. | UI | Technical recommendation for Iniya/Aravind |

## 11. Window and state restoration (`-R`)

Closes: M0-02 F38 (restoration part). Refines UX-03 "Window restoration must reopen the prior workspace safely". Storage: app-owned only; nothing in the workspace (AC-WORK-010, CLAUDE.md). The AppKit window-restoration store (system "Saved Application State" under the user's Library) and the app's own registry are both app-owned and acceptable; **no restoration data may be written to the workspace**.

### 11.1 What is restored

Per workspace window: workspace identity (path, plus a bookmark if the unsandboxed model needs one; D-06 assumes unsandboxed, in which case a plain path suffices; bookmark need is decided in SPK-SANDBOX), window frame and screen, full-screen state, sidebar visibility and width, sidebar expansion set (relative paths), sidebar selection (relative path), displayed document (relative path), content scroll anchor (nearest heading id plus offset), text size, key window and first responder region (sidebar or content). **Not restored:** transient banners, loading states, text selection within the document (restored best-effort: not required), error states (recomputed).

| ID | Statement | Test | Refs |
|---|---|---|---|
| UXC-SHELL-01-R01 | Quit (Cmd+Q) and relaunch restores every open workspace window with the state above, in the same window order and positions, unless the user has System Settings "Close windows when quitting an application" on, in which case the app follows the system setting (it does **not** override it). | UI* (relaunch test with the system restoration behaviour enabled for the test app; the system setting dependency is UNVERIFIED for macOS 26 test runners, otherwise MAN) | UX-03; HIG: Windows, "Restoring state" recalled UNVERIFIED |
| UXC-SHELL-01-R02 | Force quit (kill -9) then relaunch: windows and selection restore from the **last committed** state (state is committed at least on every selection change, window move/resize end, and sidebar toggle, debounced by 1 s). 20 of 20 trials in SPK-SHELL-01. | UI* / scripted harness (needs kill -9 of the app; XCUITest cannot kill itself, so a Mac or CI script harness) | M0-03 6.3 |
| UXC-SHELL-01-R03 | On restore the workspace is **revalidated** before display: folder exists, is a directory, is readable. Failure shows the corresponding P15/P17/P18/P19 state in a restored window (not a dialog on launch, and not dropping the window silently). The remaining restored state (frame, sidebar width) is kept so Locate Folder succeeds seamlessly. | UI (fixture folder renamed before relaunch; "no crash" is also an SPK-SHELL-01 gate) | F38; M0-03 |
| UXC-SHELL-01-R04 | If the restored document file no longer exists, the workspace restores with the placeholder "No Document Selected" and the sidebar selection cleared; a one-time inline banner is **not** shown (no alarm on launch). | UI | F38 |
| UXC-SHELL-01-R05 | Restoration of N windows must not open N open panels, permission prompts or dialogs on launch. macOS privacy prompts triggered by the OS for protected folders are unavoidable; the app shows P15 as the fallback if the user declines. | MAN | F09 |
| UXC-SHELL-01-R06 | Restoration state is cleared or ignored if corrupt (never a crash loop). The app starts with the welcome window if all restoration data is unusable. | UNIT + UI | Technical recommendation |
| UXC-SHELL-01-R07 | A workspace window is restored with the sidebar width and visibility **chosen by the user**, not the auto-collapsed state (W05 is not persisted as a choice). | UI | W05 |
| UXC-SHELL-01-R08 | Restoration never creates files in the workspace; verified with the ADR-004 cleanliness script after restore. | UNIT/UI* | AC-WORK-013/014 |
| UXC-SHELL-01-R09 | Restoring in macOS Stage Manager, tiling and multiple displays: if the saved display is gone, the window is placed on the main display, fully visible (system behaviour; do not implement custom code). | MAN | UX spec 13 |

## 12. D9(b) recommendation: clean document, file changes on disk

**Question (Kaviya, D9(b)):** may the app reload a clean document silently, or must the user be told?

**UX recommendation:** the app **may refresh a clean (unmodified) document without any prompt or modal, but must not do it invisibly.** Show a brief non-modal indication and make a polite VoiceOver announcement. A dirty buffer never reloads silently (unchanged from F06).

Reasoning:

1. Native convention. Document-based Mac apps (TextEdit, Pages, Xcode for source files) reload an unmodified document from disk automatically when another process changes it, and only ask when the user has unsaved edits. This is the behaviour users expect, and a prompt every time an AI tool, `git pull` or a sync client touches a file would be noise at exactly the moments IYAL is designed to support (terminal/AI TUI beside the editor, UX spec 15 "Make file changes from terminal processes visible to the document workspace"). **HIG: Managing files / Document-based apps, Feedback** (convention recalled; page wording UNVERIFIED).
2. Data safety. A clean buffer holds no user work that the disk version does not have; replacing it loses nothing. The risk the AC targets is overwriting the external change or losing user edits. Neither occurs.
3. Trust and feedback. Content changing under the reader's eyes with no signal feels broken and, for a user relying on VoiceOver or a screen magnifier, is invisible and disorienting. HIG feedback guidance asks that the system tells people what happened without interrupting (**HIG: Feedback**, UNVERIFIED wording). A subtitle status plus polite announcement meets this without a modal. For the editing milestone add: preserve scroll anchor, keep an in-memory pre-reload copy for the session so Edit > Undo Reload ("Undo Reload from Disk") restores the previous text, so the user always has a path back.
4. AC alignment. AC-WORK-006 says the app "does not silently overwrite the external modification" and "presents a conflict/reload/compare path". A clean refresh overwrites nothing. I read "reload path" as satisfied by the automatic reload plus the notice and, in the editing milestone, Undo Reload and a Revert/Compare entry. **This is an interpretation of approved acceptance wording**, so I do not apply it unilaterally: see PROPOSED item P-1. Until the owner confirms, the safe implementation for M1 is the one above, which can be tightened to a banner with a **Reload** button with a one-line change if the owner reads the AC literally. Aravind: build the reload as a single policy switch (`auto-with-notice` vs `ask`).
5. M0-16b already notes reload from disk clears undo history "with a visible notice"; with a clean buffer there is no user-authored history to lose, but if history exists from earlier edits (editing milestone) a reload that clears it **must** state so in the notice, or the history must be kept as a separate undoable step. Technical recommendation: keep it as an undoable "Reload from Disk" step.

Message to Kaviya: see Messages section in the report.

## 13. Test responsibility summary

| Category | Items | Notes |
|---|---|---|
| XCUITest on `macos-26` runner (UI) | W01, W03, W06, P01, P03, P05, P10 to P14, S20 to S25, S28, T01 to T03, D01 to D04, D06 to D09, K01 to K09, K20, K22, M00, M10 to M53, A01 to A11 (identifiers/labels), A37, R03, R04 | Assumes an AX-enabled runner. The GitHub-hosted macOS runner has a window server but **UNVERIFIED** is whether it grants accessibility/automation permissions for the XCUITest runner without extra setup (usually yes for xcodebuild test); first run in SPK-TOOL-01 settles it. |
| XCUITest with caveats (UI*) | P02, W04, S24, X01, X05, R01, R02, A33 | Open panel is out-of-process; relaunch/kill needs a harness; file events and reduce-motion settings depend on the runner. |
| Snapshot (SNAP) | W04, A30, A32, A36 plus Standard/Compact/Large/Full Screen of states P10, P12, P15, P17, D06, X05 in Light and Dark | Baselines owned by Iniya; do not optimize for pixel similarity alone (design system 10). |
| Manual on a Mac (MAN) | VoiceOver traversal and announcements (A04 to A09, A20 to A24, X01 announcement), Full Keyboard Access (K21), Increase Contrast / Reduce Transparency (A31, K08), system tiling and Stage Manager (W04, R09), drag from sidebar (S26), proxy icon (W02), Liquid Glass visual (W07), Tamil VoiceOver voices (A36), Instruments hitches (SPK-SHELL-01) | Per CLAUDE.md, only after GitHub-hosted runner coverage is exhausted; queue via `project/MAC_RUNNER_QUEUE.md` when the spike needs it. Do not claim a MAN item verified from CI. |
| Non-UI (UNIT) | X02, P04, R06, R08, M50 validation function, sort order (natural numeric), symlink cycle guard | Portable logic if Karthik/Aravind keep it in UI-free modules. |

## 14. Relationship to existing specs; conflicts and open items

| # | Item | Resolution/owner |
|---|---|---|
| C-1 | UX-01 lists a multi-step onboarding; this slice implements only step 2 (folder pick). | Consistent; later steps are separate contracts. |
| C-2 | UX-03 "Leading sidebar: workspace navigation, folders, recent/pinned documents, optional outline". Slice shows folders only. Recents live in the File menu (P06); pinned and outline arrive later (UX-05 is P0 in inventory but M2 in roadmap, F04). | Consistent with F04 note; no change. |
| C-3 | UX-03 "Tabs or document switching must preserve selection and scroll position": slice has document switching only (S21). | Consistent. |
| C-4 | UX-04 "No focus loss after toolbar/menu operations" is applied in T03, K04 for the shell; editor items are for the editing contract. | Consistent. |
| C-5 | UX spec 4 mentions "Sidebar contains workspace/project navigation **and document outline**, with clear separation" and UX-05 outline is P0 in the inventory. Not in the slice. | Deferred to UX-05 contract; flag to Kaviya under F04 (already raised). |
| OI-1 | Approved sizes and minimum canvas width for AC-UX-006 (asked by Aravind in M0-03): this document proposes W03/W04/W05 numbers. | **Deferred decision:** Kaviya/Iniya approve; Aravind validates feasibility in SPK-SHELL-01. |
| OI-2 | Whether Find (Edit > Find) belongs to the slice (M25). | Aravind feasibility; default: standard find bar if text view provides it for free. |
| OI-3 | Dropped single file with no workspace open (P-flow step 5). | **Deferred decision.** |
| OI-4 | Keyboard shortcuts marked proposal (Cmd+1/2, Cmd+Opt+R, F6 region cycling) need conflict check on a Mac. | Nila + Aravind on first Mac run. |
| OI-5 | Document-model dependency of proxy icon (W02), Open Recent (P06) and window list (M40). | Aravind reports in the SPK-SHELL-01 spike report. |
| OI-6 | The macOS 26 specific HIG content (Liquid Glass sidebars/toolbars, menu icons) was not verified against live Apple docs. | Nila to re-check with the macOS 26 SDK documentation on first Mac session; all HIG items stay UNVERIFIED until then. |

## 15. Finding classification

| Finding | Class |
|---|---|
| Whole contract body (W, P, S, D, T, M, K, A, R, X) as detailed reading of UX-01/03/04, AC-UX-001/002/003/004/005/006, AC-WORK-001/002/003/006/010/013/014 | Confirmed existing requirement (items cite their sources); numeric values and key choices inside are Technical recommendations |
| Sizes W03/W04/W05, large-file threshold D05, S11 limit, X02 debounce, text size steps A34, shortcut proposals | Technical recommendation, with OI-1/OI-4 as Deferred decision (approval of AC-UX-006 sizes) |
| Clean-reload behaviour (X01, section 12) | Technical recommendation, with P-1 as Proposed product change (human approval) because it interprets AC-WORK-006 |
| Single root workspace, no Add Folder | Confirmed (approved specs have no multi-root); Add Folder as P-2 |
| Omit absent commands rather than show disabled stubs | Technical recommendation; deviation from M0-02 App. A "disable not hide" is limited to milestone-absent commands; recorded for review |
| HIG items | UNVERIFIED (OI-6) |

## 16. SPK-SHELL-01 gate inputs for Aravind (consolidated)

Requested by Aravind (M0-03 section 6.3 dependency "Nila's approved window sizes, shortcut map, minimum canvas width"). These are **design proposals** for the spike to test, not approved acceptance sizes (OI-1: approval of the AC-UX-006 sizes sits with Kaviya/Iniya). The spike may report a number infeasible; it may not silently change it. Content size means the window content rect excluding title bar and toolbar.

### 16.1 Window sizes and canvas minimum (restates W03, W04, W05)

| Quantity | Value | Gate in SPK-SHELL-01 |
|---|---|---|
| Default content size (first launch, no restored frame) | 1180 x 760 pt, centred on the main display, clamped to 90% of the visible frame | UXC-SHELL-01-G01: opens at this size on a 1440 x 900 display |
| Minimum content size | 760 x 480 pt | G02: cannot be resized smaller |
| Maximum | none | - |
| Sidebar width | default 240, min 200, max 400 pt | G03 |
| **Minimum document canvas width** | **480 pt whenever the sidebar is visible**; with the sidebar hidden the canvas is the full window width (>= 760) | G04: at 760 x 480 with a 240 pt sidebar the canvas is 520 pt; with a 200 pt sidebar 560; a drag that would push the canvas below 480 collapses the sidebar (W05), never squeezes the canvas |
| Readable column | max about 700 pt (72 em), 24 pt margins below 760 pt content width | G05 (visual) |
| Test sizes (AC-UX-006 mapping) | Compact 760 x 520; Standard 1180 x 760; Large 1800 x 1100; Full screen; tiled half-screen | G06 (screenshots Light/Dark) |

Rationale: 480 pt holds roughly 60 characters of body text, the lower bound of comfortable reading width; 760 is the smallest window where a 240 pt sidebar still leaves at least 480. Both are UNVERIFIED against the real toolbar and sidebar insets of macOS 26 (Liquid Glass sidebars may float over content and change the effective inset). If so, the **canvas minimum is measured as the width of the visible text column, not the container**.

### 16.2 Shell-slice shortcut map

**S** = standard macOS convention (still to be verified on a Mac), **P** = proposal needing a conflict check (OI-4). The *command name* is the contract; a P key may change without a contract amendment. No Ctrl+letter alone; no function-row requirement except where the system already defines it.

| Command | Menu | Shortcut | Status | Notes |
|---|---|---|---|---|
| Open Workspace... | File | Cmd+O | S | Folder-only panel |
| Close | File | Cmd+W | S | Closes window (no tabs in slice) |
| Close All | File | Opt+Cmd+W | S | |
| Reveal in Finder | File | Cmd+Opt+R | P | Check against Safari/Finder uses |
| Quit | App | Cmd+Q | S | |
| Settings... | App | Cmd+, | S | |
| Hide / Hide Others | App | Cmd+H / Opt+Cmd+H | S | |
| Copy | Edit | Cmd+C | S | Text selection or selected row |
| Select All | Edit | Cmd+A | S | |
| Find, Next, Previous, Use Selection, Jump to Selection | Edit > Find | Cmd+F, Cmd+G, Shift+Cmd+G, Cmd+E, Cmd+J | S | Only if the text view supplies the system find bar (OI-2) |
| Show/Hide Sidebar | View | Ctrl+Cmd+S | S | Same action as toolbar toggle |
| Show/Hide Toolbar | View | Opt+Cmd+T | S | System item |
| Make Text Bigger / Smaller / Actual Size | View | Cmd++, Cmd+-, Cmd+0 | S | Cmd+0 is later reused for diagram Fit; focus-dependent, documented with UX-07 |
| Focus Sidebar | View | Cmd+1 | P | Shows the sidebar if hidden |
| Focus Document | View | Cmd+2 | P | |
| Move Focus to Next / Previous Region | View | F6 / Shift+F6 | P (system convention UNVERIFIED for macOS 26) | Must also exist as menu items |
| Enter/Exit Full Screen | View | Ctrl+Cmd+F | S | |
| Minimize | Window | Cmd+M | S | |
| Sidebar tree navigation | none | Up, Down, Left, Right, Option+Left/Right, Return, Home/End, type-select | S | Section 5.4 |
| Document scrolling | none | Space, Shift+Space, Page Up/Down, Home/End, Cmd+Up/Down | S | K23 |
| Activate link | none | Cmd+click only | - | Section 6.1 |

Reserved, not claimed by the app: Ctrl+letter combinations, Mission Control/Spaces shortcuts, Cmd+Tab, Cmd+Space, Cmd+Shift+3/4/5 (F15, F20). Cmd+K, Cmd+Shift+P (palette), Cmd+Z/X/V stay unassigned or disabled in the slice.
IDs: UXC-SHELL-01-G10 (every command above exists in the menu bar with the shown title), G11 (no two commands share a key equivalent; unit test over the menu definitions), G12 (P-status keys conflict-checked on a Mac before M1).

## 17. Document disk-state model and which states need a distinct visible UI

Source: Vignesh's proposed states (synced, externalChanged, deleted, moved, replacedByDirectory, permissionLost, unreadable, volumeGone, neverSaved, readOnly(reason), saving, saveFailed; "conflict" = dirty and not synced).

**UX position (Technical recommendation):** model **dirty as an independent flag** and the disk relationship as a separate state; the UI is derived from the pair. I agree "conflict = dirty and not synced" as a *trigger*, but it must not be one UI. The user's valid choices differ by disk state: externalChanged offers Reload / Keep My Version / Compare; deleted or moved offers Save As / Recreate / Locate; permissionLost and volumeGone cannot save, so the buffer is kept; unreadable offers Try Again. One "conflict" sheet would offer actions that cannot work. "Not synced" must also exclude a save in flight and the debounce (X02), so the user's own save is never reported as an external change.

| State | Distinct visible UI? | Presentation | In slice? | ID |
|---|---|---|---|---|
| synced | No (absence of status is the state; no "Edited" mark) | none | Yes | UXC-SHELL-01-X10 |
| externalChanged, clean | Transient only | Subtitle "Updated from disk" 5 s plus polite VO announcement (X01) | Yes | X11 |
| externalChanged, dirty (conflict) | **Yes, persistent**, blocks the save path | Sheet or inline banner: Reload from Disk / Keep My Version / Compare (F06, F35). Authored in UX-17 | No | X12 (placeholder) |
| deleted | **Yes, persistent** | Banner X05; clean: Close; dirty: Save As... | Yes | X13 |
| moved | **Yes only if the new location is known** (file-ID or bookmark tracking; Karthik to confirm). Otherwise shown as deleted | Banner "<name> was moved to <folder>", Reveal in Finder, Follow | Yes if tracked | X14 |
| replacedByDirectory | **No distinct visual**: deleted banner family with wording "<name> was replaced by a folder." | Banner variant | Yes | X15 |
| permissionLost (file) | **Yes**, distinct wording and action | D08 or banner "You no longer have permission to read/write this file."; Try Again, Reveal in Finder. A folder-wide loss uses P16, one banner, not one per file | Yes | X16 |
| unreadable (I/O error, encoding, parse) | **Yes** | D07, D08, D09 with Try Again | Yes | X17 |
| volumeGone | **Yes, workspace-level**, not per document | P18; open documents keep the buffer; saving disabled with reason text; auto-recovers when the volume returns, announced politely | Yes | X18 |
| neverSaved | **Not in this slice.** UX recommendation: create the file on disk at New Document ("Untitled.md", renameable) so this state does not exist and no "never saved" title variant is needed. Depends on UX-21 and Karthik | n/a | No | X19 (Deferred decision) |
| readOnly(reason) | **Yes, persistent, reason in text** | Quiet label by the title ("Read Only: <reason>"); typing blocked with a message, never silently ignored (F09). Absent in the slice because everything is read-only | No (label) | X20 |
| saving | **Text status only, delayed**: "Saving..." only if the save exceeds 1 s, so autosave does not flicker; no toolbar spinner | Subtitle status; no VO announcement | No | X21 |
| saveFailed | **Yes, persistent** | "Not saved: <reason>" plus banner Retry / Save As...; document stays dirty; Quit warns | No | X22 |
| dirty (edited) | **Yes** | Native "Edited" title-bar indication plus text status (never colour alone) | No | X23 |

X10 to X23 are UX contract items. The slice implements and tests X10, X11, X13 to X18 (the read-only reachable subset) and must **not** invent UI for X12 and X19 to X23 before their contracts exist. Tests: X10, X11, X13 to X17 UI/UI* (file manipulation from the test process in a temp directory outside any repository; permission loss via `chmod` on a fixture copy); X18 MAN, or a UI test that detaches a disk image mid-test (UNVERIFIED feasibility on GitHub runners); X21 UNIT.

Open points for Vignesh/Karthik: (1) can the domain tell moved from deleted; (2) is replacedByDirectory a distinct error class or simply "not a regular file"; (3) can permissionLost be told from unreadable (EACCES versus EIO), since wording and actions differ.

## PROPOSED — HUMAN APPROVAL REQUIRED

None of these are in the contract body. Contract behaviour for each is the stated safe default.

- **P-1 (interpretation of AC-WORK-006 for clean documents).** Proposal: an unmodified document refreshes automatically on external change with a non-modal "Updated from disk" notice (section 7 X01, section 12), no Reload button. Safe default until approved: implement exactly this behind a policy switch; if the owner prefers a literal reading, switch to a non-modal banner with a **Reload** button (clean buffer unchanged until clicked). Product owner decides; Kaviya to record in the decision log. Classification: Proposed product change (human approval) because it reads acceptance wording.
- **P-2 (multi-root / "Add Folder to Workspace...").** The task wording "open/add a workspace folder" could imply adding a second folder to a window. Approved specs define the workspace as one folder (UX spec 5, AC-WORK-001/002). A multi-root window changes the information architecture, the registry and relative-path semantics (AC-WORK-005/012). Not in contract; default is "open another folder = another window". Needs Kaviya and human approval before any design.
- **P-3 (omitting rather than disabling milestone-absent menu commands).** M0-02 Appendix A says never hide unavailable items. The slice omits New/Save/Rename etc. because they do not exist yet. Native apps without those features do the same (not a native departure), but because it touches the F14 rule I record it for review. No human approval is expected to be needed if Kaviya agrees it is not a scope change.
- **P-4 (WCAG numeric contrast target 4.5:1 and the 70-300% text scale).** These are new numeric accessibility requirements beyond AC-UX-004. They must not become binding without owner approval (M0-02 F23). Contract items A31 and A34 therefore state behaviour, not the ratio.
- **P-5 (no drag-in on the sidebar in the slice)** is a limitation, not a departure; listed for completeness. Drag and drop is governed by M0-02 F36 and arrives with file operations.

No item in this document is a material departure from native Mac conventions: native sidebar, toolbar, open panel, menu bar, responder chain, system restoration and system focus ring are used throughout. The only custom element is the unsupported-content source block, which is content, not chrome, and has an accessibility label (design system section 6 "record why a native control is insufficient": the system has no control for "preserved but unrenderable Markdown source").
