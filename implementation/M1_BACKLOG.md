# IYAL M1 Backlog

**Task:** M0-20 (Kaviya)
**Written:** 2026-12-19, on top of `release/2026-12-19`
**Status:** PROPOSED. This file adds no scope and changes no acceptance criterion. Every task traces to a requirement ID, an acceptance ID, a decision or a follow-up that is already written down. Where something is not sure, it says "to confirm".
**M1 goal (M1-GO-001, `project/PRODUCT_PLAN.md`):** open a folder, create, edit, save and reopen ordinary Markdown. The folder stays clean. No data is lost.
**Related files:** `project/PRODUCT_PLAN.md` (whole product), `project/PLAN_5_DAYS_2026-12-14.md` (last week), `project/TEAM_BOARD.md` (follow-ups per PR), `implementation/IMPLEMENTATION_BACKLOG.md` (old epics E1 to E3).

## 1. Rules for every task here

- One task = one thread = one branch `m0/<short-name>` = one PR. Under about 400 changed lines.
- Low risk (**L**): UI text, docs, UX contracts. One reviewer, one round. Risky (**R**): file save, workspace, terminal, AI, security, workflows, gate. Vignesh and Yazhini, at most two rounds.
- At most 3 threads at once. Two tasks that touch the same hot file do not run at the same time (section 3).
- Developers do not approve their own work. Iniya does not change acceptance criteria.
- Models: Opus for code threads, Sonnet for docs and review threads.
- A task is DONE only with CI evidence on the exact head commit (`quality-gate`, `macos-build-and-test`, `gate-parity`, `review-gate` on PRs to `release/**`).

## 2. Where M1 stands today

**Shipped (on `main` or on the daily branches):**

| Done | Task | Covers |
|---|---|---|
| SHIP-01 | Open Folder, list Markdown files, edit, save, quit guard | AC-WORK-002, 003, AC-DOC-006 (plain text) |
| SHIP-04 | Folder tree off the main thread | FR-WS-002, AC-WORK-002 |
| SHIP-05 | Save / Don't Save / Cancel, "Edited" mark | FR-WS-005 (part), AC-DOC-006 |
| SHIP-06 | Safe save: bytes, tags, attributes, permissions kept | FR-EXP-001, AC-DOC-006, AC-WORK-013 |
| SHIP-07 | Reopen last folder, Open Recent | FR-WS-006-AC-001, AC-WORK-010 (part) |
| SHIP-08 | Live folder updates (FSEvents, read only) | FR-WS-002, AC-WORK-006 (part) |
| SHIP-09 | Sidebar right-click menu | UXC-SHELL-01-S23 |
| SHIP-10 | "Changed on disk" notice and Reload | AC-WORK-006 |
| M0-15 / M0-18 / M0-19 | Markdown profile, fixtures, isolation check (part 1) | FR-EXP-002, AC-DOC-007, 008, AC-WORK-008, 009, 013, 014 |
| Decisions | SYMLINK-001, DR-K4-001, READONLY-SAVE-001, EXTCHG-DIRTY-001, MD-PROFILE-001, D-17, EDITOR-SPIKE-001 | |

**In flight:** PR #48 (SHIP-10-F3, F4; Vignesh found a blocker B1, the fix goes on the same branch) and PR #34 (M0-11i sandbox spike).

**Not started and blocking the rest of M1:** M0-11b editor spike (`Spikes/SPK-ED/**` does not exist yet), Markdown parser integration (DR-K8-PARSER-003 conditions 1 to 5), NILA-02 file-operations UX.

## 3. Hot files and lanes

Only one open PR may change a hot file. The thread that needs it second waits for the merge, then merges the release branch into its branch (no force-push).

| Hot file | Used by |
|---|---|
| `Apps/macOS/IYAL/WorkspaceModel.swift` | save, change-on-disk, close guard, file operations |
| `Apps/macOS/IYAL/WorkspaceFiles.swift` | safe save, listing, file operations |
| `Apps/macOS/IYAL/WorkspaceView.swift`, `SidebarView.swift`, `IYALApp.swift` | UI, menus |
| `.github/workflows/quality.yml`, `release.yml` | CI tasks |
| `spec/tests.toml` | every task that adds test names (small merge conflicts; the later PR merges the base first) |
| `tooling/spec/**`, `Tests/Gate/**` | gate (needs the `gate-parity` job) |

