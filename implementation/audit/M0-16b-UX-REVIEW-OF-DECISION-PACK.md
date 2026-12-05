# M0-16b — UX Review of the Human Decision Pack

**Reviewer:** Nila (UX Designer)
**Date:** 2026-12-06
**Reviewed:** `implementation/audit/M0-16-HUMAN-DECISION-PACK.md` (D-01 to D-47), read in full
**Compared against:** my M0-02 audit (`implementation/audit/M0-02-UX-HIG-AUDIT.md`, H1 to H8, UX-F01 to F48)
**Not edited:** the pack (Kaviya owns it). All changes below are requests to Kaviya.
**Limits:** document review only; no running UI exists. System-behavior statements about NSDocument, Versions and file coordination come from my working knowledge and are marked "verify in spike" where they matter. I did not re-check the live HIG or macOS 27.

Classification keys as in M0-02: CER confirmed requirement, TR technical recommendation, PPC product change needing human approval, DD deferred decision. Severity P0/P1/P2 as in M0-02.

## 1. Verdict

- All eight of my human decisions are present, correctly sourced and recommended. Two need ordering or wording fixes (H3/D-42, H5/D-24 versus D-35), and one (H7, H8/D-21) is tiered too late given the pack's own dependency on it.
- No recommendation in the pack is a material departure from native macOS conventions, provided D-21 lands on native window tabbing plus the hybrid document model. No recommendation removes an accessibility requirement.
- I dissent from one proposal (D-13 item 4, view-only column resize) and ask for four clarifications (D-02, D-21, D-24/D-35, D-36).
- I confirm D-15 (hybrid autosave), with eight UX conditions in section 4 and one option I recommend adding for the owner (a user setting that turns file autosave off).

## 2. Fidelity of my H1 to H8

| Mine | Pack item | Tier | Options correct | Recommendation correct | Notes |
|---|---|---|---|---|---|
| H1 autosave (UX-F07) | D-15 | B | Yes (A, B, C) | Yes (C) | Faithful, including the Git-noise caveat. See section 4 for conditions. Pack adds "suspended during Git operations", which I accept (UXR-08) |
| H2 sandbox vs terminal (UX-F39) | D-06 | A | Yes, and expanded (3 options plus controls) | Yes: option 1 as working assumption, record an ADR | Correct tier. Add the UX consequence in UXR-09 |
| H3 Mermaid "movement" (UX-F42) | D-42 | D | Yes; my option 3 (explicit SVG conversion) is folded into option 1 | Yes (option 1, option 2 later) | Tier too late for the spike. See UXR-01 |
| H4 Show Source (UX-F43) | D-23 | C | Yes | Yes | Faithful. Add interaction with D-29 and D-41 (UXR-10) |
| H5 onboarding, privacy default, disclosure (UX-F44, F45) | D-24 and D-35 | C and D | Yes | Mostly | The two items disagree on what "Ask each time" means. See UXR-02 |
| H6 remove layout modes (UX-F32) | D-22 | C | Yes | Yes | Faithful |
| H7 custom tab bar (UX-F30) | D-21 | C | Partly. The options are collapsed into one conditional question | Yes (native window tabbing) | See UXR-03, UXR-04 |
| H8 custom document model (UX-F29) | D-21 | C | Same | Yes (hybrid) | Tier is too late. See UXR-03 |

Not forwarded to the human, and correctly so (within authority or technical recommendation): UX-F01 to F06, F08 to F12, F14 to F28, F31, F33 to F38, F40, F41, F46 to F48.

## 3. Findings on the pack

### UXR-01 — D-42 (Mermaid movement) is tiered after the spike that depends on it (P1, DD)
- Current: D-42 is Tier D, "needed before M3". D-43 says the first Mermaid subset is decided after the TD-007 spike. The Mermaid render and flowchart-edit spike is M0 workstream 7 and tests interactive editing.
- Problem: a spike that implements free node dragging will build the wrong affordance if option 1 is the answer.
- Suggested wording for the pack: add "For the M0 spike, assume option 1 unless you say otherwise; the spike must not implement free-drag node positioning."
- UX consequence of option 1 that the pack should state: users must not be offered a free-drag gesture that does not persist, because a drag that resets on reopen is a data-trust failure. The canvas lets users reorder, reconnect and regroup, and layout is always automatic. The "Users are told layouts are not persisted" wording in D-42 is not enough on its own; the affordance itself must not promise persistence.

