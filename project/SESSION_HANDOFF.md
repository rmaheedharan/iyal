# Session Handoff

**Last updated:** 2026-12-30 (workspace and documents, Karthik; the owner merges release into main)
**Session:** cloud session 3 (M0 Wave 1). Arul led; the seven named teammates ran as background agents in this session. None runs after it ends.
**Milestone:** M0. D-01: stop again at the M0→M1 boundary. M0 is not finished.

## 2026-12-30 — Workspace and documents (Karthik)

Merged into `release/2026-12-29`: PR 183 (3025e0d: Git ceiling at the home folder, autosave check and save-join guards) and PR 188 (ca785ea: Git diff view, status bar encoding and line ending, flowchart model and typed edits, safer preview pictures, multi-line heading titles). Evidence: 352 DocumentEngine tests on Linux with warnings as errors; Mac runs green on the exact heads (PR 183 faf6802, PR 188 f45efbb). The Mac runs found three bugs that Linux could not: a test that never edited its document, a deprecated call that is an error with warnings as errors, and a /private/var path spelling in the picture loader. All are fixed.

Also done: the pure tab model for TABS-1 (`m0/karthik-tabs1`, used by PR 187) and the store for DOC-STATE-1 (`m0/karthik-docstate`).

Not done: the DOC-STATE-1 hook in `WorkspaceModel.swift` (after PR 187 merges), TERM-HERE-F2 (ready for an Opus thread), and the follow-ups GIT-1-F1 to F3, MMD-F1, PREVIEW-1-F6 on the board. Next: DOC-STATE-1 wiring, then GIT-1-F1 to F3, then LINKS-UI-F2.

## 2026-12-28 — AI edits, AI policy and link updates on rename (Karthik)

Merged into `release/2026-12-27`: PR 152 (undo identity), PR 153 (DOCX references), PR 158 (AI edits, AI policy, link rewrite engine, safe writer), PR 164 (decision FILEOPS-LINKS-002: ask first, preview, then update links), PR 171 and PR 173 (`LinkUpdateSession` and the review fixes). Evidence: Mac build and quality-gate green on the exact heads (158: 3146234, 171: 512bf89, 173: fa26a6e); 305 Linux tests pass. Mac failures along the way were test-only: temp folder path (/var is a link), wall-time limits on a loaded runner, case-insensitive disk order.

