# M0-02 — UX / Apple HIG Audit and Missing-State Inventory

**Author:** Nila (UX Designer)
**Task:** M0-02, audit-and-plan sprint. No implementation, no edits to existing files, no changes to approved requirements or acceptance criteria.
**Date:** 2026-12-06
**Inputs read:** CLAUDE.md, team/TEAM_CHARTER.md, product/PRODUCT_REQUIREMENTS.md, product/PRODUCT_SCOPE_AND_PRIORITIES.md, product/BRAND_IDENTITY.md, ux/UX_SPECIFICATION.md, ux/SCREEN_INVENTORY.md, ux/SCREEN_SPEC_TEMPLATE.md, ux/screens/* (7 files), design-system/DESIGN_SYSTEM.md, acceptance/ACCEPTANCE_SPECIFICATION.md, implementation/DELIVERY_ROADMAP.md, implementation/OPEN_TECHNICAL_DECISIONS.md (TD table only).

## 0. Scope, method and honest limits

- This is a document audit. There is no running application yet, so no screenshot or live-UI review was possible. Every finding is a specification finding. Live UI review begins when the M0 shell prototype exists (see section 8).
- HIG baseline: I used my working knowledge of the Apple HIG and AppKit/SwiftUI macOS conventions through the macOS 26 (Liquid Glass) design generation. I did not re-fetch the live HIG in this sprint and have not verified any macOS 27 changes. Any finding that cites a system shortcut or API must be re-checked against the selected SDK before it goes into a contract. Treat shortcut candidates in Appendix A as proposals, not verified facts.
- Classification key (per finding):
  - **CER** Confirmed existing requirement (the approved text already demands it; the gap is that no spec delivers it).
  - **TR** Technical recommendation (within existing authority; no scope change).
  - **PPC** Proposed product change requiring human approval (`PROPOSED — HUMAN APPROVAL REQUIRED`).
  - **DD** Deferred decision (needs a spike, ADR or owner decision before it can be specified).
- Severity: **P0** blocks M1 design completion or risks violating a non-negotiable invariant (data loss, privacy, security, accessibility removal). **P1** must be resolved before the milestone that ships the affected screen. **P2** quality or polish, schedule normally.

## 1. Executive summary

Top issues, in priority order:

1. Only 7 of 19 inventory screens have a spec file, and none of the 7 follows `SCREEN_SPEC_TEMPLATE.md`. Missing include UX-17 (Recovery and conflict resolution, P0) and UX-02 (Home/recents, P0), both needed for M1 (UX-F01, F03, F05, F06).
2. No menu bar, shortcut map or focus map exists, yet UX-19 depends on an "approved shortcut map" and AC-UX-001/003 depend on predictable focus. The terminal creates real conflicts with editor shortcuts and Tab/Esc focus traps (UX-F14, F15).
3. The "documented autosave policy" that AC-DOC-010 depends on does not exist. Autosaving into a Git working tree has user-visible consequences that need a human decision (UX-F07).
4. The window/tab model and document model (NSDocument vs custom) are undecided, and they determine most of the shell UX (UX-F29, F30).
5. Mermaid "node movement" (AC-DIAG-007, UX-07) has no persistence home under the workspace-isolation invariant (UX-F42).
6. The Mac App Store sandbox and a real user-shell PTY appear incompatible. This affects onboarding permission flows and the distribution assumption (UX-F39).
7. Accessibility of embedded surfaces (WKWebView editor, terminal renderer, diagram canvas) is the largest accessibility risk and is not yet a gate in the spikes (UX-F21, F18).
8. Several accessibility requirements are not testable as written ("where practical", "sufficient contrast", "approved design tokens" that do not exist). Section 4 gives measurable interpretations that need no AC edits (UX-F22 to F27).

Findings requiring a human decision: UX-F07, F30 (only if custom tab bar), F32, F39, F42, F43, F44, F45, and clarification F46. Listed in section 9.

## 2. Screen inventory coverage

### 2.1 Spec file coverage

| ID | Screen | Inventory pri. | Roadmap milestone (inferred) | Spec file | Needed first? |
|---|---|---|---|---|---|
| UX-01 | First launch and onboarding | P0 | M1 | Yes (thin) | M1, revise |
| UX-02 | Home / recents | P0 | M1 (open/recent/relink) | **No** | **M1 first wave** |
| UX-03 | Main workspace | P0 | M0 prototype, M1 | Yes (thin) | M0/M1, revise |
| UX-04 | Document editor | P0 | M1 basic, M2 complete | Yes (thin) | M1, revise |
| UX-05 | Document outline | P0 | M2 | **No** | M2 (inventory P0 conflicts, see F04) |
| UX-06 | Insert menu / command palette | P0 | M2 | **No** | M2 |
| UX-07 | Mermaid flowchart editor | P0 | M3 | Yes (thin) | M3, but a11y model needed for M0 spike |
| UX-08 | Diagram inspector | P0 | M3 | **No** | M3 |
| UX-09 | AI assistant | P0 | M5 | Yes (thin) | M5 |
| UX-10 | AI change review | P0 | M5 | Yes (thin) | M5; undo contract needed earlier (F37) |
| UX-11 | SVG editor | P1 | M4 | **No** | M4 |
| UX-12 | Provider and model settings | P0 | M5 | **No** | M5; onboarding depends on it |
| UX-13 | Asset browser | P1 | M4 | **No** | M4 |
| UX-14 | Search | P1 | M7 | **No** | M7 |
| UX-15 | Git status / commit | P1 | M7 | **No** | M7 |
| UX-16 | Export | P1 | M7 | **No** | M7 |
| UX-17 | Recovery and conflict resolution | P0 | **M1** (AC-WORK-006, M1 exit gate "external edits do not cause silent data loss") | **No** | **M1 first wave, highest risk** |
| UX-18 | Preferences | P1 | M1 minimal, later full | **No** | M1 minimal pane |
| UX-19 | Integrated terminal | P0 | M6 (PTY spike in M0) | Yes (best of the 7) | M6 |

Specs missing: UX-02, 05, 06, 08, 11, 12, 13, 14, 15, 16, 17, 18 (12 of 19).

### UX-F01 — Twelve inventory screens have no spec file (P0, CER)
- Current wording: SCREEN_INVENTORY.md: "Every screen must have a dedicated specification using SCREEN_SPEC_TEMPLATE.md."
- Problem: 12 of 19 are absent. M1 cannot be designed or accepted without UX-02 and UX-17, and M1's own exit gate ("Save errors and external edits do not cause silent data loss", "First-run and error states") has no UX contract behind it.
- Suggested action: author in this order. Wave 1 (M0 to M1): UX-17, UX-02, UX-18 (minimal: General, Workspace, Editor, Accessibility panes), then revise UX-01, UX-03, UX-04 to template. Wave 2 (M2): UX-05, UX-06. Wave 3 (M3 to M5): UX-08, UX-12, then UX-11, UX-13. Wave 4: UX-14, 15, 16.
- Affected IDs: UX-02, 05, 06, 08, 11 to 18; AC-WORK-006/007, AC-DOC-010.
- Consequence if ignored: engineering invents recovery and conflict behavior; this is the most likely place for silent data loss.

### UX-F02 — Cross-cutting UX surfaces have no inventory entry (P0, TR)
Screens or contracts that the approved requirements imply but the inventory omits:

| Proposed ID | Surface | Why it is required (existing IDs) |
|---|---|---|
| UX-20 | Menu bar, shortcut map, focus map | UX-19 cites an "approved shortcut map"; AC-UX-001/003; UX spec section 9 |
| UX-21 | File operations (new, rename, move, delete, relink, reveal) | AC-WORK-007, PRD "delete with confirmation and recovery safeguards", M1 scope |
| UX-22 | Save state, autosave and dirty-state surface | PRD "Autosave with visible save state", AC-DOC-010, M1 "dirty-state indicators" |
| UX-23 | Window, tab and restoration model | PRD "multiple documents in tabs or equivalent", UX-03 restoration |
| UX-24 | App lifecycle: quit, close with running terminals, last-window behavior | AC-TERM-006 "documented lifecycle policy" |
| UX-25 | Trust prompts: remote-transmission disclosure, AI shell-command approval, launch-profile approval | AC-AI-006, AC-TERM-008/009/010, UX-19 security |
| UX-26 | Error, alert and notification presentation system | UX spec section 10 (error state for every component), AC-AI-011 |
| UX-27 | Settings window architecture (shared by UX-01, 12, 18) | Avoid three divergent configuration surfaces |

Classification TR: adding stable IDs is a UX documentation act, not a product scope change. Kaviya should link requirement and acceptance IDs.

### UX-F03 — Inventory structure and traceability defects (P1, TR)
- Current: the UX-19 row is appended after the "Required screen states" list, outside the table. The table has no milestone, requirement-ID, acceptance-ID or owner column. CLAUDE.md requires "stable requirement/acceptance IDs" per task.
- Suggested: move UX-19 into the table; add columns Milestone, PRD refs, AC refs, Spec status, Owner. I own this file; no approval needed.

### UX-F04 — Priority and milestone inconsistencies across documents (P1, DD, route to Kaviya)
I do not resolve these; I list them so Kaviya can.

| Item | Inventory | PRD | Scope doc | Roadmap |
|---|---|---|---|---|
| Outline (UX-05) | P0 | P1 | R1 | M2 |
| Command palette / insert menu (UX-06) | P0 | not listed as P0 | not listed | M2 ("insertion menu"); palette unscheduled |
| Mermaid editor (UX-07) | P0 | P0 | R1 | M3 |
| AI assistant, review, settings (UX-09/10/12) | P0 | P0 | R1 | M5 |
| Preferences (UX-18) | P1 | none | none | none, yet M1 needs relink/registry UI |
| Provider settings P0 vs Preferences P1 | P0 vs P1 | | | Both needed by onboarding |
| SVG insertion and preview | UX-11 P1 | P1 | R1 | M4 |

The inventory "P0" appears to mean "required for the first usable release", not "required first". Ask Kaviya to add a Milestone column so P0 does not imply M1.

### UX-F05 — Existing seven specs do not follow the template (P1, CER)
`SCREEN_SPEC_TEMPLATE.md` requires Entry points, Exit paths, Layout, Components (with native-control justification), Interaction contracts (trigger, precondition, response, state transition, undo, keyboard, announcement), States, Data contract, AI behavior, Motion, Accessibility, Responsive behavior, Visual references. Gaps:

| Spec | Present | Missing against template |
|---|---|---|
| UX-01 | Purpose, flow, states list, AC | Entry/exit, layout, components, interactions, keyboard, a11y, motion, responsive, data contract |
| UX-03 | Purpose, layout bullets, behavior, AC | Entry/exit, component list, states, keyboard, a11y, responsive sizes, restoration contract |
| UX-04 | Behavior and preservation, AC | Layout, interactions, states (dirty, saving, conflict, read-only, large), keyboard, a11y, toolbar contract |
| UX-07 | Experience, semantic integrity, AC | States, keyboard model, a11y structure, undo grouping, layout persistence |
| UX-09 | Scopes, trust model, AC | Layout, states (offline, provider error, streaming, cancelled), keyboard, a11y, privacy indicator contract |
| UX-10 | Change-set model, AC | Layout, states (stale proposal, validation fail), keyboard, a11y, non-color diff |
| UX-19 | Entry points, layout, states list, security, AC | Per-state UI, keyboard conflicts, a11y, interactions with the quit lifecycle |

Per-state gaps are in section 3.

## 3. Missing-state inventory

The inventory's own required list is: empty, populated, hover/focus, selection, loading/progress, error, disabled/permission-denied, narrow, large, keyboard-only, VoiceOver, reduced motion. None of the seven specs covers more than a fraction. The matrix below marks what exists today.

Legend: **S** specified, **P** partial, **-** absent.

| State | UX-01 | UX-03 | UX-04 | UX-07 | UX-09 | UX-10 | UX-19 |
|---|---|---|---|---|---|---|---|
| Empty | P (first launch) | - | - | - | - | - | S (No sessions) |
| Loading/progress | - | - | - | - | - | - | S (Starting) |
| Error | S (list only) | - | - | P (validation) | P (failed op) | P (validation) | S (list only) |
| Offline | - | - | - | - | - | - | - |
| Permission denied | S (folder) | - | - | - | - | - | S |
| Conflict / external change | - | - | - | - | - | - | P (named only) |
| Large file/diagram | - | - | - | - | - | - | - |
| Read-only | S (folder) | - | - | P (unsupported) | - | - | - |
| Unsaved / saving / save-failed | - | - | - | - | - | - | - |
| Narrow / large window | - | P | - | - | - | - | - |
| Keyboard-only | - | P | - | - | - | - | - |
| VoiceOver | - | - | - | P (outline) | - | - | - |
| Reduced motion | - | - | - | - | - | - | - |

Rows below with a finding ID are the ones that need a decision rather than just authoring.

### UX-F06 — No contract for save, dirty, saving, save-failed, conflict and recovery states (P0, CER)
- Source: PRD "Autosave with visible save state and crash recovery"; AC-WORK-006, AC-DOC-010, AC-NFR-004; roadmap M1 "Save, undo/redo and dirty-state indicators".
- Required states for every open document: Clean/saved, Edited (dirty), Saving, Save failed (disk full, permission, volume offline), Externally modified (clean buffer), Externally modified (dirty buffer, true conflict), Externally deleted, Externally moved or renamed, Recovered draft available, Reloading.
- Presentation recommendation (TR): use the native "Edited" indicator in the title bar plus a text status in the title or subtitle region ("Saved", "Saving...", "Edited", "Not saved: <reason>"). Never rely on a color dot alone. Conflict and save-failed use a document-modal sheet or inline banner with real buttons: Reload from Disk, Keep My Version (save as new file or overwrite after confirmation), Compare. "Compare" must be a read-only side-by-side or inline diff that works with VoiceOver (shared component with UX-10).
- A clean buffer that changes externally should reload silently with a brief non-modal notice and an undoable reload where possible. A dirty buffer must never reload silently.
- Owner: Nila writes UX-17 and UX-22; Karthik owns the domain states; Iniya maps to AC-WORK-006 and AC-TERM-013.

### UX-F07 — Autosave policy is referenced but undefined (P0, DD + PPC)
- Current wording: AC-DOC-010 "Edits are persisted according to the documented autosave policy." No such document exists. PRD section 7 forbids journals, backups and lock files inside the workspace, and M2 says "recovery backed by external app state".
- Problem: two incompatible-looking models, and a Git consequence.
  - Option A, autosave in place (Apple document-app convention). The real file changes seconds after typing. Consequences: working tree is dirty mid-sentence; external tools and AI TUIs (UX-19) may read half-written text; Git diffs reflect transitional states. Crash recovery needs no draft store.
  - Option B, explicit save plus external draft journal. Real file changes only on Cmd+S (or on close prompt). Drafts live in app-owned storage. Matches "git status stays clean while typing", but departs from macOS autosave convention, requires "Save changes?" prompts on close and quit, and is a data-loss risk if the journal fails.
  - Option C, hybrid: idle-debounced autosave to the real file (for example a few seconds after typing stops) plus an external draft journal for crash recovery of the in-flight buffer.
- Recommendation: Option C, with a visible save state (UX-F06) and a documented debounce. This is a recovery trade-off, which the charter reserves to the human product owner.
- `PROPOSED — HUMAN APPROVAL REQUIRED`: choose A, B or C; define debounce interval; define behavior when saving would trigger a conflict.
- Affected IDs: AC-DOC-010, AC-NFR-004, AC-WORK-006, AC-WORK-009, AC-WORK-013, UX-04, UX-22.
- Consequence: without a decision Aravind and Karthik will each assume a model.

### UX-F08 — Large-file and degraded-mode states are absent (P1, CER)
- Source: AC-NFR-002/003 (fixtures; numeric budgets TBD). Roadmap M8.
- Needed contract: a size/complexity threshold (TBD from benchmarks) at which the editor shows a persistent inline notice ("Large document: some live features are reduced"), states which features are reduced (live outline, live validation, AI full-context), keeps typing responsive, and offers a way to continue. Opening shows determinate progress with Cancel when parse exceeds roughly one second. Large diagram: reduced animations, optional "outline only" mode.
- Dependency: Iniya's fixtures and Aravind's benchmark numbers. I will write the UX once thresholds exist; until then, mark the spec "threshold TBD".

### UX-F09 — Read-only, permission and non-text file states (P1, CER)
Needed states and recommended behavior:

| Condition | Recommended behavior |
|---|---|
| File not writable (POSIX or locked flag) | Open read-only, notice with text label and "Make Editable" only if the OS allows; typing is blocked with a clear message, not silently ignored |
| Folder permission revoked or stale bookmark | Workspace shows "Access needed" with a single Reconnect action (native folder picker) |
| Workspace on a disconnected or offline volume | Sidebar shows workspace as unavailable; open documents keep their buffer; saving is disabled with explanation |
| Cloud placeholder (iCloud/Files Provider, not downloaded) | Row shows download state; opening shows progress and Cancel |
| Binary or non-UTF-8 file named `.md` | Do not open in the rich editor; offer Open With, or "Open as text with encoding" only if approved. Never rewrite encoding silently |
| BOM, CRLF/LF, trailing newline | Preserve exactly (supports AC-DOC-007/008, AC-IO-002); no UI unless user converts |
| Symlinks and aliases | Display with badge and accessible label; document behavior of save-through-link as an ADR item for Karthik |
| Case-insensitive name collision on rename/move | Inline error in the rename field, not a modal |
| Git conflict markers present in a file | Show as ordinary content with an informational notice; do not auto-resolve (UX-15 is P1) |

### UX-F10 — Offline and degraded-network states (P1, CER)
AC-WORK-004 makes core editing offline-capable, so offline must be unremarkable. Recommended: no persistent offline banner. Only AI and any update or provider surfaces show offline state, scoped to the control ("Provider unreachable. Retry. Switch to local model."). The "switch" action must follow AC-AI-005: never silently fall back to remote; the control states the privacy consequence before the user confirms.

### UX-F11 — Terminal (UX-19) lifecycle gaps (P1, CER)
UX-19 lists 12 states by name but gives no presentation. Additional states and interactions to specify:
- Quit, close window or close tab while sessions are running: a document-modal sheet listing running sessions and foreground process names, with Cancel as default (mirrors Terminal.app behavior). AC-TERM-006 refers to a "documented lifecycle policy" that does not exist (UX-F38).
- Relaunch: processes cannot be restored. Restore only panel layout and per-session name and working directory, and show each as "Ended (app quit)" with a "Start Again" action. Never auto-run a restored command (UX-19 security).
- Multi-line or large paste: use bracketed paste if the program requests it; warn on multi-line paste when the shell is not in bracketed-paste mode (Terminal.app and iTerm2 precedent). Needs product acknowledgement because it adds a prompt.
- Workspace moved or deleted while sessions run: session shows "Working directory unavailable"; shell is not killed.
- Exit display: exit code in text and SF Symbol, not color alone.
- Drag a file onto the terminal: insert the shell-escaped path (Terminal.app behavior). Specify and test with spaces, Tamil and emoji in file names.

### UX-F12 — Empty states for navigation surfaces (P2, TR)
Needed and currently unspecified: empty workspace (no documents; primary action "New Document", secondary "Open Folder"), empty outline ("Add a heading to see the outline"), no search results, empty asset browser, empty AI conversation with scope and privacy chip visible, empty terminal panel ("New Terminal" with cwd). Use `ContentUnavailableView`-style system empty states where available.

### Required states for the 12 missing screens (minimum list; to be expanded when authored)

| Screen | Specific states beyond the generic list |
|---|---|
| UX-02 Home/recents | No recents; recent item's folder missing or moved (offer Relink); recent on unmounted volume; very many recents; Open from Finder/Dock drop |
| UX-17 Recovery/conflict | Crash recovery with N drafts; draft older or newer than disk; conflict (both changed); external delete; external rename; failed compare (too large); recovery declined (confirm discard); multiple documents in conflict at once |
| UX-12 Provider settings | No provider; key invalid, expired or rate limited; Keychain access denied or unavailable; local model unavailable, downloading, or unsupported device (AC-AI-005); policy "never transmit" vs "ask"; test connection result; provider removed while in use |
| UX-05 Outline | No headings; skipped heading levels; very long headings; drag reorder undo; focus sync with editor; rename heading conflicts |
| UX-06 Palette/insert | No results; command disabled in context (show disabled, not hidden); mixed result groups (commands/documents/content, UX spec section 9); IME composition; recently used |
| UX-08 Diagram inspector | Mixed selection; unsupported property (shown disabled with reason); multiple selection of unlike types; no selection |
| UX-11 SVG editor | Unsafe content stripped (inform user what was removed); non-editable nodes marked; external resource blocked; huge path count |
| UX-13 Asset browser | Broken reference; unused asset; duplicate names on import; huge image; unsupported type |
| UX-14 Search | Index building; index deleted and rebuilding (AC-WORK-011); no match; cancelled; very large workspace |
| UX-15 Git | Not a repository; detached HEAD; conflicts; git not installed; commit failure; nothing to commit; user identity missing (no silent config writes) |
| UX-16 Export | Unsupported construct diagnostics; missing asset; export cancelled; destination unwritable; long-running with progress |
| UX-18 Preferences | Shortcut conflict; reset; setting managed or unavailable |

## 4. Keyboard, focus and menu findings

### UX-F13 — The AC for focus and keyboard are only as good as an unwritten focus map (P1, CER)
AC-UX-001 and 003 are testable only if the focus order and menu routing are written down. See F14 to F19.

### UX-F14 — No menu bar or shortcut map exists (P0, CER)
- Current: UX spec section 9 "Use native menus and menu-bar commands for standard application actions"; UX-19 "Keyboard shortcut defined in the approved shortcut map". No shortcut map is in the repo.
- Problem: every command needs a menu home before it can be implemented or tested. Without it Aravind will invent menus, and AC-UX-001 cannot be traced.
- Suggested: author `ux/KEYBOARD_AND_MENU_MAP.md` (UX-20). Appendix A is my proposed menu skeleton and shortcut candidates. Rule: every toolbar action, context-menu action and palette command also exists in the menu bar with the same enablement (HIG: menu bar is the complete command list).
- Standard menus must be present and standard: App (About, Settings with Cmd+,, Services, Hide, Quit), File (New, Open, Open Recent, Close, Save, Revert, Export, Print), Edit (Undo, Redo, Cut/Copy/Paste, Select All, Find submenu, Spelling and Grammar, Substitutions, Transformations, Speech, Start Dictation, Emoji and Symbols), Format, View (sidebar, inspector, toolbar customization, full screen), Window (standard), Help (Help search field).

### UX-F15 — Terminal versus editor shortcut ownership and the focus trap (P0, TR)
Conflicts:

| Key | Editor/app meaning | Terminal meaning | Recommendation |
|---|---|---|---|
| Tab | Move focus / insert indent / list indent | Shell completion, TUI navigation | Terminal captures Tab. Provide a documented focus-escape route that is not Tab (see below) |
| Shift+Tab | Previous control / outdent | TUI reverse | Same as Tab |
| Esc | Dismiss popover, palette, slash menu | TUI cancel/vim | Terminal gets Esc. App-level dismissal only when the terminal is not first responder |
| Ctrl+C / Ctrl+D / Ctrl+Z | none | SIGINT / EOF / suspend | Never bind in app menus; terminal owns Ctrl combinations |
| Ctrl+A/E/K/U/W/R/L | Emacs-style text editing in native text views (Ctrl+A/E/K) | Shell line editing | When terminal is focused, pass through; menu bar must not claim them |
| Cmd+C/V/A/F | Copy/Paste/Select All/Find | Same actions, terminal-specific | Route through responder chain to the terminal view; Cmd+C copies selection, never sends SIGINT |
| Cmd+K | Link (Pages convention) or palette | "Clear screen" (Terminal.app) | See F17 |
| Cmd+W | Close document/tab | Close session? | Define: Cmd+W closes the focused tab or window; closing a terminal session requires its own item (File > Close Terminal Session or a visible button) with the quit-style confirmation |
| Cmd+T / Cmd+N | New tab/document | New terminal tab/window in Terminal.app | App meaning wins in editor; when terminal panel is focused, "New Terminal Session" appears as an explicit item and shortcut |
| Cmd+Z | Undo | No terminal undo | Terminal does not participate in document undo; Edit > Undo is disabled with terminal focus |
| Option as Meta | Special characters (Tamil, accents via Option) | Meta/Alt for readline and TUIs | Make "Option as Meta" a terminal setting; default off so Option text entry works |
| F-keys, Ctrl+Arrow | Mission Control reserved | TUI use | Do not claim; note macOS system reservations |

Focus-escape recommendation: a View menu command "Return Focus to Editor" plus a region-cycling command (see F19). Whatever the key, it must be intercepted before the terminal consumes it, and it must be announced in the terminal's accessibility help text. AC-UX-003 ("No unintended focus traps") and AC-TERM-015 ("without breaking normal TUI keyboard behavior") together demand this. This is the single most likely accessibility failure in M6.

### UX-F16 — Responder chain and menu validation across three different input surfaces (P1, TR)
- The editor, the diagram canvas and the terminal are different first responders (and the editor may be a web view, TD-003). Edit and Format menu items must target the first responder, validate per surface, and show surface-appropriate titles ("Undo Add Node", "Undo Accept AI Changes").
- Required: toolbar buttons and menu items share one action path, so state and enablement cannot drift. A toolbar action must not steal first responder (UX-04 acceptance "No focus loss after toolbar/menu operations" is testable by asserting first responder before and after).
- If the editor is WKWebView, all standard Edit/Format/Find/Services/Spelling/Writing Tools behaviors must be bridged; list as scorecard criteria for TD-003 (F21).

### UX-F17 — Cmd+K, command palette and slash menu need disambiguation (P1, TR)
- Cmd+K is "Insert Link" in Apple Pages and many editors, and "Clear Screen" in Terminal.app. Recommend: Cmd+K = Add Link (editor); command palette on Cmd+Shift+P (verify no system conflict with Page Setup usage in the App menu; Print Setup uses Cmd+Shift+P in some apps, which we do not need). Final choice in the shortcut map.
- Slash menu: triggers only at the start of an empty block or after whitespace; never during IME composition; Esc closes without deleting the typed slash; typed characters filter; Return inserts; the menu is a listbox exposed to VoiceOver with the selected item announced. It must not intercept "/" in URLs or file paths, so the trigger cannot be a bare "/" anywhere in text.
- Command palette: a transient floating panel (NSPanel-like) or sheet with text field; Esc dismisses and restores the exact previous first responder (AC-UX-003).

### UX-F18 — Diagram canvas needs a keyboard model; the outline alternative must have editing parity (P1, TR)
- AC-DIAG-008 asks for "a navigable structural representation or equivalent accessible description". A read-only description satisfies the letter but excludes blind and switch users from creating diagrams, which the persona goals imply ("Eliminate the need for users to know Mermaid").
- Recommendation: the diagram outline is a full alternative editing surface: list of nodes with their outgoing connections; commands to add node, connect, edit label, change shape, delete; all reachable by keyboard and VoiceOver; all update the same model and undo stack.
- Canvas keyboard model (proposed): canvas is one Tab stop (Tab enters, Tab leaves; no trap); arrow keys move selection to the nearest node in that direction; Return edits label; Cmd+Return adds a connected node; Delete removes; "Connect to..." command opens a node picker so connection never requires dragging; Option+arrows nudge only if layout coordinates are persisted (see F42); Cmd+0 fit; Cmd+/Cmd- zoom (does not collide with text zoom because focus differs; document in map).
- VoiceOver structure: canvas = group "Flowchart, 7 nodes, 8 connections, direction top to bottom"; node = "Label, rectangle, 2 outgoing, 1 incoming"; edge = "From A to B, label". Custom rotor entries for Nodes and Connections.

### UX-F19 — Full Keyboard Access, tab order and region cycling (P1, TR)
- Proposed default focus order for the main window: sidebar, document canvas, inspector, AI panel, terminal panel; toolbar reachable by the system toolbar-focus command (do not remap).
- Provide "Move Focus to Next/Previous Region" in the View menu (Apple pane-cycling conventions use F6 variants; verify against current system shortcuts) and named commands "Focus Sidebar", "Focus Editor", "Focus Inspector", "Focus AI Assistant", "Focus Terminal".
- Every custom control (diagram canvas, AI change rows, slash menu, session list, tab bar if custom) must be a first responder, draw a visible focus ring that survives Increase Contrast, and be operable with Space/Return under Full Keyboard Access. Test with Full Keyboard Access on; this is a manual check (section 8).
- Hidden panels: showing a panel via menu moves focus into it; hiding it returns focus to the previously focused region. Resizing must not drop focus.

### UX-F20 — Shortcut customization (UX-18) must not break system or terminal expectations (P2, TR)
Conflict detection against the menu map and known system reserved shortcuts; reset to defaults; Terminal Ctrl combinations not rebindable at app level. Export/import of shortcut sets belongs in app-owned storage, never the workspace.

## 5. Accessibility findings

### UX-F21 — Accessibility of embedded surfaces is the largest unscored risk (P0, TR)
- Current: TD-003 (rich editor) is decided by "prototype; task/accessibility scorecard" but the scorecard weights are not defined. Terminal renderer candidates (M0 workstream 9) have no accessibility criterion. The diagram canvas is custom by necessity.
- Problem: a WKWebView editor typically needs bridged accessibility (headings, lists, tables, links, selection, live regions), native text services (Look Up, Writing Tools, dictation, spell check, Services, text replacement, IME for Tamil and CJK), and native caret/selection behavior (UX-04 "Native-feeling text selection"). A custom terminal renderer may expose no text to VoiceOver.
- Suggested: make these hard gates in the spike scorecards (not weighted points):
  1. VoiceOver can read, navigate by heading/list/table/link, and edit text; selection changes are announced.
  2. IME composition works (Tamil transliteration or Tamil99, Japanese) with no dropped or duplicated characters.
  3. System text features work: spelling and grammar, text replacement, Look Up, dictation, Services, Writing Tools if the platform offers them.
  4. Terminal: scrollback text is exposed to VoiceOver or an accessible "Output as text" alternative exists; session status changes are announced; ANSI palette honors minimum contrast (F23).
- Classification TR (it sharpens how the existing AC-UX-002 and the TD-003 criterion are evaluated; it does not remove a requirement).
- Owner: Aravind runs spikes; Nila defines scorecard items; Iniya scripts the scenarios; Vignesh/Yazhini review.

### UX-F22 — "Dynamic Type" does not map directly to macOS (P1, TR)
- Current wording: PRD "Dynamic Type/system text scaling where appropriate"; DESIGN_SYSTEM "Preserve user/system text scaling where practical"; UX spec "Dynamic text support where practical."
- Problem: not testable ("where practical"), and macOS has no iOS-style Dynamic Type across all apps. The system offers a text size setting in Accessibility that only some controls and apps honor, plus per-app zoom.
- Suggested interpretation (no AC change needed; this is a test interpretation): (a) all application chrome uses system text styles, never fixed point sizes, so it responds to the system text size setting where the OS supports it; (b) the document canvas has an in-app text size (View > Make Text Bigger/Smaller/Actual Size) independent of chrome, remembered in app state; (c) layouts must not truncate controls at the largest supported setting: define a test at the maximum system size with Tamil and English labels; (d) minimum body size 13 pt for chrome; document default set by typography spec.
- Affected: AC-UX-002, AC-UX-006, DESIGN_SYSTEM section 9.

### UX-F23 — Contrast, appearance and transparency requirements need numbers (P1, TR)
| Setting | Contract |
|---|---|
| Contrast | Text 4.5:1 (3:1 for 18 pt or bold 14 pt and larger), UI components and focus indicators 3:1 against adjacent colors, in Light and Dark. Verified on the token table, not by eye |
| Increase Contrast | Borders and separators strengthen; custom strokes (diagram edges, selection handles) use a heavier variant token; system semantic colors adapt automatically; custom tokens must define an increased-contrast variant |
| Reduce Transparency | Sidebar, toolbar, palette and panels fall back to opaque system backgrounds; no content depends on translucency to be readable |
| Differentiate Without Color | Every status has icon plus text; diagram validation, diff, save state, terminal state follow F24 |
| Terminal ANSI palette | Enforce minimum contrast against the background (as many terminals do) and offer a high-contrast profile; dim and bright variants must remain readable in both appearances |
| Appearance | Light, Dark and Auto verified at every approved window size; screenshot comparison must cover both |
- AC-UX-007 and DESIGN_SYSTEM reference "approved design tokens"; no token table exists. Nila to produce `design-system/TOKENS.md` before M1 screens are accepted (UX-F27).

### UX-F24 — Color-independent status specifics (P1, TR)
| Status | Non-color encoding |
|---|---|
| Save state | Text label in title region, plus the standard Edited indicator |
| AI diff | "Added", "Removed", "Changed" text in row header; leading symbol; underline for additions and strikethrough for deletions in text; VoiceOver reads "Added: ..." |
| Validation | Icon shape differs by severity (error, warning), plus text; error is announced on focus |
| Terminal session | Icon shape plus text: Running, Starting, Exited (code 0), Exited (code N), Failed to start |
| Provider/privacy | Chip with text "On device" or "Remote: <provider>" and icon |
| Terminal vs AI visual distinction (AC from UX-19) | Different container, label ("Terminal" vs "Assistant"), icon, and monospace vs proportional type; not only color |

### UX-F25 — VoiceOver announcement policy and rotor (P1, TR)
- Do not announce every streamed AI token. Announce "Assistant is responding" once, then "Response ready, N proposed changes" at completion. Provide a way to read the response by paragraph.
- Announce save-failed and conflict immediately and with high priority; do not announce routine autosaves (they would interrupt dictation and typing). "Saved" is available as status text, not spoken unless focused.
- Rotors: Headings, Links, Tables, Diagrams, Code Blocks, Unresolved AI Changes, Validation Issues.
- Change review rows: label "Change 2 of 5, paragraph 3, modification, not yet accepted", actions "Accept", "Reject", "Show details".
- Sidebar rows: "Name, document, edited" or "folder, collapsed, 12 items".
- Provide VO labels for all icon-only toolbar items. Tooltips are not a substitute.

### UX-F26 — Reduce Motion inventory (P1, TR)
List every transition now so AC-UX-005 has a finite test list: sidebar/inspector/AI/terminal panel show-hide; focus mode enter/exit; tab/document switch; AI streaming caret and response reveal; change-review accept/reject; diagram zoom and fit; node insertion; progress indicators (indeterminate spinners are acceptable, bounce effects are not); palette appearance. Under Reduce Motion: replace slide/scale with fade or instant; no auto-scrolling animation; streaming text appears in chunks without typewriter effect. Cross-fades remain acceptable under Apple's guidance.

### UX-F27 — Requirements that are not testable as written (P1, TR/DD)
I am not rewriting acceptance criteria. Proposed testable interpretations can live in test-interpretation docs (Kaviya/Iniya authority). Any edit to AC text is `PROPOSED — HUMAN APPROVAL REQUIRED`.

| Source | Phrase | Problem | Proposed testable interpretation |
|---|---|---|---|
| UX spec 12, DESIGN_SYSTEM 9 | "Dynamic text support where practical" | "Where practical" | See F22 |
| UX spec 12, PRD NFR | "High-contrast support", "Sufficient contrast" | No threshold | F23 numeric contract |
| AC-UX-002 | "meaningful labels, roles, values, state" | "Meaningful" | `performAccessibilityAudit()` passes with zero unwaived issues, plus a manual VoiceOver checklist per screen |
| AC-UX-003 | "No unintended focus traps" | Unbounded | Scripted check: from each region, Tab and the region-cycling command reach every other region within N steps; terminal and canvas have a documented exit |
| AC-UX-006 | "approved compact MacBook ... sizes" | Sizes not defined | Define sizes (e.g. compact 900x600, standard 1280x800, large 2560x1440, full screen, half-screen tile) as test constants. Needs Kaviya/Nila to publish |
| AC-UX-007 | "approved design tokens" | No tokens exist | TOKENS.md first |
| AC-UX-004 | "without loss of readability or semantic meaning" | Subjective | Contrast numbers plus screenshot review checklist |
| AC-DIAG-008 | "equivalent accessible description" | Equivalence undefined | F18 parity requirement |
| AC-TERM-009 | "clearly communicates" | Subjective | Specified surface: persistent header line in the terminal showing shell, working directory and "Runs with your account's permissions", plus first-use sheet; test asserts presence and accessibility label |
| UX-03 AC | "Main canvas remains visually dominant"; "calm" | Subjective | Canvas minimum width/area ratio per window size; qualitative review recorded as human design review (M8 gate) |
| UX-03 AC | "No essential action is available only through an undiscoverable gesture" | "Undiscoverable" | Every action has a menu bar item (F14) |
| UX-04 AC | "Normal editing never exposes Markdown syntax" | Marked-up input rules (typing `**`) | Define whether typed Markdown shortcuts transform live; the characters must not remain visible after the rule fires |
| UX-10 | "one logical undo unit where feasible" | "Where feasible" vs AC-AI-010 "exact" | F46 |
| UX-07 | "GitHub-compatible rendering is validated" | Depends on pinned profile | Pin the profile and renderer version in test fixtures (Iniya) |
| PRD metrics | "without reading documentation" | Needs usability protocol | Task-based moderated test with defined success rate; human design review |

### UX-F28 — Tamil and Indic-script support in the editor and the UI (P2, TR)
- The product name has a Tamil form (இயல்). BRAND_IDENTITY asks for a "subtle cultural expression" and TD-003's corpus lists CJK and combining marks but not Indic scripts specifically.
- Risks: Tamil uses complex shaping, combining vowel signs, and taller line metrics. Caret movement and selection must be by grapheme cluster, find must handle normalization, line height in the document typography must be sufficient so ascenders and descenders do not clip, font fallback must be defined (system fallback is acceptable), and the monospace code font needs a fallback for Tamil in comments and diagram labels (diagram text layout too).
- Suggested: add Tamil fixtures to the editor, Mermaid label and SVG text corpora; add Tamil input (Tamil99 and transliteration) to the IME scenario in F21. UI localization strategy (English only at first?) is a DD for Kaviya; do not hard-code strings (use string catalogs) so localization stays possible.
- The brand name appears in menu bar and About as "IYAL"; set an accessibility pronunciation hint only after the human product owner confirms the pronunciation (BRAND_IDENTITY: "validate with intended international audiences").

## 6. Native Mac interaction risks

### UX-F29 — Document model: NSDocument-per-file, custom, or hybrid (P0, DD)
- Current: not decided in any approved text. The architecture documents were not in my read list, so I raise the UX implications and defer the decision to the ADR process (Aravind, Karthik, Arul).
- Why it matters to UX: NSDocument provides, for free and consistently, the title-bar proxy icon and rename, "Edited" indicator, Open Recent, Revert To / Browse All Versions (if autosaves in place), Duplicate, Move To, Lock, document-modal save/close sheets, external-change presentation through file coordination, window restoration and Quit-time unsaved review. A custom model must re-implement and test each, and will drift from user expectations.
- Concerns for NSDocument: safe-save writes a transient file in the destination directory (PRD section 7 permits a transient swap file only when verified and cleaned; AC-WORK-013); Versions stores are system-owned outside the workspace (acceptable but must be verified with AC-WORK-008/009); one document per window by default, whereas IYAL has a workspace container with many documents; folder-based workspace is not a document type.
- Recommendation: spike a hybrid. A workspace controller (custom) owning the folder, sidebar and registry, with NSDocument subclasses (one per Markdown file) for editing and saving. Spike must prove AC-WORK-006/013 and AC-WORK-008/009 and the undo behaviors in F37.
- Classification: DD, with TR guidance. If the spike lands on a fully custom model, that is a material departure from native conventions and goes to the human product owner.

### UX-F30 — Window and tab model (P0, DD/PPC conditional)
Options for "multiple documents in tabs or an equivalent native-feeling model" (PRD P0):

| Option | Description | Native fit | Cost/risk |
|---|---|---|---|
| A. Native window tabbing | Each document is its own window; tabs via system window tabbing; each window repeats sidebar | High: system tab bar, Cmd+T, Cmd+Shift+[ ], Window menu, merge/move tabs, full a11y free | A workspace sidebar per tab is redundant and consumes state; terminal sessions and AI state must be shared across windows, so they need a workspace-level controller |
| B. One workspace window, sidebar selects the document, no tab bar | Notes and Pages-style single document view with back/forward | High | Does not meet "tabs" literally; "equivalent" is arguable; poor for rapid switching between several files |
| C. One workspace window, in-window custom tab bar | Xcode and Safari-like | Medium: custom control, needs full a11y, keyboard (Cmd+Shift+[ ], Cmd+W, reorder, overflow), drag out to new window | Highest cost; a material departure if it replaces system tabbing |

- Recommendation: M1 ships A or B (A preferred if the workspace controller works across windows), defer C. The UX-03 statement "tabs or document switching must preserve selection and scroll position" holds for both.
- If the team picks C: `PROPOSED — HUMAN APPROVAL REQUIRED` as a custom replacement of native window tabbing.
- Terminal and AI scope per window versus per workspace is part of this decision (F38).

### UX-F31 — Trailing-panel competition and window minimums (P1, TR)
- Current: UX-03 lists a trailing inspector, an optional AI workspace, a leading sidebar, a bottom terminal and the canvas. Inspector and AI panel are both trailing; "AI panel ... must not permanently consume the writing canvas."
- Problem: on a compact MacBook window a sidebar, a trailing panel and a bottom terminal can leave less than a usable column of text.
- Recommendation: one trailing column hosting either Inspector or AI Assistant (segmented control or tabs at its top, as Xcode inspector areas), not two simultaneous trailing panels. Terminal is a bottom panel. Define minimum canvas width and collapse order for the compact size: terminal height clamps first, then trailing column auto-collapses before the sidebar, and AC-UX-006 tests that the canvas never drops below the minimum. Provide explicit window minimum size to be agreed with Aravind. Sidebar and inspector use the system split-view items so system sidebar behavior, collapse animation and Liquid Glass treatments come with the platform.
- Layout detail depends on the minimum OS decision (F33).

### UX-F32 — Five named layout modes risk mode-confusion (P1, PPC)
- Current wording (UX spec section 4): "Layout modes: Focus, Writing, Design, AI, Workspace ... arrangements of the same workspace."
- Problem: Five named presets have no native equivalent and compete with independent panel toggles, full screen, and the system toolbar customization. Users can end up unable to tell which arrangement a state corresponds to. The spec itself warns "Do not create separate modes that duplicate state".
- Suggested wording: "The View menu provides independent show/hide commands for the sidebar, inspector, AI assistant and terminal, plus a Focus mode that hides non-essential chrome. Named presets are not provided in M1."
- `PROPOSED — HUMAN APPROVAL REQUIRED` because the UX spec baseline describes five modes; removing four is a scope and UX change. Affected: UX spec section 4, UX-03. Consequence if accepted: simpler shell, less test surface; the presets can return later as saved layouts.

### UX-F33 — Minimum OS, Liquid Glass and toolbar contract (P1, DD)
- Minimum macOS version is TD-002 (open). It decides: Liquid Glass materials and system toolbar/sidebar treatment (macOS 26 SDK), Foundation Models availability (macOS 26 and Apple Intelligence-capable hardware), and available SwiftUI inspector/search behaviors.
- Design contract regardless: use system toolbar, sidebar and inspector; do not paint custom backgrounds behind toolbar areas; do not stack custom blur on system glass; keep toolbar to frequent actions (UX spec section 4); every toolbar item has a label, tooltip and VO name, supports toolbar customization where the system provides it; title area shows document name with proxy icon.
- If the baseline is below the Liquid Glass release, the design system needs a documented fallback appearance. Aravind and Arul to report the decision before UX-03 is finalized.

### UX-F34 — Settings window, onboarding and provider settings need one architecture (P1, TR)
- Use the system Settings window (Cmd+,), tab or sidebar panes per HIG, instant-apply (no OK/Apply), no custom window chrome. Panes: General, Workspace, Editor, AI Providers and Privacy, Terminal, Shortcuts, Accessibility.
- UX-01 step 4 to 5 (AI setup, privacy choice) and UX-12 are the same controls. Define them once as shared components that appear inline in onboarding and in the Settings pane, so one persistence path and one set of accessibility labels exist.
- All settings persist in app-owned storage (AC-WORK-010), with credentials in Keychain.

### UX-F35 — Sheets, popovers, alerts and panels need a written rule (P1, TR)
| Pattern | Use for | Not for |
|---|---|---|
| Document-modal sheet | Conflict resolution, save-failed, destructive delete confirmation, quit with running terminal sessions, remote-transmission disclosure (first time), AI shell approval | Frequently repeated, low-risk prompts |
| App-modal alert | Rare; only when no window exists | Anything tied to a document |
| Popover | Link editing, language picker, table cell options, color/shape pickers, scope selector | Anything that must block until a decision |
| Inspector | Persistent property editing | Confirmations |
| Inline banner | Non-blocking states: external reload notice, large-file notice, read-only | Anything requiring a decision before continuing editing |
| Command palette panel | Command, document and content search | Settings |
- A conflict in one document must not block other documents in the workspace. AI approval prompts must not hide the command and working directory (AC-TERM-010).
- All sheets: default button is the safe option for destructive actions, Cancel on Esc, focus restored to the invoking control on dismiss (AC-UX-003), VO reads title and message first.

### UX-F36 — Drag and drop matrix (P1, TR)
| Source | Target | Behavior |
|---|---|---|
| Finder file/folder | Sidebar folder | Copy by default across volumes, move on same volume per Finder convention; Option forces copy; progress and undo for the batch |
| Finder folder | App icon in Dock / empty main window | Open as workspace (native flow, same permission handling as UX-01) |
| Finder image | Document canvas | Copy into project assets with a portable relative reference (AC-DOC-004); conflict naming rule decided before M2 (UX-13); undo removes the reference and the copied file, or the spec states the file is kept |
| Sidebar document | Another folder in sidebar | Move; AC-WORK-007: show affected references; spring-loaded folders |
| Sidebar document | Finder, Mail, Terminal | File promise or file URL; terminal receives shell-escaped path |
| Sidebar document | Document canvas | Insert internal link (needs explicit gesture or modifier to avoid accidental insertion) |
| Text selection | Terminal | Insert as typed text (bracketed paste), with the multi-line caution from F11 |
| Outline heading | Reordering within outline | Moves the entire section; one undo unit; VoiceOver alternative via "Move Section Up/Down" commands (drag-only reorder violates "no essential action only through an undiscoverable gesture") |
- Drop targets show system highlight; all drags have a keyboard alternative (menu or palette command).

### UX-F37 — Undo semantics, especially AI change review (P0, TR)
- Problem set: (1) UX-10 says one logical undo unit "where feasible"; AC-AI-010 says "exact pre-change logical state". AC governs. (2) An AI proposal can become stale when the user keeps typing. (3) Embedded diagrams may have local undo. (4) File operations (rename, move, delete) are not text undo. (5) External reload and conflict resolution interact with undo history. (6) Undo must work after autosave.
- Contract proposed:
  1. One undo manager per document. A diagram embedded or opened focused in the same document shares it; a focused diagram workspace uses the same manager so Cmd+Z behaves identically and Edit > Undo titles name the action.
  2. Group by gesture: a drag or a typing burst is one unit; "Accept All" is one unit; "Accept Selected" is one unit per accept action; each independent partial accept is separately undoable (AC-AI-009 plus AC-AI-010).
  3. A pending proposal is not part of the document or undo stack until accepted. Rejected proposals leave no trace (AC-AI-008).
  4. Stale proposals: when the underlying blocks change after a proposal is created, mark affected operations "Out of date" with text (not color only), disable Accept for them, offer "Ask AI to revise", and never auto-apply to shifted ranges.
  5. Undo survives save/autosave. After external reload or conflict resolution the history policy is explicit: reloading from disk clears history for that document and warns; "Keep my version" retains it.
  6. File operations: a separate file-operations undo list is a recommended P1 (Finder-style), with delete implemented as move to Trash for recovery (AC-WORK-007). Cmd+Z in the sidebar undoes file operations only while the sidebar is focused.
  7. Terminal never participates in document undo.
- Iniya to add undo-history scenarios; Karthik to confirm the change-set model supports exact inverse operations.

### UX-F38 — State restoration and application lifecycle (P1, TR/DD)
- Restoration stores window frames, open documents, selections, scroll positions, panel visibility and per-session terminal metadata in app-owned storage only (CLAUDE.md invariant). Opening a restored workspace requires revalidating access and showing UX-02 states when it is gone (moved, offline, permission changed).
- Decide and document: does closing the last workspace window quit the app or leave it running (native document apps normally stay running; terminal sessions in a closed window must either be terminated with confirmation or kept alive in a visible way, otherwise "hidden running processes" appear, which violates "No hidden command execution")? Recommended: closing a window with running sessions prompts; no session ever runs without a visible owner window or a menu bar status item.
- Quit: Cmd+Q reviews unsaved documents and running terminal sessions in one sheet.
- Handoff to AC-TERM-006 "documented lifecycle policy": needs a doc; UX-24.

### UX-F39 — Sandbox, security-scoped bookmarks and the Mac App Store versus a real PTY terminal (P0, DD, flag to Arul/Aravind/Karthik)
- The product requires launching the user's real shell, with the user's environment and privileges (PRD 6A, AC-TERM-001/009). A sandboxed app's child processes inherit the sandbox, so this behavior is effectively unavailable to a sandboxed (Mac App Store) distribution. CLAUDE.md mentions security-scoped bookmarks, which suggests a sandboxed assumption somewhere.
- UX consequences: onboarding permission states differ (UX-01 "Folder access denied": with a sandbox, access is by picker only and persists through bookmarks; without it, TCC prompts for Documents/Desktop/Downloads or removable volumes can still appear). Terminal commands can reach anything the user can. "Command privilege disclosure" (AC-TERM-009) wording must match the real model.
- Not mine to decide (distribution strategy is open in PRD section 9). Request: Aravind, Karthik and Arul record the distribution and sandbox position in an ADR before UX-01 and UX-19 are finalized. If Mac App Store is intended, the terminal requirement conflicts with it and goes to the human product owner.

### UX-F40 — Command palette and search are different surfaces with different native expectations (P1, TR)
UX spec section 9 asks for a command palette and a search "distinguishing commands, documents, and content results". Two entry points: palette (commands first), Find in document (standard Cmd+F find bar), Find in workspace (Cmd+Shift+F, M7). Do not reinvent in-document Find: use the system find bar or find panel conventions where the editor surface supports them (another point in the F21 scorecard).

### UX-F41 — System integration surfaces (P2, TR)
Plan for: Services menu, Share and Quick Look of documents from the sidebar, Open Recent and Dock menu (recent workspaces), Spotlight (ordinary Markdown is indexed by the system without app marker files; verify AC-WORK-008), Writing Tools and dictation in the editor (F21), Handoff/iCloud not in scope, Stage Manager and split-view tiling (UX spec section 13), Full Screen with toolbar auto-hide, macOS notifications only for long-running AI or export tasks when the app is inactive and only if the user opted in.

## 7. Conflicts between product intent and UX

I raise these; I do not resolve product scope.

### UX-F42 — Mermaid layout coordinates and "movement" versus state isolation (P0, DD, human clarification)
- Current wording: UX-07 "Layout coordinates may be editor metadata only if they are not required for rendering in GitHub." AC-DIAG-007 "Node/edge creation, deletion, movement and property changes support undo/redo." PRD section 7 and AC-WORK-008/010/012: no app-managed metadata in the workspace; all app state lives outside it; cloning or moving a workspace must not require identity markers.
- Problem: Mermaid flowcharts auto-layout; the standard source has no coordinates. "Movement" therefore has no durable representation in the workspace. If coordinates are stored in app-owned storage, they are lost on clone, relink, other machines and other collaborators, and the diagram looks different after a rebuild of derived state. If "movement" means reordering or reparenting nodes in the graph, users see surprising layout jumps.
- Options: (1) Define movement as semantic only (reorder, change connections, subgraph membership); canvas positions are always auto-layout, with nudging disabled. (2) Store coordinates in app-owned storage keyed by workspace-relative path and content hash, treating them as disposable preferences and showing auto-layout when absent. (3) Offer explicit conversion to SVG for freeform layout (UX-07 already says "offer SVG conversion explicitly").
- Recommendation: option 1 plus option 3, with option 2 as a later enhancement. This needs the human product owner to confirm what "movement" in AC-DIAG-007 means, because it concerns an acceptance criterion's interpretation.
- `PROPOSED — HUMAN APPROVAL REQUIRED`: clarify AC-DIAG-007 "movement" as "semantic reordering/reparenting and (if option 2 is adopted) disposable app-owned layout offsets".

### UX-F43 — "Source syntax hidden" versus repair, fallback and power-user needs (P1, PPC)
- Current wording: UX spec section 6 "Source syntax is not shown in normal editing"; UX-07 "Validation feedback should identify the relevant object and offer a repair path"; UX-04 "show a safe fallback" for unsupported constructs; PRD persona: engineering leads who want versionable diagrams.
- Problem: a repair path for malformed Mermaid, or any edit of an unsupported-but-preserved construct, requires showing or editing source. Without an approved source view, unsupported blocks are read-only dead ends and invalid diagrams cannot be fixed in the app, which pushes users to another editor and invites external-edit conflicts.
- Suggested wording: "A Show Source command is available per block (and for the whole document) as an explicit opt-in, read-only by default for unsupported constructs, and editable only for Mermaid and unsupported blocks after confirmation. Source remains hidden in normal editing." Edits made there round-trip through the same preservation and validation path.
- `PROPOSED — HUMAN APPROVAL REQUIRED` (changes the stated persona promise "no knowledge of markup needed" by adding an optional escape hatch; affects AC-DOC-001 interpretation, AC-DOC-007, AC-DIAG-006, UX-04, UX-07).
- Consequence if rejected: the spec must state what users do with invalid or unsupported source (open in external editor? "Open With" only), and the conflict flow (UX-17) must be solid because external editing becomes the repair path.

### UX-F44 — Onboarding length and the privacy default (P1, PPC)
- Current: UX-01 flow has six steps and puts "Privacy choice: local-only / ask before remote transmission / configured cloud provider" at step 5, before the first document.
- Problem: HIG favors short onboarding that gets users into content; the spec itself says "Do not force AI setup before the user can write". A privacy choice before any AI exists is abstract. The default also sets a security/privacy default, a human-reserved decision.
- Suggested flow: (1) Welcome with two actions: Create Workspace, Open Folder. (2) Optionally a one-screen explanation of file ownership (skippable). (3) Land in a document. AI and privacy are deferred to first use of an AI feature or the Settings pane; until then no content leaves the device. First AI use shows a short sheet: choose On-device, Ask each time (recommended default), or a configured provider.
- `PROPOSED — HUMAN APPROVAL REQUIRED`: both the shortened flow and the default of "no remote transmission until the user chooses". The "no remote until user chooses" outcome is consistent with CLAUDE.md invariants, so I expect low controversy, but AI data-sharing defaults are human-owned.
- Affected: UX-01, UX-12, AC-AI-006, AC-SEC-004.

### UX-F45 — Remote disclosure model: "before first use" versus per-setting (P1, DD)
- Current: UX-09 "disclosed before first use and according to user privacy settings"; AC-AI-006 "Before document content is sent to a remote provider, the application follows the user's explicit privacy setting and clearly identifies the provider and scope."
- Problem: "Ask each time" produces prompt fatigue; "disclosed once" can hide scope changes (selection versus whole project). Remote scope expansion is the risky moment.
- Suggested contract: (a) a persistent chip in the assistant showing "On device" or "Remote: <provider>" and scope ("Selection", "Document", "Project: N files") before sending; (b) a confirmation sheet when the setting is Ask each time, the provider changes, or the scope widens beyond what was previously approved; (c) on approval to proceed without asking again, scope is bounded and displayed. Needs the human to confirm the policy matrix (privacy defaults).
- Classification DD, policy is human-owned.

### UX-F46 — UX-10 "where feasible" versus AC-AI-010 "exact" (P1, CER)
- Current: UX-10 "On acceptance, create one logical undo unit where feasible." AC-AI-010: "restoring the exact pre-change logical state."
- The acceptance criterion is immutable and governs; "where feasible" should read as "one unit; if an accepted change set is applied in multiple steps, one Undo restores the complete pre-acceptance state." I own UX-10, so I will align the spec in the revision. Not a product change. Flagged so nobody treats "where feasible" as a waiver.

### UX-F47 — AI shell approval surface and visual distinction (P1, CER)
- Current: AC-TERM-010 requires command and working directory to be visible before execution; UX-19 requires distinction between terminal processes and built-in AI actions.
- Contract: approval is a document-modal sheet showing the exact command (monospaced, selectable, full text with wrapping not truncation), working directory, environment context, and the requester ("Built-in assistant"). Buttons: Run, Don't Run (default). A "Always allow..." policy option requires an explicit, narrow-scope configuration pane, not an inline checkbox. After execution, the output appears in a labeled "Assistant command" container, visually and textually distinct from terminal sessions (F24). Never put the approval into a toast or notification only.
- Flag for Aravind: requires a path to show the approval even when the AI panel is hidden.

### UX-F48 — Terminal "privilege disclosure" design (P2, CER)
Specified in F27: persistent terminal header line plus first-use sheet. Make the first-use sheet shown once per user (stored in app state), not per workspace, to avoid fatigue; the header text remains.

## 8. Review evidence plan and Mac-runner needs

- Automated on GitHub-hosted macOS runners (per project policy): XCUITest with `performAccessibilityAudit()` per screen; screenshot capture at the approved window sizes in Light, Dark, Increase Contrast and Reduce Motion where runner configuration supports toggling; keyboard-sequence UI tests for menus and focus order; the focus-restoration checks in F17/F35.
- Cannot be judged by hosted CI; I will review artifacts and list manual checks that may justify a Mac-runner request later (do not queue now): real VoiceOver navigation and announcements, Full Keyboard Access, IME composition (Tamil, Japanese), Writing Tools and dictation, Stage Manager and tiling, Increase Contrast and Reduce Transparency visual quality, trackpad gestures, drag and drop between apps, Quick Look and Services. A single consolidated request in `project/MAC_RUNNER_QUEUE.md` is preferable to many small ones.
- Evidence format for my later reviews: finding ID, severity, screenshot or recording, build SHA, window size, appearance and accessibility settings.

## 9. Human decisions needed

| # | Finding | Decision | Recommendation |
|---|---|---|---|
| H1 | UX-F07 | Autosave and recovery model (A in place / B explicit save + draft journal / C hybrid) and debounce | C |
| H2 | UX-F39 | Distribution and sandbox position (terminal versus Mac App Store) | Record ADR; do not assume sandbox |
| H3 | UX-F42 | Meaning of "movement" in AC-DIAG-007 for Mermaid under workspace isolation | Semantic only, plus explicit SVG conversion |
| H4 | UX-F43 | Opt-in "Show Source" and source-level repair path | Approve as opt-in, read-only default |
| H5 | UX-F44, F45 | Shortened onboarding, AI/privacy default and disclosure matrix | No remote until chosen; "Ask each time" default after first use |
| H6 | UX-F32 | Removal of the five named layout modes from the M1 baseline | Approve |
| H7 | UX-F30 | Only if the team chooses a custom in-window tab bar (Option C) | Prefer native window tabbing |
| H8 | UX-F29 | Only if the document model ends fully custom (a departure from NSDocument conventions) | Prefer hybrid |

Not a human decision (already authorized or approved text): F01 to F06, F08 to F12, F14 to F28, F31, F33 to F38, F40, F41, F46 to F48.

## 10. Cross-team challenges

**Kaviya**
- Publish a milestone column and reconcile the P0/P1 mismatches in F04. Which screens are in M1 exactly (UX-17, UX-02, minimal UX-18)? Is the outline M1 or M2?
- Define the autosave policy (F07) as a requirement for the human to approve, and write the lifecycle policy that AC-TERM-006 references (F38).
- Publish window-size constants and design tokens ownership for AC-UX-006/007 (F27).
- Decide the UI localization strategy (F28) and the minimum macOS version with Aravind (F33).
- Take F43 to F45 to the human with the options in this audit; mark them `PROPOSED — HUMAN APPROVAL REQUIRED`.

**Aravind**
- Respond on feasibility of: NSDocument hybrid (F29), native window tabbing across a shared workspace controller (F30), a single trailing column hosting Inspector or AI (F31), and system split-view items (F33).
- Include accessibility hard gates (F21) in the TD-003 and terminal renderer spikes, and report whether a WKWebView editor can meet them. If it cannot, the design must switch to the native text stack.
- Confirm the terminal can pass Cmd-based shortcuts and the focus-escape command through to the app before consuming keys (F15), and that Option-as-Meta is switchable.
- Tell me which Edit/Format/Find commands the editor surface supports natively (F16, F40).
- Confirm whether approval sheets for AI shell commands can appear when the AI panel is hidden (F47).

**Karthik**
- Provide the document state machine for F06 (clean, dirty, saving, save-failed, external-modified, conflict, deleted, moved) and the change-set inverse operations for F37.
- Decide where Mermaid layout offsets could live, if option 2 in F42 is chosen, and how they key off paths without markers (AC-WORK-012).
- Document symlink, case-collision, encoding, BOM and line-ending preservation behavior for F09.
- Own the ADR for sandbox/distribution (F39) together with Arul.

**Iniya**
- Add Tamil and Indic-script fixtures and Tamil99/transliteration IME scenarios (F28), undo-history scenarios (F37), and the focus-trap scripts for terminal and canvas (F15, F27).
- Map the testable interpretations in F27 to AC IDs without editing the AC text; flag any you consider a weakening so it can go to the human.
- Prepare large-file and large-diagram fixtures so I can set thresholds (F08).

**Vignesh and Yazhini**
- Independent review of this audit's classification of F39, F42 (security/privacy and data integrity risk) and of the proposed AI shell approval contract (F47); challenge anything I marked TR that you think crosses the human-approval boundary.

**Arul**
- Relay the human decisions in section 9; sequence UX-17, UX-02, UX-20, UX-22 as the first authoring wave; schedule one consolidated Mac-runner request for section 8 manual checks after the M0 shell prototype exists.

## Appendix A — Proposed menu skeleton and shortcut candidates (for UX-20; unverified against the macOS SDK)

Standard shortcuts below are conventional; "Proposed" ones need validation for system conflicts before approval.

| Menu | Items |
|---|---|
| IYAL | About IYAL, Settings... (Cmd+,), Services, Hide IYAL (Cmd+H), Hide Others, Show All, Quit IYAL (Cmd+Q) |
| File | New Document (Cmd+N), New Folder (Cmd+Shift+N), Open Workspace... (Cmd+O), Open Recent, Close Tab or Window (Cmd+W), Save (Cmd+S), Revert To, Rename, Move To, Reveal in Finder, Export As (PDF/DOCX later), Print (Cmd+P) |
| Edit | Undo/Redo (Cmd+Z / Cmd+Shift+Z), Cut/Copy/Paste, Paste and Match Style, Delete, Select All, Find submenu (Find Cmd+F, Find Next Cmd+G, Find Previous Cmd+Shift+G, Use Selection for Find Cmd+E), Spelling and Grammar, Substitutions, Transformations, Speech, Start Dictation, Emoji and Symbols |
| Insert | Heading, Link (Cmd+K), Image, Table, Code Block, Quote, Divider, Diagram (Flowchart), Image (SVG) |
| Format | Bold/Italic/Strikethrough (Cmd+B / Cmd+I / proposed Cmd+Shift+X), Heading levels, Lists, Code Style, Clear Formatting |
| Diagram | Add Node, Connect To..., Edit Label, Shape, Direction, Fit to Window (Cmd+0 proposed), Show Diagram Outline |
| AI | Ask Assistant (proposed), Stop (Cmd+.), Accept All, Reject All, Review Changes (proposed), Scope submenu, Provider Settings... |
| View | Show/Hide Sidebar (Ctrl+Cmd+S, system convention), Show/Hide Inspector (proposed), Show/Hide AI Assistant (proposed), Show/Hide Terminal (proposed), Focus Mode (proposed), Move Focus to Next/Previous Region, Focus Sidebar/Editor/Inspector/AI/Terminal, Make Text Bigger/Smaller (Cmd++ / Cmd+-), Command Palette (proposed Cmd+Shift+P), Customize Toolbar, Enter Full Screen (Ctrl+Cmd+F) |
| Terminal | New Terminal Session, Open Terminal Here, New Session from Profile, Rename Session, Close Session, Detach/Reattach, Clear (Cmd+K only if the shortcut map assigns Cmd+K to the terminal while it is focused; otherwise unassigned), Find in Scrollback, Terminate Session |
| Window | Minimize, Zoom, Move to Tab/Merge All, Bring All to Front, document list, Show Previous/Next Tab (Ctrl+Tab, Cmd+Shift+[ / ]) |
| Help | Search, IYAL Help, Keyboard Shortcuts, Accessibility |

Rules: no menu item is hidden when unavailable (disable and, where useful, explain in the tooltip); no menu shortcut uses Ctrl+letter alone (reserved by terminal and Emacs text editing); no shortcut requires the function row; every command available in the palette appears here.

## Appendix B — Items verified as already consistent (no finding)

- Native-first doctrine and custom-component justification requirement (UX spec 2, DESIGN_SYSTEM 6) match HIG.
- SF Symbols, system colors and semantic materials guidance match HIG.
- "AI never silently overwrites", reviewable and reversible changes, selective accept, remote disclosure and local-no-silent-fallback are all consistent with the approved invariants.
- Terminal separateness from the AI assistant, no hidden execution, no default recording and credential isolation are consistent across PRD, UX-19 and AC-TERM.