### UXR-02 — D-24 and D-35 describe different consent models (P1, DD)
- Current: D-24 says the first AI use sheet offers "on-device, Ask each time (recommended), or a configured provider". D-35 (Tier D) recommends consent "per provider and workspace, persistent and revocable, re-prompting when scope widens".
- Problem: "Ask each time" means a prompt per request; D-35 means a one-time grant that persists. A human who approves D-24 now has pre-answered D-35 in a way the pack does not show.
- Suggested: reword D-24's sheet as "on-device, ask before remote use (recommended), or a configured provider" and state that the exact behavior of "ask before remote use" is D-35. Alternatively move D-35 into Tier C beside D-24. My own H5 text allowed this reading, so I accept the pack's D-35 matrix as the better statement: persistent per provider and workspace, re-prompt on provider change or scope widening, chip always visible.
- Accessibility condition (new): the first-use sheet's default button is the non-remote choice, the remote choice is never pre-focused, and VoiceOver reads provider and scope before the buttons.

### UXR-03 — D-21 (document and window model) is tiered too late (P0, DD)
- Current: D-21 is Tier C "Blocks M1". D-15 (Tier B) option C depends on the NSDocument choice, and the pack's own D-15 text says "Vignesh ties it to the NSDocument choice (D-21)". M0 workstream 4 is the SwiftUI/AppKit shell prototype, which needs a document and window model.
- Problem: the question is conditional ("You are asked only if the team ends on a custom ... model") but the team cannot end anywhere until the M0 shell spike runs.
- Suggested: add a line to D-21: "The M0 shell spike (workstream 4) evaluates the hybrid model and reports; the result is reported at M0 exit. You are asked only if the hybrid fails its criteria." Keep it Tier C for the human decision but list it among M0-exit spike outcomes in D-19(b).

### UXR-04 — D-21 blurs two different tab options, and D-13 item 1 assumes tabs (P1, DD)
- Current: D-21 says "native window tabbing (or a single-window model)". My M0-02 F30 had three options: A native window tabbing, B one window with the sidebar selecting the document and no tab bar, C custom in-window tab bar. D-13 item 1 drafts AC-WORK-016 "tabs keep state".
- Problem: B does not meet PRD "multiple documents in tabs or equivalent native-feeling model" without an interpretation. If B were chosen, AC-WORK-016 as drafted would not apply. Also "one workspace per window" (D-32) must be reconciled with A, where each tab is a window sharing the workspace.
- Suggested: D-21 should name A as the recommendation, B as an acceptable fallback requiring an interpretation of "equivalent", and C as the only option needing human approval. D-32 should state "one workspace per window; several windows may show the same workspace as native tabs".

### UXR-05 — D-13 item 4 (view-only table column resize) is a UX trap (P1, PPC dissent)
- Current: "AC-DOC-003 says 'resize columns' ... Make resize view-only (not persisted) or drop it? Recommendation: view-only (Kaviya)".
- Problem: a drag that appears to work, then resets on reopen, is the same trust failure as UXR-01. It also has no keyboard alternative, which AC-UX-001 requires, and no accessible announcement of width changes.
- Dissent: prefer one of two consistent positions, both needing the owner's approval because they interpret an acceptance criterion:
  1. Drop column resize from v1 (columns auto-fit; alignment left/center/right persists in standard GFM). Simplest, most honest.
  2. Keep resize as session-only with an explicit indication, under the same rule as D-42 option 2 (app-owned, disposable, keyed by workspace-relative path), plus a keyboard command ("Column Width...") so it is operable without a pointer.
- Recommendation: option 1 for M1/M2. Either way D-13 and D-42 should apply the same policy to "layout that does not live in the file".