**Hot-file order (one owner at a time).** The tasks that touch `WorkspaceModel.swift`, `WorkspaceFiles.swift`, `SidebarView.swift`, `WorkspaceView.swift` or `IYALApp.swift` run in this order. The next one starts only after the one before it has merged. The "Depends on" column of each task repeats its place in this chain.

1. M1-01 (PR #48) → 2. SHIP-11(a) (`WorkspaceFiles.swift` only) → 3. M1-06 → 4. SHIP-11(b) → 5. M1-07 → 6. M1-08 → 7. M1-09 → 8. M1-10 → 9. M1-11 → 10. SHIP-12 → 11. M1-13 → 12. M1-19 (read hook) → 13. M1-21 → 14. M1-22 → 15. M1-24a.

Exceptions: SHIP-11(a) and M1-06 touch different files, so they may run side by side. Engine-only work (M1-17, M1-18, M1-20) and UX or test-only work do not use the chain. The Xcode project file has one owner at a time too: M1-17 owns it for M1-16 F2 and for the engine package settings.

Lanes that do not overlap: **UI** (Aravind), **Core / workspace** (Karthik), **CI / workflows** (Aravind), **Engine** (new folders for the Markdown engine, Karthik), **Docs / UX / tests** (Kaviya, Nila, Iniya).

## 4. Task list, in order

IDs: `M1-xx` are new. Existing IDs (`SHIP-nn-Fn`) keep their name. "Files" lists what the task may touch; anything else needs a new task or Arul's OK.

### Wave 1: this week (start now, no overlap)

| ID | Task | Owner; review | Req / AC IDs | Files it may touch | Depends on | Risk |
|---|---|---|---|---|---|---|
| M1-01 | Finish PR #48: fix B1 (read the disk bytes before copying metadata, so the "could not read" message shows), then merge | Karthik; Vignesh round 2, Yazhini | AC-WORK-006, AC-DOC-006, EXTCHG-DIRTY-001; SHIP-10-F3, F4 | `WorkspaceFiles.swift`, `WorkspaceModel.swift` (save hook only), `WorkspaceFilesTests.swift`, `ExternalChangeTests.swift`, `spec/tests.toml` | none (running) | R |
| M1-02 | **NILA-02 file-operations UX contract**: New Markdown file, New Folder, Rename, Move, Delete (to Trash, with confirm), names that clash, errors, focus, VoiceOver. Also says whether "create a workspace" (AC-WORK-001) is a New Folder step in the open panel. | Nila; Iniya (testability) | FR-WS-003, AC-WORK-007, AC-WORK-001; UXC-SHELL-01 (sidebar, menus) | new `ux/contracts/UXC-FILEOPS-01-*.md` only (no Swift) | none | L |
| M1-03 | Re-run of failed jobs works: artifact names must not contain `run_attempt` (RELEASE-01-F1 = SHIP-10-F8). Also RELEASE-01-F2 (allow-list for the publish steps) if it fits in 400 lines; else a second task. | Aravind; Yazhini (workflow) | REL-GATE-001 (support), RELEASE-001..003 | `.github/workflows/quality.yml`, `release.yml`, `Tests/Gate/**` only if the gate needs a new case | none | R |
| M1-04 | M0-11b editor spike, one day: native TextKit 2 only (EDITOR-SPIKE-001). Short note on byte-exact source, typing speed, Tamil input, undo owner. Names an ADR draft or a hold point (LEAD-001). | Aravind; Vignesh | TD-003, SPK-ED-01..03, D10-RES; FR-DOC-002, AC-DOC-005, 009 | `Spikes/SPK-ED/**` (and a non-required workflow only if needed; then Yazhini) | M0-18 (done); the owner's editor question is answered (EDITOR-SPIKE-001) | L |
| M1-05 | Merge PR #34 (M0-11i sandbox spike): finish Yazhini's review and the CI, then merge or close with a note | Aravind; Yazhini | TD-015, SPK-SBX-01, D-06, D-07b | `Spikes/SPK-SBX/**` | none (running) | R |

Rule: do not run more than three of M1-01..M1-05 as threads at once. Order of preference: M1-01, M1-02, M1-04. Then M1-03 and M1-05 as slots free.

### Wave 2: next visible features (after Wave 1)

| ID | Task | Owner; review | Req / AC IDs | Files it may touch | Depends on | Risk |
|---|---|---|---|---|---|---|
| **SHIP-11** | **New Markdown file** (File > New, sidebar menu). Two PRs: (a) core create in a safe way (refuses to overwrite, name clash, symlink rule SYMLINK-001); (b) UI and menu. | (a) Karthik; Vignesh, Yazhini. (b) Aravind; Vignesh | FR-WS-003, AC-WORK-007, AC-WORK-008, 009 (nothing extra in the folder) | (a) `WorkspaceFiles.swift`, `WorkspaceFilesTests.swift`. (b) `WorkspaceModel.swift`, `SidebarView.swift`, `IYALApp.swift` | **M1-02 merged**, M1-01 merged. (a) is chain step 2. (b) is chain step 4: after (a) and M1-06 merged | R (a), L (b) |
| M1-06 | Unreadable file has a way out in the UI (PR #48 follow-up, Vignesh N2): show why and how to fix (for example permissions), and let the user close the file or keep the buffer. | Aravind; Vignesh | AC-WORK-006, DR-K4-001 | `WorkspaceModel.swift`, `ExternalChangeBanner.swift`, `ExternalChangeTests.swift` | M1-01 merged (chain step 3) | L |
| M1-07 | The "deleted" banner does not wait for the watcher: when a save or a check finds the file missing, the banner shows at once (follow-up found in PR #48). Includes SHIP-10-F2: 500 ms retry for a short "missing" state. | Aravind; Vignesh, Yazhini | AC-WORK-006, UXC-SHELL-01-X05 | `WorkspaceModel.swift`, `ExternalChangeBanner.swift`, `WorkspaceWatcher.swift` (read only use), tests | M1-01 merged; chain step 5: after M1-06 and SHIP-11(b) | R |
| M1-08 | SHIP-10 hardening bundle: F1 keep the older restore point on a second reload; F5 size limit on the disk check read; F7 fresh read on Reload; F6 more tests (deleted + Close + Save, quit-save refused, Keep Mine after non-UTF-8). | Karthik; Vignesh, Yazhini | AC-WORK-006, AC-DOC-006, EXTCHG-DIRTY-001 | `WorkspaceFiles.swift`, `WorkspaceModel.swift`, tests | chain step 6: M1-07 merged | R |
| M1-09 | Close guard and quit: SHIP-05-F2 re-attach the close-guard delegate; F3 quit is not stuck when no sheet shows; PR #6 item 6 one model per window. | Aravind; Vignesh, Yazhini | FR-WS-005, AC-DOC-006, C18-QUIT-001..003 | `IYALApp.swift`, `WorkspaceView.swift`, `WorkspaceModel.swift`, `WorkspaceModelTests.swift` | chain step 7: M1-08 merged | R |
| M1-10 | Watcher hardening: SHIP-08-F1 one listing at a time, then one more if events arrived; F3 a quiet note or a Refresh item when watching fails; test seam for stream start failure. | Karthik; Vignesh, Yazhini | FR-WS-002, AC-WORK-006 | `WorkspaceWatcher.swift`, `WorkspaceWatcherTests.swift`, `WorkspaceModel.swift` (small) | chain step 8: M1-09 merged | R |
| M1-11 | Sidebar polish: SHIP-09-F1 Menu key / Shift+F10; F2 row lookup with multi-select; F3 menu-bar Reveal / Copy Path items; plus the Tab key between the sidebar and the editor (UXC-FILEOPS-01 section 15 says it is "chosen in M1-11"; Iniya follow-up 8). | Aravind; Vignesh | UXC-SHELL-01-S23, S-keyboard rows; UXC-FILEOPS-01 section 15 (Tab key) | `SidebarView.swift`, `IYALApp.swift`, `SidebarContextMenuTests.swift` | chain step 9: SHIP-11(b), M1-07, M1-08, M1-09, M1-10 merged (shares `SidebarView.swift` and `IYALApp.swift`) | L |
| M1-12 | Nila checks the shell against UXC-SHELL-01 (PR #6 item 14) and writes a short list of gaps as tasks. | Nila; Iniya | UXC-SHELL-01, FR-WS-001, 002 | `ux/contracts/` note only | none | L |

### Wave 3: file operations and documents

| ID | Task | Owner; review | Req / AC IDs | Files | Depends on | Risk |
|---|---|---|---|---|---|---|
| SHIP-12 | Rename, move, delete to Trash with confirm, undo where macOS allows (core, then UI as in SHIP-11) | Karthik, then Aravind; Vignesh, Yazhini | FR-WS-003, AC-WORK-007, AC-WORK-009 | `WorkspaceFiles.swift`, `SidebarView.swift`, tests | chain step 10: SHIP-11 and M1-11 merged | R |
| M1-13 | Multiple documents open (tabs or the equivalent; UX decides). First a short UX note by Nila (whether tabs, or one window per document). Then the build. | Nila, then Aravind; Vignesh | FR-WS-004, AC-WORK-016, PR #6 item 6 | UX note; then `WorkspaceModel.swift`, `WorkspaceView.swift` | chain step 11: SHIP-12 merged (needs the M1-09 close-guard work too) | R |
| M1-14 | Offline check: an explicit test that core operations make no network call (PR #6 item 8, AC-WORK-004). | Iniya; Yazhini | AC-WORK-004 | new test file in `Apps/macOS/IYALTests/`, `spec/tests.toml` | none | R |
| M1-15 | Isolation harness part 2: M0-19-F1 allow-list content check; F2 file made and removed during the run; F3 writes outside the folder; F4 D-17 root-only entries; AC-WORK-012 relocation / clone and AC-WORK-015 app lifecycle (to confirm what part 1 already covers). | Karthik (code), Iniya (tests); Yazhini | AC-WORK-008..015, D-17 | `WorkspaceIsolationTests.swift`, `WorkspaceIsolationAllowList.swift` | none | R |
| M1-16 | Fixture follow-ups: M0-18-F1 save-through-outside-link case. (F2, removing the unused Spec exclusion, is done in M1-17.) | Iniya; Vignesh | AC-DOC-007, 008, SYMLINK-001 | `Tests/Fixtures/**` (not the Xcode project file) | none for F1. **F2 moves into M1-17** (both edit the Xcode project file) | L |

### Wave 4: Markdown engine and editor (the larger M1 block)

These tasks follow the accepted ADR-007 (with conditions C1 to C9) and DR-K8-PARSER-003 (parser conditions 1 to 5 in `Spikes/SPK-MD/PARSER-AUDIT.md`). Final folder names come from `implementation/REPOSITORY_STRUCTURE.md`; Karthik confirms them on the task card.

| ID | Task | Owner; review | Req / AC IDs | Files | Depends on | Risk |
|---|---|---|---|---|---|---|
| M1-17 | Bring the parser into the product: cmark-gfm shim and PositionMapper from `Spikes/SPK-MD`, one-cmark check on the final binary (condition 2), provenance check (5), CODEOWNERS for `tools/` and `Sources/CCmarkGFM/` (needs owner review on PRs to main). Dependency already approved (DR-K8). | Karthik; Vignesh, Yazhini | FR-DOC-003, 004, FR-EXP-002, E3-03 | new engine package folder, `Apps/macOS/IYAL.xcodeproj` settings (gate: XC findings need approval), `.github/CODEOWNERS`; `quality.yml` only if the build needs it (if so, M1-03 is merged first) | none (M0-18 done); M1-03 helps CI. Owns the Xcode project file, and also does M0-18-F2 (unused Spec exclusion); M1-32 (XC-RPATH-001, gate allows bare @rpath) | R |
| M1-18 | Parser safety: long fuzz campaign, 30 min or more per target, then nightly (condition 1); runtime rules: serial executor, never on the main actor, newest wins, watchdog (condition 3); memory monitoring (condition 4). | Karthik; Yazhini | FR-DOC-003, 004, AC-NFR-004 | engine package tests, a non-required nightly workflow | M1-17 | R |
| M1-19 | Source-aware document model: no-op open and save keeps every byte (BOM, CRLF, unknown constructs, non-UTF-8 read only). | Karthik; Vignesh, Yazhini | FR-DOC-003, 004, FR-EXP-001, AC-DOC-007, AC-IO-003 | engine package, `WorkspaceFiles.swift` (read hook) | chain step 12 for the read hook (SHIP-12 / M1-13 merged); engine part after M1-17 | R |
| M1-20 | **DONE in PR (branch `m0/typed-edits-undo`):** typed edit operations with preconditions; undo history owned by DocumentEngine (ADR-007, LEAD-002); localized edits. | Karthik; Vignesh, Yazhini | FR-DOC-002, AC-DOC-005, AC-DOC-008 | engine package | M1-19 | R |
| M1-21 | Editor surface ADR (from M1-04) and basic editor: typing, selection, keyboard, undo/redo, Tamil input; shows plain source first, styled rendering in M2 unless the spike says otherwise (to confirm). Owner accepted TextKit 2 (EDITOR-TK2-001); automatic text changes ON (TEXTSUBST-001; the editor ships with them OFF until guard M1-33 merges). | Aravind; Vignesh | FR-DOC-001 (M1 part), FR-DOC-002, AC-DOC-005, AC-DOC-009 | new editor UI files, `WorkspaceView.swift` | M1-04, M1-20. Chain step 13: M1-19 (read hook) merged | R |
| M1-22 | Save and reopen through the engine; reopen gives the same bytes (replaces the plain-text path of SHIP-01). | Karthik; Vignesh, Yazhini | AC-DOC-006, AC-WORK-013, FR-EXP-001 | `WorkspaceFiles.swift`, `WorkspaceModel.swift` | chain step 14: M1-19, M1-21 merged | R |
| M1-23 | Relative asset references stay as written when a file is opened and saved (AC-WORK-005; to confirm if it needs a separate task or is covered by M1-19). | Karthik; Iniya | AC-WORK-005, FR-EXP-002 | engine tests, fixtures | M1-19 | L |
| M1-24a | Autosave engine and model (AUTOSAVE-001, AC-DOC010-001): the timer and flush rules of UXC-AUTOSAVE-01 T01 to T07 (2 s pause, 10 s longest wait, flush before losing actions, marked text waits, undo untouched, no write if text unchanged); every autosave goes through the existing safe-save path and `saveTicket` / `confirmSaved`; blocked states B01 to B05 (read-only, changed on disk, deleted, link outside workspace, save failed with retry at 10 s then every 30 s); the on/off switch kept in app preferences, never in the workspace. No recovery store: nothing new is written outside the user's file. Tests: clock injected; fault injection on the autosave path for AC-NFR-004 (interrupt before, during and after the swap: the file is the old or the new bytes, never a mix); a test that the worst case loss is 10 s plus one save. | Karthik; Vignesh, Yazhini | FR-WS-005, AC-DOC-010, AC-NFR-004, AC-WORK-006, SHIP-05-F4 | `Apps/macOS/IYAL/WorkspaceModel.swift`, new `Apps/macOS/IYAL/AutosaveScheduler.swift`, `Apps/macOS/IYAL/WorkspaceFiles.swift` (save call only), `Apps/macOS/IYALTests/AutosaveSchedulerTests.swift`, `Apps/macOS/IYALTests/WorkspaceModelTests.swift` | AUTOSAVE-001, AC-DOC010-001 done; M1-30 merged; M1-31 note done; M1-33 merged; M1-22 merged | R |
| M1-24b | Autosave window and Settings (UXC-AUTOSAVE-01 E, L, B, O): `— Edited` in the title with no dot when autosave is on; banners for the blocked and failed states with Try Again; Save / Don't Save / Cancel sheet only when a flush fails (extra line `Autosave could not save this document.`); one banner at a time (B07); Settings checkbox `Save changes automatically`; Cmd+S as a flush; no change to cursor, selection or scroll. Uses the model from M1-24a. | Aravind; Vignesh | FR-WS-005, AC-DOC-006, AC-DOC-010, AC-WORK-006 | `Apps/macOS/IYAL/WorkspaceView.swift`, `Apps/macOS/IYAL/ExternalChangeBanner.swift` (reuse), new `Apps/macOS/IYAL/AutosaveBanner.swift`, new Settings view in `Apps/macOS/IYAL/IYALApp.swift`, `Apps/macOS/IYALUITests/` | M1-24a merged; M1-36 | R |
| M1-24c | Autosave acceptance tests: Iniya writes the tests for AC-DOC-010 (kill the app after the pause, after typing, during a save; the file is valid and holds edits up to the last autosave; no recovery screen appears) and the UI tests for UXC-AUTOSAVE-01 (fixtures FX-WS-06). She does not change AC-DOC-010. | Iniya; Vignesh | AC-DOC-010, AC-NFR-004, AC-DOC-006 | `Tests/`, `Apps/macOS/IYALUITests/` | M1-24a, M1-24b | R |

### Wave 5: tests, release hygiene and exit

| ID | Task | Owner; review | Req / AC IDs | Files | Depends on | Risk |
|---|---|---|---|---|---|---|
| M1-25 | UI tests for the unsaved-edits sheet, the Edited dot and focus (SHIP-05-F1); Mac UI check that folder expansion survives a live update (SHIP-08-F4). | Iniya; Vignesh | AC-DOC-006, AC-WORK-006, FR-WS-002 | `Apps/macOS/IYALUITests/**`, `spec/tests.toml` | M1-09 | L |
| M1-26 | Docs: RELEASE-DOC-01 make `execution/RELEASE_AND_DAILY_BRANCH.md` match RELEASE-003; M0-15-F1 tilde fence sentence; F2 D-16(b) pointer; M0-22 sweep of stale names and `CLOUD_SESSION_START.md` (public repo wording). | Kaviya; Vignesh | RELEASE-003, FR-EXP-002 | docs only | none | L |
| M1-27 | CI follow-ups: REVIEW-GATE-01-F1 watch the first real run; F2 (optional) check who added the label; RELEASE-01-F3 watch the first real release run; CI-SEL-01 selector negative test; Yazhini W2 (anchor the parity grep), W3 (watch job time). | Aravind; Yazhini | REL-GATE-001, ENG-GHA | workflows, `Tests/Gate/**` | M1-03 | R |
| M1-28 | Gate follow-ups, one at a time: GATE-SPEED-002-F1 (CPU-time timing tests), SHIP-03-F1..F3, Unicode space at value start, signed-artifact entitlements check (needs owner policy later). | Karthik; Vignesh, Yazhini | ENG-BOOT, ENG-GHA | `tooling/spec/**`, `Tests/Gate/**` (needs `gate-parity` green) | none | R |
| M1-30 | Autosave UX (AUTOSAVE-001): Nila writes the contract for autosave into the file: pause length, what the "Edited" mark and a "Saved" state mean, what the Save / Don't Save / Cancel sheet and Command-S now do, how it works with the external-change banner and with a read-only file. Any native UX departure goes to the owner. OPEN with the owner (Yazhini finding 1): state how AC-DOC-010 ("offers recovery of unsaved work") is met when there is no recovery copy, or ask the owner to approve a wording change (the AC is not changed here); give the pause length as the most text that can be lost. No code. | Nila; Kaviya checks IDs | FR-WS-005, AC-DOC-006, AC-DOC-010, AC-WORK-006 | `ux/contracts/UXC-EDIT-01-UNSAVED-EDITS.md` or a new `ux/contracts/UXC-AUTOSAVE-01-*.md` | AUTOSAVE-001 | L |
| M1-31 | Autosave safety review of the plan before M1-24a starts: autosave must use safe save, never write over a file that changed on disk, never write a half-edited marked-text state, and keep undo. Also: never autosave a read-only file, a link target outside the workspace, or a file changed on disk (EXTCHG-DIRTY-001 wins, no silent overwrite); never while marked text (Tamil/IME) is uncommitted; never a new empty file the user has not named; fault-injection test for AC-NFR-004 on the autosave path; a fast way to turn autosave off. Also check the new AC-DOC-010 wording (decision AC-DOC010-001): the worst case loss is 10 s plus one save, and no recovery copy exists anywhere. Short note only. | Yazhini; Vignesh | FR-WS-005, AC-DOC-010, AC-NFR-004 | note `implementation/audit/M1-31-AUTOSAVE-SAFETY.md` | M1-30 merged | R |
| M1-32 | Gate: allow exactly bare `@rpath` for DYLIB_INSTALL_NAME_BASE (XC-RPATH-001), with negative tests for every other bare token. Gate-parity must be green. | Karthik; Vignesh, Yazhini | ENG-GHA, GATE-OD-001 | `tooling/spec/**`, `Tests/Gate/**` | XC-RPATH-001 on `main` | R |
| M1-33 | Automatic text changes guard (TEXTSUBST-001): where smart quotes, dashes and replacement stay off so Markdown does not break (code fences, inline code, link and image syntax, front matter, Mermaid); how the user turns them on or off. Nila writes the rule; Aravind builds it with the editor. Until M1-33 merges, the editor ships with automatic text changes OFF, and M1-33 is a dependency of M1-24. Add a test that open and save with no edit keeps every byte with these ON (AC-DOC-007). Native UX departures go to the owner. | Nila, then Aravind; Vignesh | FR-DOC-001, FR-DOC-002, AC-DOC-006, AC-DOC-007, AC-DOC-009 | UX note; editor UI files | M1-21 | R |
| M1-34 | Refuse hidden direction-control characters in names (NAME-BIDI-001; SHIP-11b-F2): add to the name rules in the core and the field message. Private test strings go to iyal-security. | Karthik; Yazhini | AC-WORK-007, UXC-FILEOPS-01-NR06 | `WorkspaceFiles.swift` (name rules), unit tests | chain step for `WorkspaceFiles.swift` | R |
| M1-35 | Sandbox OFF for the direct-download build (SBX-OFF-001): plan and change the entitlements and Xcode settings with new owner approvals (spec/approvals.toml, XC-EXC-001); security and privacy review of what the app can reach; rule to touch only folders the user opens; decide ENT-BOOKMARK-001 fate; update ADR-005 status. Also: terminal and AI file access stay limited to the opened workspace; Hardened Runtime and notarization in place before any build leaves CI; do not block a sandboxed build path if wanted later. Note: this is a security default change, so the owner also approves the PR. | Aravind, Karthik; Yazhini, Vignesh | D-06, ADR-005, SEC family, AC-WORK-008, AC-WORK-009 | entitlements, `project.pbxproj`, `spec/approvals.toml`, docs | SBX-OFF-001 on `main` | R |
| M1-36 | Autosave contract fixes from the PR 117 review (Vignesh follow-ups 2 to 6), one small docs change, no new rules beyond these: (2) T03: on close or quit, if marked text is still open, the editor commits it first, then flushes; (3) B01 and B05: a file that turns read-only while open shows the read-only banner (B07 order) and retries stop; (4) B04: name the exact refusal text or the UXC-EDIT-01 item that has it; (5) section 10 lists E02, T02 and L03 as UNIT; (6) E04: when an undo reaches the disk text while a save runs, the save result is on disk, the mark is set again against it, and one more autosave follows. Follow-up 1 is done in AC-DOC-010 (10 s plus one save). | Nila; Kaviya checks IDs | FR-WS-005, AC-DOC-010 | `ux/contracts/UXC-AUTOSAVE-01-AUTOSAVE.md` | M1-30 merged | L |
| M1-29 | M1 exit: Iniya runs every M1 acceptance criterion against the exact commit and writes the evidence table; Vignesh and Yazhini do the exit review; Arul sends the owner go / no-go (M0-12, M0-13, M0-21 in the old plan). | Iniya, then Vignesh, Yazhini; Arul | all M1 AC (section 5) | `implementation/audit/M1-EXIT-*.md` | all of Waves 1 to 5 | R |

## 5. M1 acceptance coverage

Status is taken from the board and the PRs. Iniya confirms each line in M1-29. "Part" means some of it is shipped.

| Acceptance ID | Title | Status | Task |
|---|---|---|---|
| AC-WORK-001 | Create workspace | TODO (to confirm if Open Folder is enough) | M1-02, SHIP-11 |
| AC-WORK-002, 003 | Open existing workspace; native folder selection | Done | SHIP-01, SHIP-04 |
| AC-WORK-004 | Offline core operation | Part | M1-14 |
| AC-WORK-005 | Relative asset references | TODO | M1-23 |
| AC-WORK-006 | External modification detection | Done, follow-ups open | M1-01, 06, 07, 08, 10 |
| AC-WORK-007 | Safe file operations | TODO | M1-02, SHIP-11, SHIP-12 |
| AC-WORK-008, 009, 013, 014 | Isolation (part 1) | Part | M1-15 |
| AC-WORK-010 | External storage for app state | Part (bookmarks) | M1-15, M1-24a |
| AC-WORK-011, 012, 015 | Rebuildable state; relocation and clone; lifecycle | TODO (to confirm) | M1-15 |
| AC-WORK-016 | Multiple documents open | TODO | M1-13 |
| AC-DOC-005 | Undo and redo | TODO | M1-20, M1-21 |
| AC-DOC-006 | Save and reopen | Part (plain text) | M1-22 |
| AC-DOC-007, 008 | Unsupported syntax kept; localized edits | Part (M1-19 no-op bytes tests; edits are M1-20) | M1-19, M1-20 |
| AC-DOC-009 | Keyboard editing | TODO | M1-21 |
| AC-DOC-010, AC-NFR-004 | Autosave into the file and crash safety (wording changed by AC-DOC010-001) | TODO | M1-24a, M1-24b, M1-24c |
| AC-IO-003 | No proprietary syntax | TODO | M1-19 |
| AC-DIAG-004 | GitHub compatibility | Listed for M1 in the plan; to confirm (diagram part is M3) | M1-17 profile check |
| FR-WS-006-AC-001 | Reopen last folder | Done | SHIP-07 |
| AC-DOC-001..004 | WYSIWYG, formatting, tables, images | Shared with M2, not in this list | M2 |

## 6. Open follow-ups, one place

The PR number or board section holds the full text. "→" shows the task that takes it.

- **SHIP-05:** F1 → M1-25; F2, F3 → M1-09; F4 → M1-24a (owner Q1).
- **SHIP-06 / PR #22, SHIP-07 / PR #28:** review comments on those PRs; Kaviya lists any not yet closed on the first task card of the lane (Karthik) → M1-08, M1-15 (to confirm).
- **SHIP-08:** F1, F3 and the seam → M1-10; F2 → M1-06, M1-07; F4 → M1-25.
- **SHIP-09:** F1..F3 → M1-11.
- **SHIP-10:** F1, F5, F6, F7 → M1-08; F2 → M1-07; F3, F4 → M1-01 (PR #48); F8 (= RELEASE-01-F1) → M1-03. **New from PR #48:** F9 an unreadable file has no way out in the UI → M1-06; F10 the "deleted" banner waits for the watcher → M1-07.
- **RELEASE-01:** F1 → M1-03; F2 → M1-03 or M1-27; F3 → M1-27. **REVIEW-GATE-01:** F1, F2 → M1-27.
- **PR #6 items:** 1, 6, 9, 12 done in SHIP-05 (6 also in M1-09, M1-13); 2, 3, 10, 11 done in SHIP-06; 4 done in SHIP-07; 5, 7 done in SHIP-04; 8 → M1-14; 13 done in SHIP-08 and SHIP-10; 14 → M1-12.
- **M0-15-F1, F2 → M1-26. M0-18-F1 → M1-16; M0-18-F2 → M1-17. M0-19-F1..F4 → M1-15.**
- **CI-RUNNER-01 / CI-SEL-01 / GATE-SPEED-002 / SHIP-03:** → M1-27, M1-28.

## 7. Questions for the owner (answered 2026-12-19)

1. **Autosave and crash recovery (M1-24).** Owner chose (B): autosave straight into the file after a short pause (AUTOSAVE-001). The team had recommended (A) a recovery copy in app storage. Follow-ups M1-30, M1-31.
2. **Bare `@rpath` in DYLIB_INSTALL_NAME_BASE (gate S-XC-001).** Owner chose (A): allow exactly `@rpath` there only (XC-RPATH-001). Task M1-32; M1-17 depends on it.
3. **Editor surface (M1-04 / TD-003).** Owner accepted the TextKit 2 ADR (EDITOR-TK2-001). Its condition 2 is replaced by TEXTSUBST-001.
4. **Other answers of the same day:** TEXTSUBST-001, FILEOPS-WS-001, FILEOPS-CLASH-001, FILEOPS-LINKS-001, FILEOPS-MOVETO-001, FILEOPS-DELETE-001, NAME-BIDI-001, SBX-OFF-001 (see `project/DECISION_LOG.md`).

No open owner question in this file now.

## 8. Not in M1

M2 visual formatting, outline, tables and images (AC-DOC-001..004); Mermaid, SVG, AI, terminal, Git, search and export; release signing. Product scope is unchanged.

## 9. How this file is kept

Kaviya updates the status column after each merged PR, in the same small PR as the board update. New findings become new rows, never silent changes. If a requirement or acceptance wording must change, Kaviya raises it as an owner question and does not edit the catalogue.