Not done: the preview sheet and the rename flow in the app (needs Nila's contract, then Aravind). Notes for that wiring are LINKS-UI-F1 on the board. Next: LINKS-UI, then LINKS-F10.

## 2026-12-27 — Editor writing tools (Aravind)

Branch `m0/editor-writing-tools` into `release/2026-12-27`. Format menu (bold, italic, strike, code, link, headings, lists, quote), a status bar (line, column, words, characters) and Go to Line (Cmd+L). All text edits are ordinary typed changes. Pure logic checked on Linux with Swift 6.1 (39 tests); the views need the macOS CI. Also in this PR: decisions SHIP-13-F3 (Cmd+P stays) and OUTLINE-F1 (new AC-DOC-011). Files: `MarkdownFormatter.swift`, `DocumentStatistics.swift`, `EditorTools.swift`; small hooks in `EditorTextView.swift`, `WorkspaceView.swift`, `IYALApp.swift`.

## 2026-12-26 — Second daily release PR (Aravind)

PR 126 (v0.7.0) merged. Branch `release/2026-12-26` then took Quick Open (#129), Document outline (#130), Find in Workspace (#131) and Open Terminal Here (#133). A second PR into main carries them, label `release:minor`, next version `v0.8.0`. The owner merges it (merge commit). The follow-ups are on the team board (SHIP-13-F3 to F5, FINDWS-F1 to F4, TERM-HERE-F1, F2, OUTLINE-F1 to F3). Owner hand checks: Cmd+P, Opt+Cmd+O, Shift+Cmd+F, Terminal > Open Terminal Here, and the earlier ones (Trash and Put Back, autosave after 2 seconds, quit with unsaved edits).

## 2026-12-26 — Open Terminal Here (Aravind)

Branch `m0/terminal-open-here` into `release/2026-12-26`. Terminal > Open Terminal Here starts a terminal in the open document's folder (AC-TERM-002); refused outside the workspace. Needs Vignesh; the macOS CI is the first compile. Board has the outline follow-up rows (OUTLINE-F1 to F3). The text-search PR 132 was closed as a duplicate of PR 131.
## 2026-12-26 — Find in Workspace (Aravind)

Branch `m0/find-replace` into `release/2026-12-26`. Shift+Cmd+F opens a sheet that searches all Markdown files for text; choosing a hit opens the file at the match. Read only. Search logic tested on Linux (9 tests); the view needs the macOS CI. Needs Vignesh. AC-IO-001 already covers it. Small hooks in `WorkspaceView.swift` (one sheet) and `IYALApp.swift` (one menu item): merge the release branch if they clash with Quick Open.


## 2026-12-26 — Quick Open (Aravind)

Branch `m0/quick-open` into `release/2026-12-26`: File > Open Quickly... (Cmd+P) finds files by name. Matcher checked on Linux; the sheet is written without a Mac build, so the macOS CI result is the first compile. Next: CI, Vignesh review, owner hand check (Cmd+P, type, Return; Tamil name; unsaved edit question). Follow-ups SHIP-13-F1, F2 on the board.
## 2026-12-26 — Document outline (Aravind)

Branch `m0/document-outline` into `release/2026-12-26`. Toolbar button Outline (Opt+Cmd+O) lists the headings; choosing one moves the caret. Text is only read. Scanner tested on Linux; views need the macOS CI. Needs Vignesh. FR-DOC-006 has no acceptance criterion yet (asked Kaviya). Small hooks in files PR 129 also edits (`WorkspaceView.swift`): merge the release branch if they clash.

## 2026-12-26 — Daily release PR (Aravind)

Release PR `release/2026-12-26` into main: sidebar file operations (SHIP-12), autosave into the file (M1-24a/24b), typing guard (M1-33), save off the main thread (M1-22-F2). Not merged by us; the owner merges (merge commit, not squash). Decision AC-DOC010-001 reaches main with it. New follow-ups REL-1226-F1 to F5 are on the team board: no time limit when a save hangs at quit or logout; save at sleep (UX contract line); one quit round for a failed save; three Vignesh notes; Yazhini's S05 wording. Next: the owner's hand checks, then M1-24c (Iniya).

## 2026-12-26 — M1-24a and M1-24b autosave into the file (Karthik)

Branch `m0/autosave` into `release/2026-12-26`. Edits are saved 2 s after the last one, and at the latest after 10 s, through the same safe save as Cmd+S. Close, switch and quit save first and ask only when that fails. New: Settings checkbox, and a banner for read-only, refused and failed saves (retry after 10 s, then every 30 s). Autosave does not put back a deleted file, overwrite a changed one or end a Tamil composition. Checked on Linux with stand-ins for the Mac parts; the macOS CI result on the head commit is the real check. Open for the review: close, quit and switch commit marked text first (Arul's ruling), which differs from S05 of the M1-31 note. Next: reviews by Vignesh and Yazhini, then M1-24c (Iniya). For PR #115: autosave stays off while `isChangingFiles` is true, and `changeEnded()` starts it again.

## 2026-12-26 — M1-22-F2 save off the main actor (Karthik)

Branch `m0/save-off-main` into `release/2026-12-26`. Saves run in the background; quit, close and the Save sheet wait for the save. Checked on Linux with a small stand-in for the Mac parts (model, new-file and changed-on-disk tests); the macOS CI result on the head commit is the real check. Next: reviews by Vignesh and Yazhini (file saving needs both). PR #115 must wait for a running save before it renames, moves or trashes.

## 2026-12-26 — AC-DOC-010 new wording (Kaviya)

Branch `m0/ac-doc-010-autosave`, docs only, into `release/2026-12-26`. Owner decision AC-DOC010-001 (option A) allows the wording change. New text: edits are saved into the file; after an abnormal end the file is valid and holds edits up to the last autosave; at most 10 s plus one save can be lost (Vignesh follow-up 1); no recovery screen or copy. `spec/acceptance.toml` hash updated with approval `APPR-AC-DOC010-001-WORDING`. M1-24 is split into M1-24a (Karthik), M1-24b (Aravind), M1-24c (Iniya); new M1-36 (Nila) for review follow-ups 2 to 6. Next: Yazhini writes the M1-31 note, then Karthik starts M1-24a.

## 2026-12-26 — M1-33 guard and engine typing (Karthik with Aravind)

Branch `m0/editor-engine`, PR #116 into `release/2026-12-26`. Written without a Swift compiler: the macOS CI result on the head commit is the first real check. Done: `AutomaticTextGuard` (checked on Linux with 21 cases), editor policy ON with the guard, user choice kept, every window text change typed into the engine. Not done: M1-22-F2 (save off the main actor) because quit and the Save sheet need the save to finish first. Next: CI result, review by Vignesh, then M1-22-F2 as its own task (Opus).

## 2026-12-26 — File operations in the sidebar (Aravind)

Branch `m0/file-operations` from main f7e9326: New Folder, Rename, Move To..., Move to Trash with sheets, undo and redo, links named before a change, hidden direction characters refused (M1-34). Written on cloud Linux (syntax checked only): the macOS CI on the head commit is the first compile and test. Needs Vignesh and Yazhini. Next: fix what CI shows, reviews, then the owner's hand check (Move to Trash and Put Back in Finder, Cmd+Delete only in the sidebar, Return renames). Follow-ups SHIP-12-F1..F6 on the board.

## 2026-12-21 — Styled Markdown source (Aravind)

Branch `m0/styled-editor` from main eef1e56: the editor styles Markdown while typing (symbols stay visible; no hidden symbols, no tables or images in place). Also `archive: false` for the test download. Written without a Swift compiler (cloud Linux): the macOS CI result on the head commit is the first compile and test. Needs Vignesh. Next: fix what CI shows, then the owner's hand check (Tamil in a heading, Cmd-Z, dark mode).

## 2026-12-21 — M1-22 engine part (Karthik)

Branch `m0/save-engine` from `release/2026-12-21` (e195fdd): save and reopen through the engine. Linux: 86 DocumentEngine tests pass (14 new in `DocumentSaveTests`). The app tests (6 new in `WorkspaceFilesTests`, 3 new in `WorkspaceModelTests`) run on the macOS CI. Needs Vignesh and Yazhini. Next: M1-21 sends typed edits to `WorkspaceModel.document`. See the team board, last section.

## Branches on GitHub (`main` untouched; no pull request opened)

| Branch | Head | Content |
|---|---|---|
| `m0/quality-gate` | 028d977 | Gate with all G-2…G-11, B2–B5, R2, R4, R7, NEW-1/2, R2-1…R2-8 fixes and S-WF-016; `.githooks/pre-push`, `pre-merge-commit`; `.github/CODEOWNERS`; `spec/decisions.toml`; 215 gate tests |
| `m0/readiness-audit` | see `git log` | Docs, board, decision log, this handoff, M0-09F contract, M0-17 plan, M0-24, M0-25 |
| `spike/md-01` | d5db3ee | SPK-MD N-3 fix, N-2 note, SPK-MD-03/04, MD-R1…R3 fixes, ADR7-C1…C9 condition list |
| `spike/tool-01` | 38f5c05 | unchanged (repeat run done via rerun) |
| `m0/ux-specs` | 0b5ab40 | unchanged |

Local-only branches `m0/gate-static-fixes` and `m0/gate-negative-tests` are fully contained in `m0/quality-gate` and need not be pushed.

## Completed, with evidence

1. **Environment.** Setup script failed (`apt-get install` without `apt-get update`, exit 100). Fixed in the `iyal` environment (ENV-003); unproven until a fresh session.
2. **Gate fixes (M0-09).** Contract: `implementation/audit/M0-09F-GATE-FIX-PLAN.md` (+ round-1 and round-2 amendments). Evidence on 4bb26d7/028d977: `./scripts/quality-gate commit` → `ALLOW_LOCAL_DEFERRED (exit 0); blocking 0, known gaps 134, deferred 2`; `push` → ALLOW; Linux `pr` → BLOCK exit 16 by design (V-GATE-008). Each commit went through the hook (except merge ab2c71e, see PROC-INC-001).
3. **Gate tests (M0-09T, Iniya).** 215 tests OK, 0 skipped, ~90 s. 55 fail on 7069514 and the NEW-1/NEW-2 tests fail on 20fe1e4, as expected. Every test entry lists its `cases`; a completeness test keeps them in step.
4. **Reviews — gate APPROVED WITH NON-BLOCKING NOTES.** Vignesh round 3 at 4bb26d7: G-2…G-11 and R2-1…R2-8 FIXED (R2-6 accepted residual; G-8 server side open). Yazhini final at 4318b57: 103/103 harness cases OK; her one pre-M0-17 note is implemented as S-WF-016 (028d977). Decision GATE-REVIEW-002.
5. **SPK-TOOL-01 repeat** passed with identical results (TOOL-002).
6. **SPK-MD-03/04** (Karthik): after Vignesh's MD-R1…R3 fixes, 18 tests passed, 1 known issue (existing); 237 intents applied, inverse 237/237, real git diff 237/237; 1 MB edit p50 5 ms (Linux). Vignesh agrees ADR-007 accepted-with-conditions (ADR-007-REC).
7. **M0-17 plan + C18 countersign with conditions** (Aravind). **M0-24 AC priorities** (Kaviya). **N-1 UX and product views** (Nila, Kaviya).

## Owner decisions (answered at session end, 2026-12-06)

All answered with the question-with-choices method (DEC-METHOD-001); all chose the team's recommendation. Recorded in `project/DECISION_LOG.md`: AC-PRI-001 (approve all 100 priorities), N1-SAVE (Cancel is default), CODEOWNERS-001 (approved with fixtures narrowing), GATE-OD-001 (gate check for pbxproj/xcscheme), ADR-007 (accepted with conditions C1…C9), DR-K8 (parser decided after an audit), hardened runtime ON with ad-hoc signing.

**Rule for every session:** ask owner-reserved decisions as a question with choices, recommended choice first (DEC-METHOD-001).

## Session 4 status (2026-12-07 → 2026-12-08, in progress — update at close)

Owner rules: AUTO-RUN-001, NEW-SESSION-001. Owner decisions this session: SWF-RW-001, APPROVERS-001, REQGAP-001..005, AC-NEW-001/002, XC-EXC-001, C18-QUIT-001/002/003, DR-K8-PARSER-001/002/003 (parser ACCEPTED with M1 conditions), PKG-APPR-001, CODEOWNERS-002/003/004, PARSER-MEM-001/002, M0-10-P1 (done), XC-ALLOW-001 (allow-list of Xcode setting names), XC-REAL-001 (the 17 Xcode findings of the real project approved as they are; sandbox stays ON; any change needs a new approval). Team: M0-17-Q1B, ADR7-C5-ORACLE.

Branches:
- `m0/quality-gate` 6850ca9: adds 5d34981 (XC-REAL-001 in `spec/decisions.toml`, landed on the base first so the approvals branch could pass the push gate) and 6850ca9 (Karthik: case-only path test now builds `App/a.txt` and `App/A.txt` in the git index, because macOS APFS is case-insensitive; accepted by Iniya, `M0-09-GATE-CASE-FIX-CHECK-INIYA.md`). Push gate ALLOW.
- `m0/xcode-ci-g` df1dc4c (Aravind): quality-gate 5d34981 + `m0/xcode-ci-f` with the 17 XC-REAL-001 approvals (284a054) + case fix (70e0214) + 70c0387 (gate job timeout 30→60 min; the full gate takes ~26–30 min on macos-26 and was cancelled at 30 in run 48968580108) + `runner-questions.yml` (non-required) + `implementation/audit/GATE-OD-001-RUNNER-ANSWERS.md`. Quality run 48972621582 on 70c0387: all four jobs green, gate `ALLOW (exit 0); blocking 0, known gaps 24`. Yazhini is reviewing the workflow changes.
- Earlier: `m0/quality-gate` a6f7e21: GATE-OD-001 merged. fee38d6 merges `m0/readiness-audit`; da0c5bd merges `m0/gate-od-001` (3e23cae); a6f7e21 records DR-K8-PARSER-003 in `spec/decisions.toml`. 825 tests OK; gate ALLOW_LOCAL_DEFERRED, known gaps 24. Every merge and commit went through the hooks.
- `m0/gate-od-001` 3e23cae: round 12 approved by Vignesh, Yazhini and Iniya. The first merge try was blocked by the hook: two round-5/6 tests pinned 60 accepted log rows, and the merged log has 69 real ones. Karthik's fix 3e23cae (a fixed baseline set plus an independent reader) was accepted by Iniya with mutation evidence (`M0-09-GATE-OD-001-R13-TESTFIX-CHECK-INIYA.md`). Private parts are in iyal-security `m0/security-notes`. Non-blocking: Vignesh N12-1 (fix the `;` trim wording, or use the trimmed value for the shape and plain-SDK checks); Yazhini N1 (Unicode space), N2 (`SDKROOT = macosx;` false positive, same fix as N12-1 b), N3 (`\` continuation; runner question).
- `spike/md-01` dd3efc3: parser spike final; DR-K8-PARSER-003 ACCEPTED; M1 conditions 1–5 in `Spikes/SPK-MD/PARSER-AUDIT.md`.
- `m0/xcode-ci-f` fe0fec4 / `m0/xcode-project` e91208b: macOS build/test/TSan green.
- Private notes: `rmaheedharan/iyal-security` `m0/security-notes`.

Gate later-round scope (recorded in `implementation/audit/GATE-OD-001-XCODE-CHECK.md`): scheme fields (BuildableName, BlueprintName, CommandLineArgument, customLLDBInitFile), productReference, configuration names, target kind in the link digest (owner decides when; invalidates link approvals), LF/CR in non-listed settings, leading `_` in names, invisible characters, PRODUCT_NAME set to a reference whose value is an option word. Runner questions are listed there for Aravind's scratch-build job on the GitHub-hosted macOS runner.

Owner question for M1, answered 2026-12-19 (XC-RPATH-001, task M1-32, merged in PR #74): the gate allows exactly bare `@rpath` for DYLIB_INSTALL_NAME_BASE only; any other change is still S-XC-001.

## Not finished (in order; session 4 list, replaces the session-3 list)

**DONE 2026-12-21 (v0.4.0 on `main`; daily branch `release/2026-12-21` for v0.5.0, daily PR #101):** the owner merged #88 (v0.4.0) and #103 (M1-35-ENT-001 accepted). On `release/2026-12-21` (each PR had its reviewer verdict on the exact head and green required checks): M1-19 source model (#99, #100), terminal follow-ups (#87, #94, #95, #97), **M1-20** `DocumentEditor` (#102, F3 in-place edits #104): typed byte edits with version check, byte-exact undo and redo, dirty follows the saved undo step; **M1-18 condition 3** `ParseService` (#105) and its follow-ups (#110: `waitUntilIdle`, `stalledSince`, cancel at once, memory sampling for condition 4); the 50 MB test now uses a growth check (#106); board and sync PRs (#98, #107, #108). Open follow-ups, all on the board: Yazhini's five on #110 (M1-18-F6..F10), M1-18 condition 1 (fuzz campaign, nightly workflow) and F5 (TSan on the daily PR), M1-19-F7 (best of two runs, Release benchmark). **Next:** M1-21 editor (Aravind, one PR with its follow-ups; it must ask again after a `.busy` or not-newest parse outcome), M1-22 engine part (Opus thread). Owner rules of 2026-12-21: come to the owner only for merges into `main`; one PR per whole feature with its follow-ups. The daily PR #101 waits for the owner.

**DONE 2026-12-20 (daily branch `release/2026-12-19`, head 49620b6):** PR #68 merged: the CI test download is now a Release build. The Debug download crashed at launch on the owner's macOS 27.2.1 Mac (dyld could not load `IYAL.debug.dylib`). Follow-ups TESTBUILD-FIX-68-F1..F3 on the team board (F2: launch check on the `xcode-27` runner).

**DONE 2026-12-20 (v0.3.0 and daily branch `release/2026-12-20`, head dd50ad8):** the owner merged daily PR #67 into `main` (merge 188a914, v0.3.0): New Markdown File, the unreadable-file way out, the deleted banner, no save over a changed file, the Release test build for macOS 27 (PR #68), the Core-1 plan and three core UX contracts (PRs #70 to #72), and the decisions of 2026-12-19 and 2026-12-20 (PRs #64, #65, #76). The sandbox change M1-35 (PR #73) was taken out by revert PR #77 because the gate needs SBX-OFF-001 on `main` first; it is back on `release/2026-12-20` through PR #78 (Vignesh and Yazhini re-approved). Also on `release/2026-12-20`: PR #74 (M1-32 `@rpath` gate rule), PR #75 (Ghostty terminal spike), PR #79 (decision TERM-XC-001). M1-17 is done: PR #80 (parser package `Packages/DocumentEngine`, 4ceab1b) and PR #83 (parser linked into the app, one cmark copy checked on the built app, 9e4597e). Also merged: PR #81 (CORE-T2 terminal panel, 37749db), PR #84 (terminal follow-ups, c4869d5), PR #85 (quit stops a foreground job, 49f9841). The daily release PR to `main` (v0.4.0) will be opened next; then it waits for the owner. Open: AC-DOC-010 against autosave is still with the owner (M1-30). Details: team board, last section. Next: M1-17 and M1-18, then M1-08 to M1-11 and the hot-file chain; the daily PR `release/2026-12-20` to `main` waits for the owner.

**DONE 2026-12-20 (daily branch `release/2026-12-20`, merge 37749db):** PR #81 merged: CORE-T2 terminal panel (package `Packages/TerminalEngine` with libghostty-vt 1.1.0 pinned by SHA-256 and checked with minisign in CI, own PTY with fork in C, AppKit terminal view, tabs, View and Terminal menus, the C02 and C03 questions). Reviews: Vignesh and Yazhini approved on head ce29f4f. Follow-ups merged: PR #84 (quit waits, then SIGKILL; no double start), PR #85 (foreground job), PR #91 (TSan race fix in `PTYIO.start`), and, on `release/2026-12-21`, PR #87 (N4 async start, N6 write offset, Y-1 to Y-4), PR #94 and PR #95 (a shell still forking at quit is killed; the adopter closes the master). Still open: Y-6 (out of memory, Core-1 exit review) and N7 (real-Mac checks with Iniya). Owner decision TERM-ENV-001: the shell gets the SSH agent (`SSH_AUTH_SOCK`). Real-Mac checks for the terminal are with Iniya.

**DONE 2026-12-19, last (daily branch `release/2026-12-19`, head a51feca):** PRs #57 (M1-03 re-run artifacts), #58 (M1-07 deleted banner), #59 (M1-14 offline test), #60 (flaky read-only folder test), #61 (M1-12 shell check), #62 (M1-15 isolation harness part 2), #64 (the owner's 11 answers of 2026-12-19 as decisions AUTOSAVE-001, XC-RPATH-001, EDITOR-TK2-001, TEXTSUBST-001, FILEOPS-WS/CLASH/LINKS/MOVETO/DELETE-001, NAME-BIDI-001, SBX-OFF-001) and #65 (M1-17 depends on M1-32) merged into the daily branch. Follow-ups: team board, section "Update — daily branch release/2026-12-19, later" (M1-03-NB1/NB2, M1-07-F1..F5, M1-14-F1..F4, PR 60 items 1 to 3, M1-12a..l, M1-15-F1..F4) and new tasks M1-30 to M1-35 in `implementation/M1_BACKLOG.md`. Open with the owner: AC-DOC-010 against autosave into the file (M1-30). Next: the daily PR to `main` (owner merges; the decisions must land before their dependent PRs), then M1-08, M1-09, M1-10, M1-11 and the hot-file chain; M1-32 before M1-17.

**DONE 2026-12-19, later (daily branch `release/2026-12-19`, head 561a1bc):** PR #54 (M1-06 an unreadable file has a way out; closes SHIP-10-F9) and PR #55 (SHIP-11(b) New Markdown File menu and inline name step; Yazhini B1 fixed on the same branch) merged. New follow-ups SHIP-11b-F1..F7 (team board). F2 (direction-override characters in names) is owner question 5. No PR is open. Next: M1-07, M1-03 and M1-14 in parallel (team board, "Next"); the daily PR to `main` waits for the owner.

**DONE 2026-12-19 (daily branch `release/2026-12-19`, head 0b87443):** v0.2.0 released from daily PR #46. Merged into the daily branch: PR #48 (SHIP-10-F3, F4 save safety), #49 (M1 backlog), #34 (sandbox spike), #51 (UXC-FILEOPS-01 file-operations UX), #50 (TextKit 2 editor spike; ADR TD-003 PROPOSED), #52 (SHIP-11(a) safe core for New Markdown file, CI run 50476070707). New follow-ups: SHIP-10-F9, F10; Yazhini's 5 on PR #34 (a file saved again after outside deletion gets mode 600, for Karthik); Iniya's 5 to 10 on PR #51; TD-003 conditions 1 to 7 and Vignesh N7. Nothing in flight at the time of writing. Details and the owner question list: team board, section "daily branch `release/2026-12-19`". Next (then): M1-06 and SHIP-11(b) in the hot-file order of `implementation/M1_BACKLOG.md`; owner answers to the question batch.

**DONE 2026-12-19 (daily branch `release/2026-12-17`):** PRs #38, #39, #41, #42, #43, #44 and #45 merged into the daily branch: SHIP-10 changed-on-disk notice (AC-WORK-006), decisions EXTCHG-DIRTY-001 and CI-DOCS-SKIP-001, CI-RUNNER-01, flaky test fixes SHIP-07-F and SHIP-06-F. Daily PR #46 to `main` waits for the owner (merge commit; `release:minor`, v0.2.0). New owner rule: the team merges release-branch PRs itself; the code-owner review rule is off on `release-daily`. Follow-ups SHIP-10-F1..F8: team board, section "daily branch `release/2026-12-17`".

**DONE 2026-12-16 (daily branch `release/2026-12-16`):** PRs #22–#33 and #35 merged into the daily branch: SHIP-05 unsaved edits, SHIP-06 safe save, SHIP-07 reopen last folder, SHIP-08 live folder updates, SHIP-09 sidebar menu, M0-15 Markdown profile (approved), M0-18 fixtures, M0-19 isolation check (part 1), Xcode synchronized folders (XC-SYNC-001), and decision records SYMLINK-001, ENT-BOOKMARK-001, READONLY-SAVE-001, MD-PROFILE-001, DR-K4-001. Details and follow-ups: team board, section "daily branch `release/2026-12-16`". Open: PR #34 (M0-11i sandbox spike). Next: the daily PR to `main` (owner merges with a merge commit), then SHIP-10.

**DONE 2026-12-15 (later):** PR #16 (decisions RELEASE-001..003), RELEASE-01 (PR #17), REVIEW-GATE-01 (PR #18), board update (PR #19) and GATE-SPEED-002 (PR #20, 114be50: gate speed tests use CPU time plus a growth check; two slow spots in the Xcode checks fixed; CI run 49550904970 green) are on main. `release.yml` first run 49549888684 correctly made no release. Open follow-ups are on the team board: RELEASE-01-F1..F3, REVIEW-GATE-01-F1..F2, GATE-SPEED-002-F1..F3, SHIP-03-F1..F3. Next: the next items of the 5-day plan (`project/PLAN_5_DAYS_2026-12-14.md`).

**DONE 2026-12-15:** SHIP-03 (PR #15, 983b0cb): the gate runs its Python test files in parallel; Mac quality-gate job about 19.7 → 10 min (run 49265913482), no check removed. Follow-ups SHIP-03-F1..F3 are on the team board.

**DONE 2026-12-14:** PRs #4–#10 merged. SHIP-00 test download, SHIP-01 open/list/edit/save, SHIP-02 faster CI and the product plan (`project/PRODUCT_PLAN.md`) are on main. Next: the project picks up the follow-ups in PR #6 and #10, SHIP-03, and the M1 blockers. Owner: tag `archive/m0-landing` on `m0/xcode-ci-g`, then delete every branch except main.

**NEW (2026-12-13, owner): ship daily, M1 started, move to projects and threads.** Decisions SHIP-DAILY-001, TESTBUILD-001 and M1-GO-001 (DECISION_LOG). From now on work runs in a Claude Code project (setup, instructions and first message: `project/PROJECTS_AND_THREADS_HANDOVER.md`). First tasks: SHIP-00 test build (`m0/ship-00-test-build`) and SHIP-01 walking skeleton (`m0/ship-01-skeleton`), started by Aravind in session 4; continue those branches if they exist. Then at least one visible feature a day, plus the M0 items that block M1. The full plan of remaining work: `project/PRODUCT_PLAN.md` (branch `m0/product-plan`).

0. **LANDED (2026-12-13).** PR #1 docs (49ba8a7), PR #2 gate (f9fb86e), PR #3 Xcode project + Mac CI + 17 approvals (83efe3c) are merged into `main`. PR 3 CI run 49070541943 all five jobs green (`gate-parity: 643 fast answers compared, 0 mismatches`; gate ALLOW). M0-10 Part 2 done: `main` requires `quality-gate`, `macos-build-and-test`, `gate-parity` (strict). From now on: one small branch from `main` per task, one review, one PR (LAND-001). Old branches: see BRANCH-CLEAN-001 (owner deletes 11 in GitHub). Open small follow-ups: Yazhini W2 (anchor the parity grep), W3 (watch job time); `m0/ux-specs` 2 files (C18-QUIT options, ux/contracts) and the two spikes to land as small PRs; Kaviya worktree `/home/user/iyal-kaviya-spec` has 6 uncommitted staged spec edits on the old ac-priorities branch (check whether they are already on `main` before discarding).
1. **Done this period:** Yazhini approved the `m0/xcode-ci-g` workflow changes (with addendum); Aravind fixed her notes (6f17579, quality run 48985568986 green). GATE-OD-002 (Karthik; 849 tests; Vignesh/Yazhini approve, Iniya accept; decision GATE-OD-002-BIN) is in `m0/quality-gate` ac03915 and merged into `m0/xcode-ci-g` 80ccc30; Mac CI run 48994729900 is all green (gate ALLOW, known gaps 24). Gate time on macos-26: unit stage 1880 s (31 min); slowest test files GATE-NEG-XCODE-007 254 s, XCODE-006 248 s, XCODE-003 236 s, XCODE-005 204 s, STATIC-001 203 s, APPR-001 106 s — Karthik speed-up target (60-min job limit has room). Open from runner answers: signed-artifact entitlements check (`get-task-allow` appears in ad-hoc Release; plan in `GATE-OD-002-PLAN.md` section 5; the distribution-evidence policy goes to the owner when the check is built); `CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO` only as a throw-away runner test; Unicode space at value start (N2-1/R2-1); untested runner items R6-3..R9-3; three wording notes in the answers doc; remove `runner-questions.yml` before main.
2. **Owner, before the first PR to `main`:** S-XC-004 approval is done (XC-REAL-001), but that decision must be on `main` first (base rule); M0-10 Part 2 (owner chose to wait until the first PR, M0-10-P2-WAIT; required checks `quality-gate`, `macos-build-and-test`).
3. **Owner, M1:** bare `@rpath` in DYLIB_INSTALL_NAME_BASE (both reviewers recommend allowing exactly `@rpath` there, still S-XC-001 on change).
4. Karthik: N12-1 / Yazhini N2 (use the trimmed value for the allow-list shape and plain-SDK checks; keep the original for digests); gate later-round scope (Session 4 status above).
5. C18-QUIT-003 macOS logout-signal test; N4 per-target Package.swift regions; signed-artifact codesign CI check; workflow_call S-WF rules; CODEOWNERS case sensitivity; GOV-TEAM-001 and ENG-TEAM links.
6. Parser M1 conditions 1–5 (`Spikes/SPK-MD/PARSER-AUDIT.md`).
7. SEC-CTRL-002 user-level agent-control files; D-04 agent controls PR; M0-18 fixtures; SPK-AI-01; SPK-SVG-01.

## Notes

- **Private notes:** Yazhini's M0-09 private notes, repro harness, workflow probes, run logs and the CODEOWNERS proposal are pushed to `rmaheedharan/iyal-security`, branch `m0/security-notes`, commit 28af3d6, folder `m0/M0-09/` (DOC-SEC-001). No real secrets are stored there.
- Reviewer harnesses (scratchpad, may be cleared): `yz-gate-repro/repro.py`, `wfprobe/p.py`, `vg-rereview/run_all.sh`.
- `project/MAC_RUNNER_QUEUE.md`: no new entries; GitHub-hosted runners covered all Mac work.
- Incidents: PROC-INC-001 in the decision log.