### UXR-06 — D-02 baseline approval should record the UX open list (P1, TR)
- Current: D-02 asks to approve "UX spec v0.1 with its 7 screen specs" as frozen, with a known-open list.
- Problem: the 7 specs are thin and not template-conformant (UX-F05), 12 screens have no spec (UX-F01), the five layout modes are pending removal (D-22), and UX-10 has an "where feasible" wording that must be read as AC-AI-010 (UX-F46).
- Suggested: add to the open list: "UX specs for UX-02, 05, 06, 08, 11 to 18 not yet authored; existing 7 specs to be revised to template; D-22 to D-24 and D-42 pending." State that approving the baseline does not approve the missing screens' content. Also: finding IDs `UX-Fnn` and screen IDs `UX-nn` look alike; D-12(d)'s `SCR:UX-04` convention is good and should be used consistently in machine files. My M0-02 proposal to add screen IDs UX-20 to UX-27 (F02) is a documentation change and does not need approval, but Kaviya should reserve those IDs in the register (D-12(a)).

### UXR-07 — D-14 companion definitions should carry the accessibility numbers (P1, TR)
- Current: D-14 lists terms to define (window sizes, "core workflows" and similar). D-44 covers performance thresholds only.
- Suggested: include in the companion document the testable interpretations from M0-02 F22, F23 and F27: contrast ratios (4.5:1 text, 3:1 components), system text size behavior, Increase Contrast, Reduce Transparency, Differentiate Without Color, `performAccessibilityAudit()` zero unwaived issues, focus-trap script, window-size constants, and the privilege-disclosure surface for AC-TERM-009. This is the cheapest way to make AC-UX-002/003/004/006/007 testable without changing AC text. The human approves the document once under D-14(a).

### UXR-08 — D-15 hybrid: UX position (see section 4)

### UXR-09 — D-06 UX consequences to add (P1, TR)
- If option 1 (unsandboxed) holds: onboarding permission states become TCC-driven for protected folders (Documents, Desktop, Downloads, removable and network volumes) rather than picker-only; UX-01 "Folder access denied" wording and the relink flow (UX-02) need both models until the ADR lands. Terminal privilege disclosure text (AC-TERM-009) is accurate as "runs with your account's permissions". No change to HIG alignment; Developer ID distribution is a normal Mac path.
- Ask: D-06's affects line should add UX-01 and UX-02 (it lists UX-01/19). No change to recommendation.

### UXR-10 — D-23, D-29, D-41 need one consistent "can't edit this" pattern (P2, TR)
Show Source (D-23), non-UTF-8 read-only (D-29) and active SVG content (D-41) are three reasons a block or file is not editable. Use one pattern: an inline text banner naming the reason and the available action (for example "This file uses a different text encoding. Opened read-only."; "Active content is kept but not shown. Remove Active Content..."), never color alone, VoiceOver-readable, no modal. This lets all three share one component and one accessibility contract. D-29's "read-only with a clear banner" is the right M1 behavior and native-consistent.

