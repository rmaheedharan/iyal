# IYAL Product Plan: from today to the finished product

**Owner of this file:** Kaviya (Product Manager)
**Updated:** 2026-12-13
**Machine-readable copy:** `project/PRODUCT_PLAN.json`
**Status of this file:** planning only. It adds no scope. Every item traces to a requirement ID, an acceptance ID or a backlog item. Anything uncertain says "to confirm".

> **Update 2026-12-13 (owner decisions SHIP-DAILY-001, TESTBUILD-001, M1-GO-001):** M1 has started. The M0 items that block M1 (section 3) are now the first M1 tasks. At least one visible feature reaches `main` every day, and the CI attaches a test download of the app. First features: SHIP-00 test build (#5) and SHIP-01 open folder, list, edit, save (#6).

## 1. Product goal

IYAL is an AI-native space for writing, ideation and visual expression, built first as a native Mac app. People write documents, draw diagrams and SVG pictures, work with AI helpers and use a real terminal in one place. Their files stay ordinary Markdown, Mermaid, SVG and asset files. The app never puts its own data in the user's folder. AI changes are always typed, checked, reviewable and reversible. (Source: `implementation/IMPLEMENTATION_BLUEPRINT.md`.)

## 2. Overall progress

How I counted (from `main`, 2026-12-13):
- **Requirements:** 115 in `spec/requirements.toml`. I used each requirement's `milestone` field. That field is a proposal from the M0-01 audit, not approved scope. "M1/M2" items are counted in M1. 6 P2 items have no milestone (deferred). 58 cross-cutting requirements plus REL-GATE-001 apply to all milestones and are shown under M8.
- **Acceptance:** 123 in `spec/acceptance.toml` (97 product, 26 engineering). I took the earliest milestone of the requirements each criterion links to. Cross-cutting criteria (40) are listed separately. 8 ENG-TEAM criteria link to no requirement.
- **Backlog:** tasks in `implementation/IMPLEMENTATION_BACKLOG.md`. E0 to E3 have numbered tasks. E4 to E9 are one paragraph each, so I counted the phrases in the paragraph (rough).

| Milestone | Name | Status | Req | AC | Backlog |
|---|---|---|---|---|---|
| M0 | Readiness and spikes | Nearly done | 0 | 18 (ENG-BOOT, ENG-GHA) | 8 (E0) |
| M1 | Native shell and first document | Not started | 12 | 17 | 20 (E1, E2, E3) |
| M2 | Visual document editing | Not started | 4 | 1 | 11 (E4) |
| M3 | Mermaid diagrams | Not started | 5 | 8 | 9 (E5) |
| M4 | SVG and asset editing | Not started | 2 | 3 | 8 (E6) |
| M5 | AI workflows | Not started | 9 | 12 | 11 (E7) |
| M6 | Integrated terminal | Not started | 13 | 11 | 13 (E8) |
| M7 | Git, search, export | Not started | 5 | 3 | 7 (E9, part) |
| M8 | Release hardening | Not started | 1 (REL-GATE-001) | 2 (AC-SEC-005, AC-REL-003) | 8 (E9, part) |
| Cross-cutting | Apply to all | n/a | 58 | 40 | n/a |
| Deferred P2 | Not on roadmap | n/a | 6 | 0 | n/a |
| Unmapped | ENG-TEAM-001..008 | n/a | 0 | 8 | n/a |

Totals: requirements 12+4+5+2+9+13+5+1+58+6 = 115. Acceptance 18+17+1+8+3+12+11+3+2+40+8 = 123. In M1 the shared items (FR-WS-005, FR-DOC-001, AC-DOC-001, 002, 010, AC-NFR-004) also finish in M2. FR-DIAG-004 is counted in M3 (REQGAP-002 says M3; the catalogue lists it as unplaced). FR-DIAG-007 is shared by M3 and M4.

Rough size, in words: M1 is the largest foundation step. M6 has the most requirements. M2, M4 and M7 are small by count but hide risk (editor quality, hostile SVG, export fidelity). No time estimates exist. The roadmap leaves them out until spikes finish.

## 3. M0: what is left

Done on `main`: PR 1 (docs/specs), PR 2 (quality gate), PR 3 (Xcode project, macOS CI, gate-parity job). Catalogue, gate, hooks, macOS build and test are green. Owner decisions answered so far include AC-PRI-001, N1-SAVE, CODEOWNERS-001, ADR-007 (accepted with conditions), DR-K8 parser, hardened runtime ON with ad-hoc signing, XC-REAL-001.

| Item | Owner | Blocks M1? |
|---|---|---|
| M0-10 Part 2: required checks `quality-gate`, `macos-build-and-test`, `gate-parity` on the main ruleset | Owner and Arul | DONE 2026-12-13 (verified through the GitHub API) |
| M0-11b editor surface spike SPK-ED-01..03 (TD-003), ADR or approved hold point | Aravind | Yes (basic editor) |
| M0-11g save and isolation spikes SPK-WS/ISO, ADR-006 | Karthik | Yes |
| M0-11i sandbox spike SPK-SBX-01, ADR-005 confirmation | Aravind | Yes (to confirm) |
| M0-18 fixture corpus (Markdown incl. Tamil, Mermaid, hostile SVG, TUI) | Iniya | Yes (Markdown part) |
| M0-19 workspace-cleanliness harness (AC-WORK-008..015) | Karthik | Yes |
| M0-15 Markdown compatibility profile proposal | Kaviya | Yes |
| M0-20 M1 task backlog with file ownership | Kaviya | Yes |
| Write the AC for FR-WS-006 (REQGAP-002) | Kaviya, then owner approves | Yes |
| M0-12 reviews, M0-13 exit verification, M0-21 exit packet, owner go/no-go (D-01) | Vignesh, Yazhini, Iniya, Arul | Yes |
| M0-11d Mermaid spikes (TD-006/007) | Karthik, Aravind | No (M3) |
| M0-11e SPK-SVG-01 threat model and corpus (TD-008) | Karthik, Yazhini | No (M4) |
| M0-11f terminal spikes (TD-010) | Karthik, Aravind | No (M6) |
| M0-11h SPK-AI-01 (TD-013) | Karthik | No (M5) |
| SEC-CTRL-002 user-level agent controls; D-04 PR | Arul, Yazhini, owner | No |
| Gate follow-ups: later-round Xcode scope, signed-artifact entitlements check, C18-QUIT-003 logout test, N4 Package.swift regions, CODEOWNERS case, GOV-TEAM-001 / ENG-TEAM mapping | Karthik, Aravind, Iniya | No |
| M0-22 sweep stale names; fix `CLOUD_SESSION_START.md` for the public repo | Kaviya | No |
| Spike branches not on main (`spike/md-01`, `spike/tool-01`, `m0/ux-specs`) | Arul | Being landed as 3 small PRs (BRANCH-CLEAN-002) |

Note: the board on `main` still shows older M0 rows as PROPOSED. Status of M0-11 items above is taken from the session handoff. Iniya should confirm each against the repository.

## 4. Milestones M1 to M8

Order follows the blueprint. Each section: goal, epics with IDs, exit criteria, risks, dependencies, owner decisions.

### M1 Native shell and first document
- **Goal:** open a folder, create, edit, save and reopen ordinary Markdown. Repo stays clean.
- **Epics:**
  - Workspace open, browse, file operations, tabs: FR-WS-001..006; AC-WORK-001..003, 007, 016; backlog E1-01..06.
  - File safety and state isolation: AC-WORK-004..015 (ISO-001..009); E2-01..07.
  - Markdown engine and basic editor: FR-DOC-001..004, FR-EXP-001..002; AC-DOC-001..003, 005..010, AC-IO-003, AC-DIAG-004; E3-01..07.
  - Autosave and recovery (shared with M2): FR-WS-005; AC-DOC-010, AC-NFR-004.
- **Exit criteria:** relevant AC-WORK and AC-DOC pass; AC-WORK-008..015 pass; round-trip corpus passes; app-only actions do not dirty Git; save errors and external edits cause no silent data loss; VoiceOver and keyboard pass.
- **Risks:** parser conditions 1 to 5 (`Spikes/SPK-MD/PARSER-AUDIT.md`); editor surface (TD-003); save and conflict handling (ADR-006, N1-SAVE); Mac-only behavior (bookmarks, coordination) only tested on hosted runners; gate runs about 26 to 30 min.
- **Depends on:** M0 exit and owner go (D-01).
- **Owner decisions:** allow bare `@rpath` in DYLIB_INSTALL_NAME_BASE (reviewers recommend yes); approve the Markdown profile; approve the FR-WS-006 AC wording.

### M2 Reliable visual document editing
- **Goal:** everyday formatting without Markdown syntax.
- **Epics:** tables, images, assets: FR-DOC-005, 007; AC-DOC-004. Outline and links: FR-DOC-006, 008 (no AC yet). Recovery and accessibility: FR-WS-005, FR-DOC-001; AC-DOC-001, 002, 010; AC-UX-001..007 (to confirm). Backlog E4.
- **Exit criteria:** document screen spec met; untouched source preserved; undo/redo, crash recovery, conflicts pass; screenshot and interactive design review.
- **Risks:** WYSIWYG against exact source preservation; undo ownership (LEAD-002).
- **Depends on:** M1.
- **Owner decisions:** approve new AC for FR-DOC-006 and FR-DOC-008; editor ADR if held.

### M3 Mermaid diagrams
- **Goal:** create, view and edit flowcharts stored as Mermaid fences.
- **Epics:** FR-DIAG-001..003; AC-DIAG-001..008; FR-DIAG-007, AC-SVG-005 (shared with M4); FR-DIAG-004 (scope to confirm). Backlog E5.
- **Exit criteria:** round-trip and GitHub compatibility pass; unsupported syntax preserved; keyboard and accessibility reviewed; restrictive renderer configuration.
- **Risks:** Mermaid JS inside WKWebView security; SPK-MMD not done.
- **Depends on:** M1, M2 (editor), fixtures.
- **Owner decisions:** renderer and dependency approval (TD-006, D-18); FR-DIAG-004 scope and AC.

### M4 SVG and asset editing
- **Goal:** import, preview and edit safe SVG.
- **Epics:** FR-DIAG-005, 006; AC-SVG-001, 003, 004; AC-SVG-002 and AC-SEC-001 (cross-cutting). Asset browser and broken-reference diagnostics (E6; scope to confirm).
- **Exit criteria:** security corpus passes; supported constructs round-trip; unsupported nodes kept; external resources and active content controlled.
- **Risks:** hostile SVG; native or embedded canvas choice.
- **Depends on:** M2 (assets), SPK-SVG-01.
- **Owner decisions:** sanitizer and editable subset (TD-008); editing surface (TD-009).

### M5 AI assistant and agents
- **Goal:** AI that creates, changes and reviews documents with reviewable, reversible changes.
- **Epics:** providers and keys: FR-AI-001, 005, 006; AC-AI-001, 002, 004..006, AC-SEC-004. Context, typed tools, review: FR-AI-002..004; AC-AI-003, 007..011. Agents, skills, generation, review: FR-AI-007..009 (no AC yet). Security: AC-AI-012, 013, AC-SEC-002, 003. Backlog E7.
- **Exit criteria:** AC-AI suite passes with mocks; no live provider in commits; secrets never in logs, workspace or terminal env; edits schema-validated; remote sending explicit.
- **Risks:** prompt injection; silent local-to-remote fallback; SPK-AI-01 not done.
- **Depends on:** M1 to M3 (document and diagram operations, change review).
- **Owner decisions:** which providers first (D-20); approve ACs for FR-AI-007..009; revisit the classic bot token before provider keys (SEC-R1).

### M6 Integrated terminal
- **Goal:** real PTY shells and TUIs in the workspace.
- **Epics:** PTY and sessions: FR-TERM-000..006; AC-TERM-001, 003..006. Profiles, search, placement, exit: FR-TERM-008..012; AC-TERM-002, 007, 008, 014, 015. Separation from AI and security: FR-TERM-007; AC-TERM-009..013, 016..018. Backlog E8.
- **Exit criteria:** AC-TERM-001..015 pass; fake TUI tests in CI; resize, alternate screen, keyboard pass; sessions independent of document selection; security behavior explicit.
- **Risks:** sandbox against shell freedom (ADR-005); TUI correctness.
- **Depends on:** M1; best after M5 for the AI approval boundary.
- **Owner decisions:** renderer and PTY (TD-010, D-18); confirm unsandboxed boundary; confirm terminal permission defaults.

### M7 Git, search, export
- **Goal:** Git status and diff, search, PDF and DOCX.
- **Epics:** FR-WS-007, AC-IO-001; FR-WS-008 (no AC yet); FR-EXP-003..005, AC-IO-004, AC-IO-005 (FR-EXP-005 no AC yet). Backlog E9 (first half).
- **Exit criteria:** accurate Git state; no config changes without consent; search works after index rebuild; export fidelity measured; no app state in workspace.
- **Risks:** DOCX fidelity; index cost.
- **Depends on:** M1, M2.
- **Owner decisions:** approve ACs for FR-WS-008, FR-EXP-005; DOCX go or no-go (TD-018).

### M8 Beta and release hardening
- **Goal:** accessibility, performance, recovery, packaging, release evidence.
- **Epics:** REL-GATE-001; AC-REL-001..004, AC-SEC-005; cross-cutting REL, PERF, A11Y, SEC, PORT; packaging, signing, notarization, update (E9 second half, TD-016). PERF-001 has no AC yet.
- **Exit criteria:** full release gate; no open P0 or P1; security, integrity, privacy resolved; human design review; install, update, first run, uninstall validated.
- **Risks:** unsigned builds if no paid account; no performance threshold yet.
- **Depends on:** M1 to M7.
- **Owner decisions:** signed-artifact distribution-evidence policy; paid Apple Developer Program or not (D-07b against ADR-005); licence (D-10); update strategy; telemetry policy; human design approval.

## 5. Human approval gates on the timeline

Gates from blueprint section 9. Where they likely fall:
- **Now (M0):** ADR-005, 006, 008; editor ADR or hold; go/no-go to M1 (D-01).
- **M1:** any file-format or portability change; any app-state-in-workspace idea (never); new dependencies (parser vendoring already approved, DR-K8).
- **Start of each milestone:** new or changed acceptance criteria (REQGAP-002 list).
- **M3 to M4:** new dependencies (Mermaid, SVG tools); destructive transforms.
- **M5:** provider data-sharing defaults; credential handling; AI permission defaults.
- **M6:** terminal permission defaults; sandbox trust boundary.
- **M7:** DOCX decision.
- **M8:** distribution evidence, signing, licence, known defects accepted, native UX departures, design approval.
- **Any time:** accepting a known data-loss, security, privacy or accessibility defect.

## 6. What you will be able to do

- **M0:** nothing new for users. The team can build and test safely.
- **M1:** open a folder, create and edit a Markdown file with headings, bold and lists, save, close, reopen. Git stays clean.
- **M2:** format with a toolbar, use an outline, add tables, links and images, and recover after a crash.
- **M3:** insert a flowchart and edit it visually; it still renders on GitHub.
- **M4:** add an SVG picture and edit shapes and text safely.
- **M5:** connect your own AI, ask for changes, review a diff, accept or reject, undo.
- **M6:** run a real terminal and TUI tools in your folder.
- **M7:** see Git status, search everything, export PDF and Word.
- **M8:** install a trusted, accessible, fast build and update it.

## 7. Open questions for the owner

Open owner decisions found: 29 (listed per milestone in the JSON; some are "to confirm"): M0 6, M1 3, M2 2, M3 2, M4 2, M5 3, M6 3, M7 2, M8 6 (the JSON count per milestone is authoritative).

1. Go for M1 once M0 exit evidence is complete (D-01)?
2. Will you pay for the Apple Developer Program? ADR-005 assumes Developer ID and notarization. D-07b says free account and unsigned builds. These conflict for release.
3. Which AI providers first (D-20)?
4. DOCX export in or out of the first release (TD-018)?
5. Mermaid types beyond flowchart (FR-DIAG-004) in the first release?
6. Which licence, and when (D-10)?
7. Will you approve the new acceptance criteria at the start of each milestone (FR-WS-006, FR-DOC-006/008, FR-AI-007..009, FR-WS-008, FR-EXP-005)?
8. Set the signed-artifact distribution-evidence policy before M8?
9. Is macOS 26 on Apple Silicon only (D-05) final for release?

## 8. Could not trace or to confirm

- Milestone sizing uses the unapproved `milestone` field in `spec/requirements.toml`.
- Backlog counts for E4 to E9 are my phrase counts.
- Status of M0-11b, d, f, g, i, M0-18, M0-19: taken from the handoff. No evidence on `main`; the `Spikes/` folder is not on `main`.
- AC-UX-001..007 and AC-NFR-001..005 timing: no milestone in the specs; I mapped them as cross-cutting.
- M4 asset browser and diagnostics: in the roadmap but no requirement ID.
- D-09(b) and D-09(c): the log shows "OPEN" and a later bot-account decision; to confirm.
- ADR-005, 006, 008 acceptance: no owner answer found beyond working assumptions.