### UXR-11 — D-36 (remote resources blocked) needs an accessible placeholder (P2, TR)
Block by default is right and has a native precedent (Mail's "Load Remote Content"). Specify: blocked image shows a placeholder with its alt text and a "Load Remote Content" control reachable by keyboard; per-document allow is visible and revocable; AI previews never load. Without this, blocked images become blank gaps with no explanation, which is also an accessibility defect.

### UXR-12 — D-31(a) "Home / recents" should stay native (P2, TR)
UX-02 is a Home screen, which has no required native counterpart. Keep File > Open Recent and the Dock menu as the primary route (native), and make Home a welcome window shown only when no workspace window is open, not a permanent surface. Pinned items (P1) must not duplicate the sidebar. No human decision needed.

### UXR-13 — D-19 and D-18 should present the accessibility gates with the editor decision (P1, TR)
- Current: D-19(b) says you will be asked to approve TD-003 (editor) after spike reports; D-18 lists "an Option B editor framework" as a dependency.
- Suggested: the TD-003 approval request must include the pass/fail result of the four hard gates in M0-02 F21 (VoiceOver read/navigate/edit; IME composition including Tamil; system text services; terminal text exposure or accessible alternative). If a candidate fails a gate, it should not be presented as an equal option. This is an evidence request, not a change of authority. Same for the terminal renderer candidate in M0-10.

### UXR-14 — D-39 AI shell approval surface (P2, TR)
Always-ask is right. The approval must be reachable when the AI panel is hidden (M0-02 F47): a document-modal sheet showing the exact command and working directory, with "Don't Run" as the default. Please add "approval is presented in a sheet attached to the active window" to the Tier D text so M5/M6 planning carries it.

### UXR-15 — D-05 UX statement (informational)
I was asked to flag native-convention effects of the minimum macOS choice, not to pick. UX position: both options are workable. A macOS 26-only baseline lets the shell use current system sidebar, toolbar and inspector treatments directly. Also supporting macOS 15 means documenting a fallback appearance for those components in the design system, and testing both. The Intel question has no UX impact. Please add this one-line statement to D-05.

## 4. D-15 (hybrid autosave): UX review

**Position: confirm option C from a UX standpoint, with the conditions below. I also recommend putting one additional variant in front of the owner (C with a user setting), because it answers Kaviya's Git-noise caveat directly.**

### 4.1 Why C is the right UX baseline
- Matches macOS document-app expectation: no "Save changes?" prompts in normal use, Cmd+Q and Cmd+W do not interrupt typing, work survives a crash, and Cmd+S remains a visible, working command.
- Keeps the recovery store outside the workspace (AC-WORK-008/010/013).
- B would be a departure from the platform convention (explicit save with prompts) and does not need a human decision on UX grounds, but it increases the data-loss risk when the journal fails.

### 4.2 Conditions (all TR unless marked)
1. **Undo.** Autosave must never reset, truncate or reorder the undo history. Cmd+Z after an autosave edits the buffer, which then autosaves again. Undo/redo unit boundaries are independent of save boundaries (extends M0-02 F37.5). Reloading from disk after an external change clears history for that document with a visible notice; "Keep My Version" keeps it.
2. **Edited indicator.** Under in-place autosave the native "Edited" indicator is shown only between a change and the next idle write, so it flickers briefly and is not enough on its own. AC-WORK-017 (visible save state) must be implemented as a text status ("Saved", "Saving...", "Edited", "Not saved: reason", "Autosave paused: Git operation") in the title or subtitle area, plus the native indicator. Never a dot or color alone. Status changes are not announced by VoiceOver unless they are failures (M0-02 F25).
3. **Cmd+S.** Keep File > Save enabled, meaning "write now". Do not make it a disabled item because autosave exists.
4. **Versions and Revert.** If the NSDocument hybrid uses autosave-in-place, the system adds File > Revert To > Browse All Versions and Duplicate. Expectation to set: Versions reverts the file, Git is the real history. Decide in the spike: keep native Versions (verify its version store causes no workspace artifact; it is system-owned outside the workspace) or disable it and keep a plain "Revert to Last Saved" using the recovery buffer. Verify under AC-WORK-008/009/013 and D-17's allowlist, which must name any volume-root directory the system creates. I have not verified this; the spike must.
5. **Git noise mitigation (reduces, does not remove, the caveat).**
   - Write on idle after typing stops, with a longer interval than a timer tick (suggest several seconds, final value to be set with the owner), and on window deactivate, document close and app quit; never on a fixed interval while the user is mid-word.
   - No write if the serialized bytes equal the file on disk (a no-op open and an edit-then-undo-back-to-original must leave the file byte-identical; supports AC-DOC-007/008, AC-IO-002, AC-WORK-002).
   - No write on open or on view-only actions.
   - Do not write while text is in IME marked-text composition (otherwise partial Tamil or CJK input is saved). Needs an explicit test. Not previously stated anywhere in the specs.
   - Apply an accepted AI change set atomically (one write), never partway through (UX-10 undo unit, AC-AI-010).
   - Pause file writes while a conflict is unresolved (the pack says this) and while Git operations hold index locks, with the status text from condition 2 and the recovery buffer still active. The pause must be visible; silent pausing would look like lost autosave.
6. **Conflict interaction.** A conflicted document flips to a conflict state with the document-modal sheet from M0-02 F06/F35, offering Reload from Disk, Keep My Version, Compare. Other documents keep autosaving.
7. **Failure states.** Disk full, permission denied or volume offline produce "Not saved: reason" with a retry, and the recovery buffer keeps working. On quit with an unsaved buffer after a failed save, show one sheet (document-modal, not an alert) with Save As..., Keep in Recovery, Discard.
8. **No prompts on close for a clean autosaved document.** Close and quit never prompt except for save failures, unresolved conflicts and running terminal sessions (M0-02 F38).

### 4.3 Recommended variant for the owner: C with a setting
- Add to the decision: "C, with a Settings switch 'Save changes automatically to the file' (on by default). Off means the file is written only on Cmd+S, and the recovery buffer still protects unsaved work."
- Rationale: it directly serves users who want a quiet Git tree (the pack's caveat), costs little because the recovery buffer already exists for C, and is a conventional preference in Mac editors. With it off, the app behaves like B, so the owner is not forced into a binary choice.
- Costs: adds one state to the test matrix (autosave off, dirty-with-prompt on close), which brings back the "Save changes?" sheet for that mode, and Karthik must confirm the buffer and the save path work identically in both modes. If cost is judged too high, ship C only; this variant is a recommendation, not a requirement of my confirmation.
- Classification: PPC option inside D-15. `PROPOSED — HUMAN APPROVAL REQUIRED` (it changes a recovery trade-off, which the charter reserves).

### 4.4 Dissent and open points
- No dissent from C itself.
- Sub-decisions the pack leaves open: debounce cadence and buffer retention (D-28). I ask that D-28's retention numbers are presented together with D-15, since the status text and the quit sheet depend on them.
- The pack's D-15 text lists "Affects: UX-17". It should also list UX-04 (status surface) and the new UX-22 save-state surface from M0-02 F02.

## 5. Other items checked, no UX concern raised

D-01, D-03, D-04, D-07, D-08, D-09, D-10, D-11, D-12 (except UXR-06 note), D-16, D-17 (supports my UXR on Versions artifacts), D-18 (see UXR-13), D-20, D-22 (agree), D-25 (Trash is native; no in-workspace trash folder is correct; warn-only for rename and move references is acceptable for M1; ask that the warning is a sheet listing affected documents and that Cmd+Z in the sidebar undoes file operations as in M0-02 F37.6), D-26, D-27, D-28 (see 4.4), D-30, D-32 (see UXR-04), D-33, D-34, D-35 (see UXR-02), D-37, D-38, D-40, D-43, D-44, D-45, D-46 (agree; string catalogs and Tamil fixtures now), D-47.

Check against native conventions: no item requires a custom replacement of a system control, a non-standard window chrome, or an app-modal flow that blocks other documents. D-13 item 4 and the D-21 custom-tab-bar branch are the only places the pack could drift from native behavior, and both are flagged above.

Check against accessibility: nothing in the pack removes or weakens an accessibility requirement. Gaps are omissions, addressed in UXR-07, UXR-11, UXR-13 and condition 4.2.2.

## 6. Changes requested from Kaviya (summary)

| # | Item | Request |
|---|---|---|
| 1 | D-42 | Add the spike assumption (option 1, no free-drag), and state no persistence promise in the UI |
| 2 | D-24/D-35 | Reword "Ask each time" and link to D-35, or promote D-35 to Tier C |
| 3 | D-21 | Report as an M0-exit spike outcome; separate options A, B, C; link to D-13 item 1 and D-32 |
| 4 | D-13.4 | Record my dissent; present "drop resize" as the recommended option |
| 5 | D-02 | Add the UX open list; reserve UX-20 to UX-27 in the register |
| 6 | D-14 | Include accessibility numbers and window-size constants |
| 7 | D-15 | Add the C-with-setting variant, the eight conditions as "Affects: UX-04, UX-22", and tie D-28 |
| 8 | D-06, D-05 | Add UX affects lines (UXR-09, UXR-15) |
| 9 | D-19/D-18 | Require accessibility gate evidence in the editor and terminal approvals |
| 10 | D-36, D-39 | Add the placeholder and approval-surface lines |

## 7. Cross-team asks

- **Kaviya:** items in section 6. Also confirm whether D-15 may carry the C-with-setting variant to the owner.
- **Karthik:** can the recovery buffer and conflict-checked save path run identically with file autosave off (4.3)? Which Versions behavior does the NSDocument spike observe (4.2.4)? Confirm IME marked-text suppression is feasible (4.2.5).
- **Aravind:** the M0 shell spike reports on the NSDocument hybrid and native window tabbing (UXR-03), and confirms there is no free-drag node affordance in the Mermaid spike (UXR-01).
- **Iniya:** add tests for byte-identical no-op autosave, no write during IME composition, undo history across autosave, autosave pause visibility, and the `Edited` plus text status.
- **Yazhini and Vignesh:** challenge UXR-02 (consent model consistency) and UXR-13, because they touch privacy defaults and spike evidence.
