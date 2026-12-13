# M0-01 — Product Requirements and Roadmap Readiness Audit

**Author:** Kaviya (Product Manager)
**Date:** 2026-12-06
**Repo state audited:** branch `main`, HEAD `6a7e07a`, documentation-only (no source, no `.github/`, no Xcode project)
**Task status recommendation:** IN REVIEW. This report is evidence for M0-01, but I do not mark it DONE. Arul and the human product owner must review it first.
**Edits to existing files:** none. Every proposed change below is only a proposal.

Finding classes used: **CER** = Confirmed existing requirement; **TR** = Technical recommendation; **PPC** = Proposed product change requiring human approval; **DD** = Deferred decision.
Severity: **P0** blocks safe M0 progress or M1 entry; **P1** must be resolved before the affected milestone; **P2** hygiene.

Files read in full: CLAUDE.md, README, HANDOFF_INDEX, all CHANGELOGs, all of `product/`, `implementation/` (Blueprint, Roadmap, Backlog, Open Decisions, Quality Plan), acceptance spec and governance, test mapping, `qa/`, `project/`, ADR-001 to ADR-004, Architecture Overview, UX spec, screen inventory, all 7 screen specs, Brand, and the charter (sections 1 to 12). I only grepped or skimmed the following. Treat their coverage as lower confidence:
- TECHNOLOGY_STRATEGY
- REPOSITORY_STRUCTURE
- KICKOFF_PROMPT
- AGENT_OPERATING_MODEL
- DESIGN_SYSTEM
- the `execution/` documents
- the CI workflow template

---

## 1. Executive summary

**Verdict:** the handoff is strong on invariants (ordinary files, workspace cleanliness, AI review, terminal security). It is **not yet a traceable, milestone-mapped product baseline**. M0 spikes can start now. M0 cannot exit, and M1 cannot be planned to task level, until PM-01 to PM-09 are resolved.

| Measure | Count |
|---|---|
| Prioritised PRD requirement bullets (P0/P1/P2) | 55 (26 / 23 / 6) |
| Unprioritised normative bullets (NFR, terminal trust and interop, workspace cleanliness, quality metrics) | 56 |
| Requirement IDs that exist | **0** |
| Acceptance criteria | 92, with no priority, requirement link or milestone on any of them |
| Prioritised requirements: covered / partial / gap / P2 deferred | 25 / 13 / 11 / 6 (see Appendix A) |
| UX screens specified vs inventoried | 7 of 19 (6 of the 12 missing screens are P0) |
| Findings | 26 (P0: 9, P1: 14, P2: 3) |
| Decisions needing the human product owner | 15 (Section 6; HD-03 is reserved and merged into HD-02) |

**Top 5 findings:**
1. **PM-01 and PM-05:** No requirement IDs exist, and no AC carries a requirement link, priority or milestone. `ACCEPTANCE_GOVERNANCE.md` §3 requires all three, so the quality gate (M0-09) has nothing to validate.
2. **PM-03 and PM-04:** Three planning vocabularies (Release 0 to 3, M0 to M8, P0 to P2) are never mapped to each other. The first-release boundary is undefined. The P0 terminal appears in no Scope release.
3. **PM-02:** The "approved" status of the spec set is ambiguous. PRD v0.2 is a "baseline for discovery", the AC spec is "v0.1 ... thresholds TBD", and ADR-001 to 003 are Proposed. My authority limits depend on what is approved.
4. **PM-07:** AC-DOC-010 cites a "documented autosave policy" that does not exist. Whether autosave writes to the user's file or only to an external recovery store drives Git cleanliness, diff stability and conflict handling.
5. **PM-08 and PM-09:** M0 exit gates omit P0 decisions (TD-005, TD-013, TD-015, TD-019). The CI task is sequenced before the Xcode project exists. P0 TD-015 (sandbox) depends on P1 TD-016 (distribution). The product and bundle identity is still "Visual Documentation".

---

## 2. Findings

### P0

#### PM-01 — No stable requirement IDs exist (P0, CER + TR)
- **Evidence:**
  - `ACCEPTANCE_GOVERNANCE.md:26-34`: "Every normative requirement must have a stable unique ID: `FR-...`, `NFR-...`, `UX-...`, `SEC-...`, `COMP-...`, `REL-...`". Line 34: "Every acceptance criterion must have a stable `AC-...` ID and map to one or more requirement IDs."
  - `PRODUCT_REQUIREMENTS.md` has none: only `P0/P1/P2:` bullets.
  - `qa/TRACEABILITY_MATRIX.md:3-14` maps "areas" ("FR workspace", "FR editor"), not IDs.
  - The `UX-` namespace is overloaded: screen IDs (`UX-01`…`UX-19`), the governance "UX-... interaction requirement", and `AC-UX-001…007`.
- **Problem:** Traceability cannot be validated (ENG-BOOT-003). "No orphan acceptance criteria" (governance line 41) is vacuously unprovable.
- **Recommendation (TR):** Create a sidecar machine-readable requirements catalog (task M0-14) with the ID scheme and register in Appendix A. This does not edit PRD wording. Rename the interaction-requirement prefix in the catalog to `UXR-` to avoid colliding with screen IDs. Adding IDs inline in the PRD later is a mechanical edit but still needs product-owner sign-off.

#### PM-02 — Approval status of the specification baseline is ambiguous (P0, PPC for governance, HD-01)
- **Evidence:**
  - `CLAUDE.md` calls `product/ ux/ architecture/ acceptance/ ...` "the approved product handoff".
  - `PRODUCT_REQUIREMENTS.md:3-4`: "Version: 0.2 / Status: Baseline for discovery and implementation planning".
  - `ACCEPTANCE_SPECIFICATION.md:3-4`: "Version: 0.1 / Status: Normative baseline; thresholds marked TBD require benchmark/prototype approval".
  - `ARCHITECTURE_OVERVIEW.md:3`: "Proposed architecture". ADR-001/002/003 line 3: "Status: Proposed". ADR-004 line 3: "Accepted".
  - `DECISION_LOG.md:15-23` records team and brand decisions only. It has no entry accepting ADR-004 or approving the PRD, UX, or acceptance baselines.
  - `TEAM_BOARD.md:49-51`: "Decisions awaiting human approval: None recorded yet."
- **Problem:** My authority ("within existing approved requirements") and the "acceptance criteria are immutable" invariant both depend on knowing what is approved. A tester cannot tell whether AC wording is frozen.
- **Proposal — PROPOSED — HUMAN APPROVAL REQUIRED:** Record in `DECISION_LOG.md` an explicit baseline approval. Suggested wording: "SPEC-BASELINE-001: PRD v0.2 priorities and requirement text, UX spec v0.1 with seven screen specs, AC spec v0.1 (AC-*), and ADR-004 are the approved baseline. ADR-001 to 003 remain Proposed. TBD thresholds remain open." Affected: all IDs. Consequence: it freezes AC wording, so any later change goes through the §7 change workflow. If the owner would rather refine first, then PM-03/05/06/16 should be resolved before approval.

#### PM-03 — Three planning vocabularies are unmapped; first-release boundary undefined (P0, PPC, HD-02)
- **Evidence:**
  - `PRODUCT_REQUIREMENTS.md:59`: "P0 = release-blocking foundation; P1 = first usable release; P2 = later enhancement."
  - `PRODUCT_SCOPE_AND_PRIORITIES.md:16-25`: Release 1 "First useful Mac application". Lines 27-35: Release 2 contains "Git integration", "PDF and DOCX export", "Skills and agent workflows", "More Mermaid diagram types". Line 25: Release 1 includes "basic search".
  - PRD marks the following P1: Git status (line 69), PDF (108), DOCX (109), agent/skill registry (100), sequence/ER/state/class/mind-map diagrams (87), search (68).
  - `DELIVERY_ROADMAP.md:123-129`: Git, PDF and DOCX are M7, before M8 "Beta and release hardening" (line 131). Search is also M7, but Scope puts "basic search" in Release 1.
  - Release 0 to 3 appear only in the Scope doc. M0 to M8 appear only in the Blueprint and Roadmap. Neither document references the other.
- **Problem:** PRD says P1 equals the first usable release, but Scope puts P1 items in Release 2. The Roadmap puts them before the only release gate (M8). Nobody can say what ships first, or whether anything is a release blocker.
- **Proposal (PPC) — PROPOSED — HUMAN APPROVAL REQUIRED:**
  - Option A: one first release after M8. It contains all P0 and P1, and Scope "Release 2" shrinks to the P2 items. This matches the PRD and Roadmap as written.
  - Option B: Release 1 = M0 to M6 plus search pulled forward (basic, rebuildable index). Release 2 = Git, PDF and DOCX, skills, other Mermaid types. Re-tier PRD bullets P1 into P1a (R1) and P1b (R2). M7 splits into M7a (search) and M7b (Git/export). Each release has its own hardening gate. This follows Scope's prioritisation rule (line 47: narrow polished workflow first).
  - **My recommendation is B**, because it ships the highest-value journey sooner. The cost is that re-tiering P1 is a priority change only the owner can make.
- **Suggested wording to add to Scope:** a "Release to milestone to priority" table. The mapping is mine, to be confirmed. Affected: FR-WS-007/008, FR-EXP-003/004, FR-AI-007, FR-DIAG-004, and M7/M8 exit gates.

#### PM-04 — The P0 integrated terminal is absent from every Scope release (P0, PPC, HD-02)
- **Evidence:**
  - `PRODUCT_REQUIREMENTS.md:184-190`: seven terminal bullets are marked "P0".
  - The `CLAUDE.md` invariant says "The integrated terminal is a real PTY-backed terminal".
  - `PRODUCT_SCOPE_AND_PRIORITIES.md` lines 16-43: the word "terminal" appears in none of Release 0 to 3.
  - Roadmap M6 includes it (`DELIVERY_ROADMAP.md:112-121`).
- **Problem:** A "release-blocking" requirement has no scheduled release.
- **Proposal:** Add "Integrated PTY-backed terminal (PRD §6A P0)" to Release 1 scope. Affected: FR-TERM-001…007, AC-TERM-001…015. Consequence: Release 1 grows by an entire subsystem (M6). That strengthens the case for Option B in PM-03 and for a timebox on M6.

#### PM-05 — The acceptance spec has no priority, requirement link, or milestone (P0, CER)
- **Evidence:**
  - 92 `### AC-` headings (`ACCEPTANCE_SPECIFICATION.md`). None carries a priority or requirement reference.
  - `QUALITY_ENGINEERING_PLAN.md:10-12` requires the catalog to hold "stable IDs, source location and priority".
  - `TEST_MAPPING_AND_COVERAGE.md:54`: "100% of P0 acceptance criteria must map to automated tests". That rule cannot be applied when no AC is classified.
  - `ACCEPTANCE_SPECIFICATION.md:3-4` plus `AC-NFR-002/003`: numeric thresholds are TBD.
- **Recommendation (TR):** Keep AC wording untouched. Put priority, requirement link, target milestone, gate profile and automatable? in the machine-readable catalog (M0-14, M0-07). Iniya validates testability. Priority is derived mechanically from the linked requirement (highest wins), so no AC wording changes. Any AC whose derived priority looks wrong goes to the owner.

#### PM-06 — Requirement-to-AC coverage gaps (P0, CER; new ACs are PPC)
- **Evidence:** Appendix A (prioritised) and Appendix B (cross-cutting). Of 55 prioritised requirements, 11 have no AC and 13 are only partly covered. Cross-cutting: 11 gaps and 7 partials.
- **P0 gaps** (no AC): tabs (`PRD:65`), distinguishing terminal from built-in AI (`PRD:190`).
- **P0 partials:**
  - browse (63)
  - autosave "visible save state" (66)
  - copy/paste and native conventions (74)
  - "deterministic" round-trip (75)
  - "typed tools and structured outputs" (96)
  - GitHub profile "validation" (107)
- **Proposal — PROPOSED — HUMAN APPROVAL REQUIRED.** Draft new ACs for the P0 gaps. Wording is a draft for the owner and Iniya, not a fait accompli:
  - **AC-WORK-016 (tabs):** "Given multiple documents are open, when the user switches between them, then each document retains its selection, scroll position and unsaved edits." (source: `UX-03:18`)
  - **AC-WORK-017 (save state):** "Given a document is open, the editor shows whether it is saved, has unsaved changes, is saving, or failed to save, and this state is exposed to VoiceOver."
  - **AC-AI-014 (typed ops):** "Given an AI-initiated document change, it is expressed as typed operations validated against a schema before it is applied; free-form string replacement of a document is rejected."
  - **AC-TERM-016 (distinct from AI):** "Terminal sessions and built-in AI agent activity are visually and programmatically distinguishable (labels and VoiceOver)." (source: `UX-19:64`)
  - **AC-IO-006 (GitHub profile validation):** "Given a saved document, the application reports constructs outside the declared GitHub-compatible profile without modifying the file."
- **Consequences:** The new ACs add test work to M1 (tabs, save state), M5 and M6. P1 gap ACs are drafted when their milestone is planned (M2 onward).

#### PM-07 — "Documented autosave policy" does not exist (P0, PPC, HD-05)
- **Evidence:**
  - `ACCEPTANCE_SPECIFICATION.md:60-61` (AC-DOC-010): "Edits are persisted according to the documented autosave policy."
  - A grep for "autosave" finds no policy document anywhere.
  - `PRD:66`: "P0: Autosave with visible save state and crash recovery."
  - `PRD:118` (NFR): "Autosave must not overwrite externally modified files without conflict handling."
  - ADR-004 line 62: "Recovery data belongs in the external application support area."
  - Roadmap M1 scope says "Save, undo/redo, and dirty-state indicators". M2 says "recovery backed by external app state".
- **Problem:** The core data-integrity behaviour is unspecified. Two incompatible models exist:
  - **(1) Write-through.** Autosave writes the user's `.md` file every N seconds. This is simple, but it continuously dirties Git, which fights AC-WORK-009 and IO-002 spirit. It also raises the external-conflict surface.
  - **(2) Shadow recovery.** Autosave goes only to an external recovery store, and the user's file is written on explicit save or an app-defined checkpoint. This is cleaner for Git and matches ADR-004. But it requires "unsaved changes" semantics and a recovery UX (UX-17, unspecced), and it changes what "autosave" means to a Mac user.
- **Recommendation:** Option 2 plus explicit save with a visible dirty state (TextEdit-style) is the safest reading of ADR-004. Decision with the owner (HD-05). M1 exit cannot be judged until it is settled. Moving the "Autosave" half of the P0 from M2 to M1 is part of this.

#### PM-08 — M0 exit criteria are incomplete and partly untestable (P0, TR; HD where flagged)
Current text: `DELIVERY_ROADMAP.md:35-42`. Defects:
1. **TD register gaps:** line 41 lists ADRs for "minimum OS/toolchain, rich editor, Markdown persistence, terminal renderer, Mermaid renderer and SVG strategy". It omits P0 decisions TD-005 save/coordination strategy (`OPEN_TECHNICAL_DECISIONS.md:23`), TD-013 AI transport (line 32), TD-015 sandbox/entitlements (line 34), TD-019 runner/Xcode (line 77), and TD-007 first Mermaid editing model (line 26). TD-005 and TD-015 are prerequisites of M1.
2. **Dialect gap:** the Markdown dialect and GitHub profile are not an exit item, although AC-DOC-003 and AC-DIAG-004 both reference a "declared ... profile", and backlog E3-01 needs an "Approved dialect". PRD §9 line 166 lists it as an open question.
3. **Circular gate:** "App builds and launches on selected supported macOS version" (line 36) needs TD-001, which is human-approved, to be decided before the spikes run. See PM-09.
4. **Timing gap:** "Runtime app features create no persistent app-managed workspace artifacts" (line 42) cannot be evidenced in M0, since no runtime features exist. Restate as: "the AC-WORK-008…015 harness exists, runs against the spike app, and fails when a deliberate violation is injected."
5. **Missing macOS CI:** "CI independently enforces required checks" (line 39) does not say a macOS Xcode run on the exact SHA is a required check. That is a P0 prerequisite elsewhere (`QUALITY_ENGINEERING_PLAN.md:152`: "All ENG-GHA criteria are required before M1 feature work can proceed").
6. **Missing human gate:** `IMPLEMENTATION_BLUEPRINT.md:169` and `CLAUDE_CODE_KICKOFF_PROMPT.md:152` require approval before moving to product feature development. It is not a Roadmap exit gate.
7. **No performance and fixture gate:** AC-NFR-002/003 need approved fixtures before budgets can be set. This is not an M0 item.
8. **No timebox:** 12 workstreams (`DELIVERY_ROADMAP.md:21-33`) and "estimates intentionally omitted" (line 4). Risk: M0 never closes.

**Proposed M0 exit gates** (TR, within PM authority except where marked). All of these are additions to the existing seven gates; none removes one:
- **G1** (existing) Build and launch on the macOS target approved in HD-07.
- **G2** (clarified) Deliberately failing test blocks commit (ENG-BOOT-004), and passing permits it.
- **G3** (clarified) A required GitHub-hosted macOS check ran green on the exact commit SHA with the xcresult artifact (ENG-GHA-001…003, 005…007). Branch protection (ENG-GHA-004) is evidenced. Needs a GitHub plan that supports it; unverified (see Cross-team challenges).
- **G4** (existing) Acceptance IDs and the requirements catalog validate, with zero orphans, duplicates or stale paths.
- **G5** (extended) Spike reports plus accepted or explicitly held ADRs for TD-001, 002, 003, 004, 005, 006, 007, 008, 010, 013, 015 and 019.
- **G6** (new, HD-10) The Markdown dialect/GitHub profile is approved.
- **G7** (clarified) State-isolation harness (AC-WORK-008…015) demonstrably fails on an injected violation.
- **G8** (new) Fixture and benchmark corpus are committed and approved (small/medium/large documents and diagrams, hostile SVG, deterministic TUI fixture).
- **G9** (new) M1 task backlog is written with requirement/AC IDs, owners and file ownership.
- **G10** (new) Human go/no-go recorded in `DECISION_LOG.md`.

#### PM-09 — Decision ordering and project-identity blockers for M0 CI and shell (P0, TR + PPC, HD-07, HD-09)
- **Evidence:**
  - `TEAM_BOARD.md:39-40` M0-09/M0-10 (gate and CI) depend only on M0-08. But the macOS workflow needs an Xcode project and scheme (`CHANGELOG_v0.9.md:16`: "The Xcode project and scheme do not yet exist"), which only arises from the shell spike inside M0-11. M0-10 therefore needs M0-11's Xcode bootstrap as a predecessor, so M0-10 and M0-11 are in a cycle as drawn.
  - TD-001 (min macOS) and TD-020 (Intel/Apple Silicon support, listed P1 at `OPEN_TECHNICAL_DECISIONS.md:78`) determine the runner matrix. TD-019 (P0, line 77) depends on them. `execution/GITHUB_MACOS_RUNNER_STRATEGY.md:54-55` says an Intel job only if "part of the product's accepted support policy".
  - **Priority inversion:** TD-015 sandbox strategy is P0 (line 34), but its input, the distribution model (App Store vs direct), is TD-016, P1 (line 35). `OPEN_TECHNICAL_DECISIONS.md:67` itself warns of the tension. TD-015 cannot be settled before TD-016.
  - ADR-004 line 30: "`<bundle-id>` is the real application bundle identifier selected before implementation". No bundle ID has been selected.
  - `REPOSITORY_STRUCTURE.md:26` proposes `VisualDocumentation.xcodeproj`, and line 9 a `visual-documentation/` root. The approved name is IYAL (`HANDOFF_INDEX.md:3`, `DECISION_LOG.md:23`).
- **Recommendation:**
  - Raise TD-016 to P0, or decide it together with TD-015 (TR; changing a TD priority is arguably PPC, so owner confirms).
  - Ask the owner now for the minimum macOS target, Intel yes/no, and the distribution intent (HD-07), plus the Xcode project name and bundle identifier policy (HD-09).
  - Insert M0-17 (Xcode and CI bootstrap) before M0-10 (see Section 7).

### P1

#### PM-10 — Version and product-name drift (P1, TR; identity items are PPC)
| Where | What it says | Problem |
|---|---|---|
| `README.md:49` | "evolved through v0.9" | CHANGELOG v1.0 exists; README has no v1.0 section |
| `HANDOFF_INDEX.md:17` | "evolved through v0.5" | Index also lacks v0.6 to v1.0 sections |
| `TEAM_BOARD.md:5` | "Baseline: Product Handoff v0.7" | Stale |
| `TEAM_BOARD.md:31` | "audit the full v0.5 handoff" | Stale |
| `SESSION_HANDOFF.md:9` | "v0.7 is the current handoff package; v0.5 remains the implementation-blueprint baseline" | Contradicts v1.0 |
| `IMPLEMENTATION_BLUEPRINT.md:4-5` | "0.5" and "Specification baseline: Product Handoff v0.4" | Blueprint cites a v0.4 baseline that has no changelog |
| `IMPLEMENTATION_BACKLOG.md:9` | "Import/pin v0.4 product specification" | Same |
| `CLOUD_SESSION_START.md:6` | "Extract Product Handoff v0.8" | Stale |
| `CHANGELOG_v1.0.md:16` | "Updated top-level entry points and Claude Code instructions to use the approved product name" | Not fully true (below) |
| Missing | CHANGELOG v0.1 to v0.5 | No history for the baseline the blueprint cites |
| Per-document versions | PRD 0.2, UX 0.1, AC 0.1, Blueprint 0.5 | No map from package version to document versions |

Name drift ("Visual Documentation" instead of IYAL): `TEAM_BOARD.md:1`, `TEAM_CHARTER.md:3,6`, `START_TEAM_PROMPT.md:1,7`, `IMPLEMENTATION_BLUEPRINT.md:3`, `CLAUDE_CODE_KICKOFF_PROMPT.md:25`, `REPOSITORY_STRUCTURE.md:9,26-29`, and the `.claude/agents/*.md` definitions (these are also uncommitted local modifications per git status).
- **Recommendation (TR):** one `VERSION`/baseline statement (suggest a short table in `project/` mapping handoff version to document versions). Sweep the stale references. Not a requirement change. The identity items (Xcode name, bundle ID) go through HD-09.
- **Consequence:** low risk, but creating `VisualDocumentation.xcodeproj` under the old name would be costly to unwind.

#### PM-11 — Product positioning drift: PRD and Vision vs Brand (P1, DD/PPC, HD-08)
- **Evidence:**
  - `BRAND_IDENTITY.md:15`: "It is not positioned merely as a Markdown editor, diagramming utility ... Writing and ideation are the centre of the experience". Tagline "Think. Explore. Express." (line 28).
  - PRD §1 line 9: "visual documentation application". PRD personas (lines 33-43) are engineering lead, technical writer and knowledge worker. `PRODUCT_VISION.md:47-52`: "Initial focus: Software engineers ... architects".
  - No requirement addresses "ideation": no brainstorming, freeform thinking surface or connection-making. Mind maps are P1 (`PRD:87`) with no milestone.
- **Problem:** The brand promises something the requirements do not describe. This is a scope question, not a copy edit.
- **Recommendation:** The owner decides whether "ideation" implies any new scope, or whether it is a positioning layer on the existing scope. I recommend the latter for M0 to M6: no new requirements; PRD §1 wording to be re-aligned, listed as PPC. Revisit before M3 (diagram scope) when mind maps could become relevant.
- **Suggested wording (PPC) for PRD §1:** "Create a Mac-first, local-first space for writing, ideation and visual expression, where people write with a rich WYSIWYG editor, shape ideas as diagrams through direct manipulation, and collaborate with AI, while their content stays in ordinary Markdown, Mermaid, SVG and asset files." Affected: PRD §1, PRD §2 goals (unchanged otherwise).

#### PM-12 — Only 7 of 19 screens are specified; 6 missing screens are P0 (P1, CER)
- **Evidence:** `SCREEN_INVENTORY.md:3` ("Every screen must have a dedicated specification") and rows 7-24 and 42. Specs exist only for UX-01, 03, 04, 07, 09, 10, 19 (`ux/screens/`).
- **Missing P0:** UX-02 Home/recents, UX-05 Outline, UX-06 Insert/command palette, UX-08 Diagram inspector, UX-12 Provider/model settings, UX-17 Recovery and conflict resolution.
- **Missing P1:** UX-11, 13, 14, 15, 16, 18. `TRACEABILITY_MATRIX.md:9` says "SVG screen pending".
- **Needed by:** UX-02 and UX-17 for M1 (AC-WORK-006, AC-DOC-010, recent/relink). UX-05 and UX-06 for M2. UX-08 for M3. UX-12 for M5. The existing specs also lack the required per-screen state lists from `SCREEN_INVENTORY.md:26-40` (e.g., the UX-04 spec has no Loading, Disabled, Narrow or Reduced motion states).
- **Recommendation:** Nila's M0-02 should produce a screen-spec schedule keyed to milestones, starting with UX-17 and UX-02.

#### PM-13 — Priority and scope inconsistencies across documents (P1, mixed)
| # | Item A | Item B | Class |
|---|---|---|---|
| a | `PRD:67` "P1: Recent and pinned" | `SCREEN_INVENTORY.md:9` UX-02 Home/recents "P0"; Roadmap M1 scope (line 51) "Workspace open/recent/relink" | PPC. Proposed: split into "recent workspaces and relink" P0 (relink is needed by AC-WORK-012) and "pinned" P1 |
| b | `PRD:78` "P1: Document outline" | UX-05 "P0" (inventory line 11); outline in M2 | PPC. Proposed: UX-05 to P1, or PRD to P0 |
| c | UX-06 command palette "P0" | No PRD requirement; `UX_SPECIFICATION.md:110` "Provide a command palette" | PPC. Needs a requirement ID and priority |
| d | `PRD:109` DOCX "P1", AC-IO-005 unconditional | Roadmap line 126 "DOCX export if quality meets need"; TD-018 priority P2 (`OPEN_TECHNICAL_DECISIONS.md:37`) | PPC/TR. DOCX is optional in the Roadmap and mandatory in the PRD/AC. Owner to confirm |
| e | `PRD:89` "P1: Basic SVG visual editing" | Scope line 22 "limited visual editing if the spike is successful"; TD-009 P1 | PPC. Conditional vs committed |
| f | PRD §6A P0 vs P1 split for terminal | Roadmap line 121 requires "AC-TERM-001…015" all pass. AC-TERM-007 (detach), -008 (profiles), -015 (clipboard/search) map to P1 requirements (`PRD:191,193,195`) | TR. Gate stays strict unless owner downgrades |
| g | PRD §9 / local models `PRD:99` "P1: Local model integration" | AC-AI-004/005 and `CLAUDE.md` invariant "Local model requests must not silently fall back to remote" | Consistent as invariant. But M5 exit mixes P0 and P1 |
| h | Scope line 29 "More Mermaid diagram types" (R2) | PRD line 87 P1 | See PM-03 |

#### PM-14 — M1 scope and exit gate need tightening (P1, TR)
- **Evidence:** `DELIVERY_ROADMAP.md:44-66`.
  - The user outcome (line 47) says "close the app and reopen it. ... the repository remains clean except for the user-created file".
  - Exit gate line 61 says "Relevant AC-WORK and AC-DOC criteria pass". "Relevant" is undefined.
  - Line 62 requires AC-WORK-008…015. But AC-WORK-009 (`ACCEPTANCE_SPECIFICATION.md:288-289`) includes "builds indexes ... uses the built-in AI assistant, and opens/closes terminal sessions". None of these exist in M1. AC-WORK-011 ("derived indexes") has little derived state in M1 beyond the workspace registry.
  - Autosave and crash recovery (P0, AC-DOC-010, AC-NFR-004) is not in the M1 scope list, which has only "Save ... dirty-state indicators". M2 (line 74) has "recovery backed by external app state".
  - "Tabs" appears in M1 but no AC exists (PM-06).
  - UX-17 (conflict/recovery) is required for AC-WORK-006 in M1, but is unspecced.
- **Recommendation (TR):** Define M1 AC scope explicitly. Draft:
  - AC-WORK-001/002/003/004*, 005*, 006, 007**, 008…015 (*partial; ** limited reference integrity until links exist in M2)
  - AC-DOC-001, 002 (M1 subset: paragraphs, headings, emphasis, lists), 005, 006, 007, 008, 009, 010 (per HD-05)
  - AC-NFR-004; AC-UX-001, 002, 004, 006 (core workflows = M1 journeys)
  - AC-REL-001
  - new AC-WORK-016/017 if approved
  - ENG-BOOT-001…010 and ENG-GHA-001…008
- **Staged applicability (TR for Iniya, no AC wording change):** the AC-WORK-009 test suite is parameterised by subsystem and re-run at M5 (AI), M6 (terminal) and M7 (index/search). Do not claim AC-WORK-009 "passed" for the whole product at M1.

#### PM-15 — Roadmap sequencing risks and unplaced requirements (P1, TR)
1. **M0 is too large.** Governance foundations (workstreams 1-3, cloud-capable) and risk spikes (4-12, many Mac-bound) share one exit. Recommend M0a (foundation + decisions) and M0b (spikes), each with its own exit, so the quality gate does not wait on the spike queue.
2. **Spike code lifecycle** is unspecified: throwaway or promotable? Require spike code under a clearly separated path, never merged into production modules without an ADR.
3. **Unplaced requirements** (in no milestone scope):
   - other Mermaid diagram types (`PRD:87`)
   - SVG connectors and layers (`PRD:89`)
   - captions, callouts, footnotes, math (`PRD:77`)
   - internal links and cross-references (`PRD:80`; M2 says only "links and images with relative paths")
   - pinned items
   - git commit workflow (PRD:69; Roadmap M7 line 126 mentions "status/diff and conflict information", no commit; UX-15 and Architecture §3 do)
   - agent/skill registry details
   - document generation and review (`PRD:101-102`)
   - templates (P2)
4. **AI before terminal, with a cross-dependency:** AC-TERM-010 (no implicit AI shell execution) needs both subsystems and is verifiable only at M6. AC-AI-012 (tool permissions) at M5 can only test document-scope tools. State this in the M5 exit gate so it is not claimed as complete.
5. **File-operation referential integrity (AC-WORK-007) before links exist.** See PM-22.
6. **TD-011 search index** is P1 but the search AC (AC-IO-001) and AC-WORK-011 depend on a rebuildable index. If search moves to Release 1 (Option B), TD-011 becomes pre-M7.
7. **ENG-GHA prerequisites before M1** (`QUALITY_ENGINEERING_PLAN.md:152`) vs `CLAUDE.md`: "before M1 feature implementation can be considered fully gated". These are consistent, but strict reading blocks M1 start until a green required macOS check exists. I recommend we treat G3 as M1 entry.

#### PM-16 — Undefined terms inside acceptance criteria (P1, DD)
AC wording is immutable, so definitions go in a human-approved companion document (proposed new file, M0-15). Each item below is a term in current AC text that has no definition elsewhere.

| AC / source | Undefined term | Needed by | Who defines |
|---|---|---|---|
| AC-DOC-010 (`:61`) | "documented autosave policy" | M1 | HD-05 |
| AC-DOC-003, IO-003 | "declared Markdown compatibility profile" | M0 exit (G6) | HD-10 |
| AC-DIAG-004 | "declared GitHub-supported Mermaid compatibility profile" | M3 | TD-006 |
| AC-DIAG-002 | "supported shapes", "supported edge labels" | M3 | TD-007 / HD-15 |
| AC-AI-001 (`:109`) | "supported providers and models" | M5 (and M0 prototypes) | HD-06 |
| AC-AI-009 (`:133`) | "supported independent changes" | M5 | Nila + Karthik |
| AC-UX-001/002 | "core workflows", "Core controls" | M1 | I propose: core workflows = PRD §5 journeys 1 to 9 |
| AC-UX-006 (`:182`) | "approved compact MacBook ... sizes" (no pixel sizes anywhere; `DESIGN_SYSTEM.md:87` names only) | M1 | Nila |
| AC-NFR-002/003 | "approved ... fixtures", "budgets established through benchmarks" | M2/M3 | Iniya + human (thresholds) |
| AC-TERM-006 (`:253`) | "documented lifecycle policy" (what happens to running sessions on quit) | M6 | HD-11 |
| AC-TERM-010 (`:265`) | "narrowly scoped policy" (what shape may an approval policy take) | M6 | HD-11 |
| AC-IO-005 (`:162`) | "documented fidelity level" | M7 | TD-018 / HD |
| AC-SEC-005 (`:219`) | "license policy" | M0 to M8 | HD-14 |
| AC-WORK-007 (`:28-29`) | "recovery behavior" for delete, "affected references" | M1 | HD-12 |
| ADR-004 line 106 | "symlinked paths (with a defined policy)" | M1 | Karthik + Yazhini |

#### PM-17 — PRD §9 open questions have no owner, decision ID or needed-by milestone (P1, DD; one contradiction)
`PRODUCT_REQUIREMENTS.md:164-173`:

| # | Open question (`PRD` line) | Needed by | Note |
|---|---|---|---|
| 1 | Markdown dialect and extension policy (166) | M0 exit | Linked to TD-004. HD-10 |
| 2 | SVG standalone vs inline (167) | Now | **Contradiction.** Marked open "(recommended: standalone files)", but ADR-002 line 15, `IMPLEMENTATION_BLUEPRINT.md:21`, and AC-SVG-005 treat standalone `.svg` as settled. Proposed: close as decided. PPC (PRD edit), HD-10 |
| 3 | Initial Mermaid types (168) | M3 | Scope, UX-07 and Roadmap all say flowchart first. The flowchart subset is the open part (HD-15) |
| 4 | Continuous canvas vs paginated print preview (169) | M7 | UX spec line 62 says "Continuous, readable canvas by default"; DD |
| 5 | PDF/DOCX fidelity (170) | M7 | DD (TD-018) |
| 6 | Local model strategy (171) | M5 | TD-014, DD |
| 7 | Initial Git depth (172) | M7 | PRD P1 says "status visibility and basic commit workflow"; Roadmap M7 omits commit. HD |
| 8 | Licensing and distribution (173) | LICENSE: before first code commit; distribution: before M1 (PM-09) | HD-07, HD-14. `REPOSITORY_STRUCTURE.md:11-13` lists `LICENSE` and `NOTICE.md` as part of the structure |

#### PM-18 — Privacy default for remote AI and the first supported providers (P1, PPC, HD-06)
- **Evidence:**
  - `PRD:133`: "Default to local processing when configured and available". Line 134: "Require clear consent before transmitting document content to a cloud provider".
  - `UX-01-ONBOARDING.md:17`: privacy choice "local-only / ask before remote transmission / configured cloud provider". Line 8 and AC allow skipping AI setup.
  - AC-AI-006 (`:123-124`): "follows the user's explicit privacy setting".
  - AC-AI-001: "supported providers" (undefined). TD-013 requires "Two provider prototypes".
- **Problem:** What happens if the user never makes an explicit privacy setting, then later configures a provider? What is the default for the onboarding choice? Defaults are human-reserved (charter §3).
- **Recommendation:** Default = no document content leaves the device until the user has (a) configured a specific provider and (b) given consent that names provider and scope. Consent is revocable. Treat as consistent with the existing "remote data transmission is explicit" invariant, but the owner must confirm the default and the list of launch providers.

#### PM-19 — Terminal profiles read from a workspace conflict with the workspace-state rule (P1, PPC, HD-11)
- **Evidence:**
  - `PRD:204`: "Workspace terminal profiles and startup scripts are executable content and must be treated as untrusted until the user approves them." Line 196 (P2): "workspace-specific profiles".
  - ADR-004 line 42: "No automatic project configuration file". Line 46: any portable project config must be "explicitly created/accepted by the user ... optional ... justified by a separate ADR".
  - Roadmap line 118: "launch profiles".
- **Problem:** If profiles live in the workspace, a cloned repository could carry executable terminal config, which is a real attack surface and an ADR-004 exception. If they are app-owned, "workspace profile" means "profile keyed to a workspace in app storage" and the trust rule is mostly moot.
- **Recommendation:** v1 profiles live in app-owned storage only. The app never reads executable configuration from a workspace. This satisfies ADR-004 and removes a class of risk. It narrows a PRD sentence, so it is PPC.
- **Suggested wording:** "Terminal launch profiles are stored in application-owned storage. Profiles are never loaded from workspace contents." Affected: PRD:196, 204, AC-TERM-008, UX-19 line 40 ("Workspace launch profiles are executable configuration and require user trust/approval").

#### PM-20 — Board and process problems for M0 (P1, TR)
1. **Two owners per task** on M0-09, M0-10 and M0-11 (`TEAM_BOARD.md:39-41`). `CLAUDE.md` requires "a named owner". Recommend one accountable owner per task, with contributors listed.
2. **Independence:** Iniya co-implements the gate (M0-09) and verifies it (M0-13). `ENG-TEAM-004` requires acceptance verification independent from implementation. I recommend Arul (or Karthik) implements; Iniya writes the tests of the gate and verifies, with Vignesh and Yazhini reviewing.
3. **Serial bottleneck:** M0-02…M0-07 all depend on M0-01 (mine). I recommend they start in parallel using this report's Section 4 plus Appendix A.
4. **Workstream coverage:** the Roadmap's 12 workstreams are not on the board. Only M0-11 lumps spikes. No tasks exist for: Xcode and CI bootstrap, fixture corpus, state-isolation harness, requirements catalog, decision pack, M1 backlog drafting, M0 go/no-go.
5. **File ownership** for `scripts/`, `.github/`, and the catalog files is not assigned in the charter (§7 covers `Tests/` only, line 117).
6. **Stale content:** board line 31 ("v0.5 handoff"), lines 49-51 ("None recorded yet" decisions), and `SESSION_HANDOFF.md:9`.
7. **Task status gate:** M0-01 will be IN REVIEW until Arul and the owner accept this report. I will not mark anything DONE on a teammate's word alone.

#### PM-21 — Backlog quality and two ID schemes (P1, CER)
- **Evidence:** `IMPLEMENTATION_BACKLOG.md` uses E0-xx…E9; the board uses M0-xx. Owners are roles ("QA", "Architecture", "macOS", "Product/Document"), not names. No requirement or AC IDs. E4 to E9 are single paragraphs, not tasks (lines 55-75). `CLAUDE.md` requires "named owner, stable requirement/acceptance IDs, file ownership, dependencies and test evidence".
- **Recommendation (TR):** Map E0-01…08 into M0 tasks (done in Section 7, "Backlog crosswalk"). Expand E1 to E3 into M1 tasks only after M0-08. Do not expand E4 to E9 into tasks until their milestone is next.

#### PM-22 — Product states and behaviours not specified anywhere (P1, DD)
The list below is mine; each item needs an owner decision or a spec before the milestone listed.

| # | Gap | Needed by | Note |
|---|---|---|---|
| a | Multi-window and multi-workspace model (one workspace per window? several windows?) | M1 | Affects workspace registry, terminal "active workspace", AC-WORK-012 |
| b | Which file types appear and open (`.md`, `.markdown`, `.mdx`, others) and how non-supported files show | M1 | "supported document/assets" (`PRD:63`) never listed |
| c | Delete semantics: system Trash vs permanent | M1 | AC-WORK-007; ADR-004 forbids an in-workspace trash folder. Recommend the system Trash (HD-12) |
| d | Rename/move: does the app rewrite links in *other* documents? | M1/M2 | A multi-file write. It needs preview and review consistent with the "reviewable" principle (HD-12) |
| e | Telemetry and crash-reporting default | M0 to M8 | AC-SEC-002 mentions "telemetry"; M8 plans a "telemetry policy"; PRD silent (HD-13). Default none is consistent with local-first. Needs confirmation |
| f | Localisation and Tamil/Indic script, RTL | M2 | Brand has Tamil identity (`BRAND_IDENTITY.md:7`). Fixtures list "Unicode, RTL, emoji" (`TEST_MAPPING:69`), not Tamil. UI localisation scope undefined (HD-13) |
| g | Sample workspace content | M1 | UX-01 flow step 6 "open sample workspace" needs authored content |
| h | Workspaces on iCloud Drive, network, external volumes | M1 | ADR-004 line 105 says "supported external/network filesystems", never lists them |
| i | Case-insensitive collisions, very large files, read-only files | M1 | Not mentioned |
| j | Update mechanism | M8 | TD-016 |

#### PM-23 — Specification location and repository layout conflict (P1, TR + PPC for the decision, HD-09)
- **Evidence:** `REPOSITORY_STRUCTURE.md:14-25` puts specs under `product-spec/` in the code repo; `CLAUDE.md` and every cross-reference use root-level `product/`, `ux/`, etc. TD-017 (`OPEN_TECHNICAL_DECISIONS.md:36`: "Copy vs submodule vs separate repo") is P1, human.
- **Problem:** The validator (M0-09) and catalog paths depend on where specs live. Moving them later breaks every path in the spec corpus.
- **Recommendation:** Keep the current root-level layout as the spec home through M0 (this repo is already the product repo). Make validator paths configurable. Owner confirms TD-017 before M0-14 completes.

### P2

#### PM-24 — Decision authority labels and TD-to-ADR mapping (P2, TR)
`OPEN_TECHNICAL_DECISIONS.md:18-37` uses approvers "Architecture", "Product/architecture", "Security + human". The charter has no "Architecture" approver. `AGENT_OPERATING_MODEL.md` has a "Product and architecture agent" with no named owner. TD-001…021 have no ADR numbers, and only ADR-001…004 exist. TD-007 (first Mermaid visual editing model) is a product decision wearing a technical label.
**Recommendation:** map each TD to an ADR number and a named approver. Anything labelled only "Architecture" needs the owner to confirm who may accept it. Until then, treat them as human-approved.

#### PM-25 — Traceability and test-mapping gaps (P2, CER)
- `TEST_MAPPING_AND_COVERAGE.md:129-159` maps ENG-BOOT and ENG-GHA but not ENG-TEAM-001…008, though `QUALITY_ENGINEERING_PLAN.md:135` says "These governance criteria must be included in the traceability catalogue".
- `TRACEABILITY_MATRIX.md:3-14` has no rows for terminal, search, export, release or the workspace AC beyond a later section, and cites a "Git service"/"Git tests" for which no AC exists.
- `git status` shows `.claude/agents/*.md` modified but uncommitted. ENG-TEAM-001 expects them versioned, so Arul should commit or discard them deliberately.

#### PM-26 — Product quality metrics are not measurable (P2, DD)
`PRD:155-162`: "First-time user can create and save a formatted document without reading documentation", "First-time user can insert and edit a basic flowchart visually". No participants, task time or success rate, so they cannot become acceptance tests. Needed before M8. Owner to define a usability protocol and thresholds (HD-16).

---

## 3. Contradiction log (quick reference)

| # | Statement 1 | Statement 2 | Finding |
|---|---|---|---|
| C1 | `PRD:59` "P1 = first usable release" | `Scope:27-35` Release 2 contains PRD-P1 items | PM-03 |
| C2 | `PRD:184-190` terminal P0 | `Scope:16-43` no terminal | PM-04 |
| C3 | `PRD:167` SVG storage open | `ADR-002:15`, `AC-SVG-005`, `Blueprint:21` settled | PM-17 |
| C4 | `PRD:78` outline P1 | `SCREEN_INVENTORY:11` UX-05 P0 | PM-13b |
| C5 | `PRD:67` recent P1 | `SCREEN_INVENTORY:9` UX-02 P0; `Roadmap:51` M1 | PM-13a |
| C6 | `PRD:109` DOCX P1; AC-IO-005 | `Roadmap:126` "if quality meets need"; TD-018 P2 | PM-13d |
| C7 | `CLAUDE.md` / `CHANGELOG_v1.0:16` name updated everywhere | `TEAM_BOARD:1`, `Blueprint:3` etc. | PM-10 |
| C8 | `README:49` v0.9 | `HANDOFF_INDEX:17` v0.5; `TEAM_BOARD:5` v0.7; CHANGELOG v1.0 | PM-10 |
| C9 | `PRD:204` workspace profiles | `ADR-004:42,46` no project config | PM-19 |
| C10 | `PRD:97` preview for "document-wide or multi-block changes" | AC-AI-007 `:127` "AI-generated modifications are presented as a proposal ... before they modify source content" (all) | Ambiguity: does a single-block rewrite also need review? AC-AI-007 and `CLAUDE.md` read "all". I recommend treating the AC as authoritative (stricter). Owner to confirm. |
| C11 | `Roadmap:62` AC-WORK-009 whole-suite at M1 | AC-WORK-009 text includes AI, terminal, index | PM-14 |
| C12 | `TEAM_BOARD:31` "v0.5 handoff" | handoff is v1.0 | PM-10 |
| C13 | `AC-AI-003` scopes: selection/block/document/project (`:115`) | `UX-09:6-12` scopes: selection/block/diagram/document/selected project files/approved workspace | Scope vocabularies differ. Nila to reconcile (TR) |
| C14 | ADR-004 line 16 "no ... temporary working file" | ADR-004 line 61 and PRD:227 allow a transient swap artifact | Reconciled by the word "persistent"; flag for Yazhini to test (not a defect) |

---

## 4. Roadmap analysis

### Dependency view (as recommended)
```
HD-07 (OS/Intel/distribution) + HD-09 (name/bundle id)
        |
        v
M0-17 Xcode project + GHA macOS workflow  ---> M0-10 protected CI (ENG-GHA, ENG-BOOT-005)
        ^                                              |
M0-03 shell spike plan                       M0-09 quality gate + validator <- M0-14 catalog <- HD-04
                                                       |
M0-11a..h spikes (parallel, per TD) -> ADRs -> M0-12 review -> M0-13 verify -> M0-21 go/no-go -> M1
```
**Critical path:** HD-07 → HD-09 → M0-17 → M0-10 → M0-13 → M0-21. Everything cloud-capable (M0-02…M0-09, M0-14…M0-16, M0-18, M0-19) runs in parallel.

### Ordering risks
| Risk | Why | Mitigation |
|---|---|---|
| Document engine (M1) before TD-005 and TD-015 | Save strategy and sandbox/bookmark model underlie workspace open | Add to M0 exit (PM-08) |
| Editor surface (TD-003) chosen late | M1 and M2 editor work could be rewritten (TextKit 2 vs WKWebView) | Spike result is a hard prerequisite of E3-06 |
| Autosave semantics (PM-07) | Changes M1 scope and UX-17 | HD-05 before M1 planning |
| Terminal late | M6 is a big subsystem, now in Release 1 (PM-04) | Timebox; PTY spike results in M0 (workstream 9) |
| AI before change-review UI | Roadmap principle "AI after document operations and change review exist" (line 12) | M5 scope already includes review; add as explicit entry criterion |
| Sandbox vs terminal | `OPEN_TECHNICAL_DECISIONS.md:67`: tight sandbox may preclude free shell launch | TD-015 decided with TD-016 before M1 (PM-09) |

### M1 scope (recommended, no new features)
Keep the Roadmap M1 list. Make the following explicit:
1. Tabs and save state (AC-WORK-016/017, if approved).
2. Save/autosave semantic from HD-05.
3. UX-02 and UX-17 specified before M1 starts.
4. AC scope per PM-14.

Do not add: images, tables, links (M2); Mermaid/SVG (M3/M4).

---

## 5. Proposed changes register
All entries below are **PROPOSED — HUMAN APPROVAL REQUIRED**. Nothing here has been applied.

| ID | Document and line | Current wording | Problem | Suggested wording | Affected IDs | Consequence |
|---|---|---|---|---|---|---|
| PC-01 | `PRODUCT_SCOPE_AND_PRIORITIES.md:18-25` (Release 1 list) | (no terminal item) | PM-04 | Add: "Integrated PTY-backed terminal (PRD §6A P0)." | FR-TERM-001…007; AC-TERM-001…015 | Release 1 grows by M6 |
| PC-02 | Scope doc, new section | none | PM-03 | "Release to milestone to priority" table per option chosen in HD-02 | FR-WS-007/008, FR-EXP-003/004, FR-AI-007, FR-DIAG-004 | Re-tiers P1 items if Option B |
| PC-03 | `DECISION_LOG.md` | no baseline approval | PM-02 | "SPEC-BASELINE-001" entry (text in PM-02) | all | Freezes AC wording |
| PC-04 | New file (e.g. `acceptance/NORMATIVE_DEFINITIONS.md`) | none | PM-16 | Definitions for the terms in the PM-16 table | AC-DOC-003/010, AC-AI-001, AC-UX-001/002/006, AC-TERM-006/010, AC-IO-005 | Additive; does not edit AC text |
| PC-05 | `ACCEPTANCE_SPECIFICATION.md` (new ACs) | none | PM-06 | AC-WORK-016, -017, AC-AI-014, AC-TERM-016, AC-IO-006 (drafts in PM-06) | FR-WS-004/005, FR-AI-003, FR-TERM-007, FR-EXP-002 | New criteria; adds test scope to M1/M5/M6 |
| PC-06 | `PRD:67` | "P1: Recent and pinned workspaces/documents." | PM-13a | "P0: Recent workspaces and workspace relink. P1: Pinned workspaces/documents." | FR-WS-006; UX-02 | P0 scope up slightly; matches M1 and AC-WORK-012 |
| PC-07 | Inventory UX-05 | "P0" | PM-13b | "P1" (aligned to PRD line 78 and Roadmap M2) | UX-05; FR-DOC-006 | Outline slips out of the M1 critical path |
| PC-08 | `PRD:167` | "Whether SVG diagrams are stored as standalone files or inline in Markdown (recommended: standalone files)." | PM-17 | Remove from open questions; record "Decided: standalone `.svg` files referenced by relative Markdown image links" | FR-DIAG-007; AC-SVG-005 | Closes a question already treated as settled |
| PC-09 | `PRD:9` (§1) | "Create a Mac-first, local-first visual documentation application..." | PM-11 | See PM-11 suggested wording | PRD §1 | Positioning only, no scope |
| PC-10 | `PRD:196,204`; UX-19:40 | "workspace-specific profiles"; "Workspace terminal profiles ... untrusted until the user approves" | PM-19 | "Terminal launch profiles are stored in application-owned storage. Profiles are never loaded from workspace contents." | FR-TERM-008/013; AC-TERM-008 | Narrows a P2 feature; removes an attack surface |
| PC-11 | `OPEN_TECHNICAL_DECISIONS.md:35` TD-016 priority | "P1" | PM-09 | "P0" (or decided with TD-015) | TD-015/016 | Earlier distribution decision |
| PC-12 | `OPEN_TECHNICAL_DECISIONS.md:37` TD-018 priority | "P2" | PM-13d | "P1" (PRD:108-109 are P1) | FR-EXP-003/004 | Earlier export spike |
| PC-13 | `DELIVERY_ROADMAP.md:35-42` exit gates | existing 7 | PM-08 | Gates G1 to G10 in PM-08 | M0 | Within PM authority except G6 and G10 (they need the owner) |

---

## 6. Human decisions required

| ID | Decision | Needed by | Blocks | Recommendation |
|---|---|---|---|---|
| HD-01 | Approve the spec baseline (PRD v0.2, UX v0.1, AC v0.1, ADR-004) | Before M0-14 | Freezing AC; PM-02 | Approve after PM-03, 05, 06, 16 are handled, or approve now with the TBD list explicit |
| HD-02 | Release boundary and Scope-to-Roadmap mapping; terminal in Release 1 | M0 exit | M7/M8 planning | Option B (PM-03); add terminal (PM-04) |
| HD-03 | (Reserved, merged into HD-02) | — | — | — |
| HD-04 | Approve the sidecar requirements catalog plus the PM-06 new ACs | Before M0-14 | Validator | Approve |
| HD-05 | Autosave semantics (write-through vs shadow recovery) | Before M1 planning | M1 scope; UX-17 | Shadow recovery plus explicit save with visible dirty state |
| HD-06 | Default remote-AI privacy state; initial supported providers | M0 prototypes need two; M5 | TD-013 | No egress until provider configured and consent given |
| HD-07 | Minimum macOS, Intel yes/no, distribution (App Store vs direct) | **Now** | M0-17, TD-015/019/020 | Owner's call; I need it before any runner or project work |
| HD-08 | Does the brand ("ideation") imply new scope? | Before M3 | PM-11 | Positioning only for M0 to M6 |
| HD-09 | Xcode project name, bundle ID policy, spec location (TD-017) | **Now** | M0-17 | Use IYAL naming; keep specs at repo root |
| HD-10 | Markdown dialect and GitHub profile; close SVG standalone question | M0 exit | AC-DOC-003 | Approve spike-informed profile |
| HD-11 | Terminal quit policy; AI-command approval-policy shape; profile storage | Before M6 | AC-TERM-006/010 | App-owned profiles; confirm on quit |
| HD-12 | Delete semantics (Trash), link rewriting on rename/move | Before M1 | AC-WORK-007 | Trash; rewriting only with preview |
| HD-13 | Telemetry and crash reporting default; localisation scope | Before M8; telemetry earlier | AC-SEC-002 | No telemetry by default; localisation deferred |
| HD-14 | Product license and dependency license policy | Before first code commit | AC-SEC-005; ENG-BOOT-009 | Owner's call |
| HD-15 | First Mermaid flowchart subset; which P1 diagram types go next | M3 | AC-DIAG-002 | After TD-007 spike |
| HD-16 | Performance budgets; usability metric protocol | After M0 benchmarks / M8 | AC-NFR-002/003; PRD §8 | After fixtures exist |

---

## 7. Proposed M0 backlog (revised)

Existing board IDs M0-01…M0-13 are kept. Their tasks stay; I propose owner and dependency refinements and new tasks M0-14…M0-22. Task IDs follow `project/TEAM_BOARD.md`. Status for all: PROPOSED until Arul adopts them. Environment key: C = cloud, G = GitHub macOS runner, M = personal Mac (only if hosted runner cannot do it).

| ID | Task | Owner (single) | Contributors | Requirement IDs (Appendix A) | AC / ENG IDs | Depends on | Done evidence | Env |
|---|---|---|---|---|---|---|---|---|
| M0-01 | Product requirements and roadmap readiness audit | Kaviya | — | all | — | — | This report reviewed and accepted by Arul and owner | C |
| M0-02 | UX/HIG audit, missing-state inventory, screen-spec schedule (start with UX-17, UX-02) | Nila | Kaviya | UXR-*, FR-WS-006, FR-DOC-006 | AC-UX-001…007, AC-WORK-006, AC-DOC-010 | M0-01 (soft) | UX audit; screen-spec plan keyed to milestones | C |
| M0-03 | Native shell and rich-editor spike plan | Aravind | Nila | FR-WS-001/004, FR-DOC-001/002 | AC-WORK-003, AC-DOC-001/005/009, AC-UX-* | M0-01 (soft) | Spike plan with scorecard (exists in `implementation/audit/`, needs my review) | C |
| M0-04 | Markdown, filesystem, diagram, AI and terminal spike plans | Karthik | — | FR-DOC-003/004, FR-DIAG-001…003, FR-AI-*, FR-TERM-* | AC-DOC-006/007/008, AC-DIAG-005/006, AC-SVG-002/004, AC-AI-011, AC-TERM-003/004 | M0-01 (soft) | Spike plans per TD | C |
| M0-05 | Independent architecture/correctness audit | Vignesh | — | — | ENG-TEAM-003 | M0-01 (soft) | Review report | C |
| M0-06 | Independent security/privacy/reliability audit | Yazhini | — | SEC-*, TSEC-*, ISO-* | AC-SEC-*, AC-WORK-008…015 | M0-01 (soft) | Review report | C |
| M0-07 | Acceptance and traceability audit; verify Appendix A and B; define catalog schema; testability of each AC | Iniya | Kaviya | all | all AC | M0-01 (soft) | QA gap report; agreed catalog schema | C |
| M0-08 | Consolidate readiness, risks, decision requests | Arul | Kaviya | — | — | M0-02…M0-07 | Readiness report; decision pack (M0-16) | C |
| M0-09 | Implement spec validator and canonical `quality-gate` | Arul | Karthik (review input) | — | ENG-BOOT-002/003/006/007/010 | M0-14 | Passing and deliberately-failing run reports | C |
| M0-09T | Tests for the gate and validator | Iniya | — | — | ENG-BOOT-002…004/006/007 | M0-09 | Test suite in `Tests/`, independent of implementer | C |
| M0-10 | Pre-commit hook and protected CI enforcement | Arul | Iniya | — | ENG-BOOT-004/005, ENG-GHA-001…008 | M0-09, **M0-17** | Hook blocks a failing commit; required check on exact SHA | G |
| M0-11a | Spike: shell + window/menu/sidebar (TD-001/002) | Aravind | Nila | FR-WS-001 | AC-WORK-003, AC-UX-006 | M0-03, HD-07, HD-09 | Spike report and ADR draft | G/M |
| M0-11b | Spike: rich editor TextKit 2 vs WKWebView (TD-003) | Aravind | Nila, Iniya | FR-DOC-001/002 | AC-DOC-001/005/009 | M0-11a | Scorecard, a11y notes | G/M |
| M0-11c | Spike: Markdown source preservation (TD-004) | Karthik | Iniya | FR-DOC-003/004 | AC-DOC-006/007/008, AC-IO-002 | M0-18 | Round-trip report on corpus | C |
| M0-11d | Spike: Mermaid render and flowchart edit (TD-006/007) | Karthik | Aravind | FR-DIAG-001…003 | AC-DIAG-001…006 | M0-18 | Report and compatibility fixtures | G/M |
| M0-11e | Spike: SVG sanitization and preservation (TD-008) | Karthik | Yazhini (review) | FR-DIAG-005/006 | AC-SVG-001…004, AC-SEC-001 | M0-18 | Adversarial corpus report | C |
| M0-11f | Spike: PTY and terminal renderer (TD-010) | Karthik | Aravind | FR-TERM-001…006 | AC-TERM-001/003…006 | M0-18 | TUI fixture results | G/M |
| M0-11g | Spike: file coordination, atomic save, external write (TD-005) | Karthik | Yazhini | FR-WS-005, REL-001…003 | AC-WORK-006/013, AC-NFR-004, AC-TERM-013 | M0-19 | Fault-injection report | G/M |
| M0-11h | Spike: AI provider and typed change-set contract (TD-013) | Karthik | — | FR-AI-001…005 | AC-AI-001/006/007/011/012 | HD-06 | Two-provider prototype report | C |
| M0-12 | Independent review of M0 output | Vignesh | Yazhini | — | ENG-TEAM-003 | M0-09…M0-11 | Review sign-offs (two reviewers) | C |
| M0-13 | Verify M0 exit criteria (G1 to G10) | Iniya | — | — | all ENG-* | M0-12 | M0 acceptance report | C/G |
| **M0-14** | Requirements catalog (sidecar, machine-readable) from Appendix A | Kaviya | Iniya | all | all AC | HD-01, HD-04, M0-07 | Catalog validates with zero orphans/duplicates; ID per PRD bullet | C |
| **M0-15** | Draft normative definitions and Markdown/GitHub profile proposal | Kaviya | Karthik, Nila | per PM-16 table | AC-DOC-003/010, AC-UX-*, AC-TERM-006/010 | M0-04 | Draft doc for owner approval | C |
| **M0-16** | Human decision pack and `DECISION_LOG.md` proposals (HD-01…HD-16) | Kaviya | Arul | — | — | M0-01 | Entries in decision log, status AWAITING HUMAN APPROVAL | C |
| **M0-17** | Xcode project and scheme bootstrap; adapt and validate macOS workflow | Aravind | Arul | — | ENG-GHA-001…003, 005…007; ENG-BOOT-001 | HD-07, HD-09, M0-03 | Green Actions run on exact SHA with xcresult; no secrets in PR job | G |
| **M0-18** | Fixture and benchmark corpus (Markdown golden, Mermaid, hostile SVG, small/medium/large, deterministic TUI fixture, Tamil and Unicode samples) | Iniya | Karthik | NFR-PERF-*, FR-DOC-003/004 | AC-NFR-002/003, AC-DOC-007, AC-SEC-001, AC-TERM-003 | M0-07 | Versioned corpus plus README | C |
| **M0-19** | Workspace state-isolation harness | Karthik | Iniya | ISO-001…009 | AC-WORK-008…015 | M0-09 | Harness fails on injected violation | C/G |
| **M0-20** | Backlog crosswalk E0-xx to M0-xx; M1 task backlog draft (requirement/AC/file ownership) | Kaviya | Arul, Aravind, Karthik | M1 scope | M1 AC list (PM-14) | M0-08 | M1 tasks with named owners | C |
| **M0-21** | M0 exit packet and human go/no-go | Arul | Kaviya | — | G1…G10 | M0-13 | Entry in `DECISION_LOG.md`; board updated | C |
| **M0-22** | Sweep stale versions and names (PM-10) after owner decisions | Kaviya | Arul | — | — | HD-09 | Grep shows no stale references | C |

**Backlog crosswalk (E-IDs to M0-IDs):** E0-01 → M0-22; E0-02 → M0-01/08; E0-03/04 → M0-14, M0-09; E0-05 → M0-09; E0-06/07 → M0-10; E0-08 → M0-20 (contribution conventions; Arul to own). E1-01 → M0-11a plus ADR; E1-02 → M0-17; E3-01 → M0-15 (profile) and HD-10.

---

## 8. Cross-team challenges

**To Arul**
1. Do you agree M0-09 (gate) should have a single implementer who is not Iniya, so she can independently verify it? Who is it: you, or Karthik?
2. HD-07 and HD-09 gate the critical path (M0-17, M0-10). Can they go to the owner first, before the rest of the decision pack?
3. Does the GitHub `origin` repo's plan and visibility support required status checks and branch protection (ENG-GHA-004)? I could not verify. If not, G3 needs an alternative or an owner exception.
4. The `.claude/agents/*.md` modifications are uncommitted. Intentional?
5. Which file owner covers `scripts/`, `.github/`, and the catalog? The charter does not say.

**To Nila**
1. UX-17 (recovery and conflict resolution) and UX-02 (home/recents) are needed before M1 can be planned. Can you commit to those two first?
2. Does shadow recovery (PM-07, option 2) work as a native-feeling Mac document model, or does users' expectation of "autosave writes my file" matter more? What would TextEdit-style versions imply for the UX?
3. Reconcile the AI scope vocabularies (AC-AI-003 vs UX-09) and propose the AC-AI-009 definition of "independent changes".
4. Define the compact/standard/large/full-screen window sizes numerically so AC-UX-006 is testable.
5. Is a terminal vs built-in-AI visual distinction (draft AC-TERM-016) testable by screenshot and VoiceOver?

**To Aravind**
1. Can an Xcode project and scheme plus a macOS CI workflow be reached without a final TD-003 editor decision (M0-17 before M0-11b)? What is the smallest buildable app that satisfies ENG-GHA-001?
2. Which of the M0-11a/b/d/f checks genuinely need the personal Mac rather than a hosted runner (accessibility, VoiceOver, window behaviour)? I will queue only those.
3. Is the 12-workstream M0 achievable without splitting? What would you timebox?

**To Karthik**
1. Does the Markdown profile need to be decided before M0-11c, or does the spike inform it? I assume the spike informs it and the owner approves at G6.
2. Is "shadow recovery" (PM-07) compatible with your coordination and atomic-save design (TD-005), including with the external-writer cases in AC-TERM-013?
3. Rename and move with link rewriting touches several files. Is a reviewable multi-file operation feasible in M1, or should M1 only warn (AC-WORK-007 "clearly identify affected references")?
4. Can the validator tolerate the catalog living in a sidecar file, referencing PRD bullets by quoted text plus line, until the PRD is edited?

**To Iniya**
1. Please verify Appendix A and B. I classified coverage manually. Where do you disagree with Covered, Partial or Gap?
2. Which of the 92 ACs are not automatable as written, and what is your compensating evidence? (`TEST_MAPPING_AND_COVERAGE.md:81-90` forbids calling something manual out of convenience.)
3. Is staged applicability of AC-WORK-009 (PM-14) acceptable to you as a test design, with no AC wording change?
4. Which TBD thresholds can only be set after M0-18 benchmarks, so I can list them for HD-16?

**To Vignesh and Yazhini**
1. Yazhini: does PC-10 (profiles app-owned only) close the threat of executable config in a cloned repository, or are there other workspace-sourced executable paths (e.g., a repo-supplied shell init)?
2. Yazhini: confirm that reading ADR-004 line 16 together with line 61 (transient swap artifact) is safe, and name the filesystems where it must be tested. Also what the symlink policy should be.
3. Vignesh: do you accept the ordering "TD-015 and TD-016 together before M1" and the placement of TD-005 in the M0 exit gates?
4. Both: please flag any P0 decision I have missed in `OPEN_TECHNICAL_DECISIONS.md`.

---

## Appendix A — Proposed requirement ID register (prioritised PRD bullets)

Source: `product/PRODUCT_REQUIREMENTS.md`. IDs are proposed (sidecar catalog, PM-01). Priority is as stated in the PRD. **Milestone** is my proposal based on the Roadmap. "Cov" is C = covered, P = partial, G = gap, D = P2 deferred.

| Proposed ID | PRD line | Requirement (short) | Pri | Milestone | Existing AC | Cov |
|---|---|---|---|---|---|---|
| FR-WS-001 | 62 | Open/create local workspace, native file selection | P0 | M1 | AC-WORK-001, 002, 003 | C |
| FR-WS-002 | 63 | Browse folders and supported documents/assets | P0 | M1 | AC-WORK-002 (no browse behaviour; "supported" undefined) | P |
| FR-WS-003 | 64 | Create/rename/move/delete with confirmation and recovery | P0 | M1 | AC-WORK-007 | C |
| FR-WS-004 | 65 | Multiple documents in tabs or equivalent | P0 | M1 | none (UX-03:18 only) | **G** |
| FR-WS-005 | 66 | Autosave, visible save state, crash recovery | P0 | M1/M2 | AC-DOC-010, AC-NFR-004, AC-WORK-013 (save state not covered) | P |
| FR-WS-006 | 67 | Recent and pinned workspaces/documents | P1 | M1 (recent) | none; UX-02 unspecced | **G** |
| FR-WS-007 | 68 | Search filenames and text | P1 | M7 (or R1 per HD-02) | AC-IO-001 | C |
| FR-WS-008 | 69 | Git status visibility and basic commit | P1 | M7 | none | **G** |
| FR-WS-009 | 70 | Advanced Git | P2 | — | — | D |
| FR-DOC-001 | 73 | WYSIWYG for core blocks and marks | P0 | M1/M2 | AC-DOC-001, 002 | C |
| FR-DOC-002 | 74 | Undo/redo, selection, copy/paste, keyboard, native conventions | P0 | M1 | AC-DOC-005, 009 (copy/paste not covered) | P |
| FR-DOC-003 | 75 | Markdown import/export, deterministic round-trip | P0 | M1 | AC-DOC-006; "deterministic" only via AC-IO-002 | P |
| FR-DOC-004 | 76 | Preserve unsupported Markdown | P0 | M1 | AC-DOC-007, 008 | C |
| FR-DOC-005 | 77 | Tables, images, captions, callouts, task lists, footnotes, math | P1 | M2 | AC-DOC-003, 004 only | P |
| FR-DOC-006 | 78 | Outline and section navigation | P1 | M2 | none | **G** |
| FR-DOC-007 | 79 | Drag/drop images and local assets | P1 | M2 | AC-DOC-004 (images only) | P |
| FR-DOC-008 | 80 | Internal links and cross-references | P1 | M2 (not in M2 scope text) | none | **G** |
| FR-DOC-009 | 81 | Templates, snippets, publishing | P2 | — | — | D |
| FR-DIAG-001 | 84 | Visual insert/edit of Mermaid flowchart subset | P0 | M3 | AC-DIAG-001, 002, 005, 007, 008 | C |
| FR-DIAG-002 | 85 | Persist as standard Mermaid fences | P0 | M3 | AC-DIAG-003, 004 | C |
| FR-DIAG-003 | 86 | Preserve unknown Mermaid source | P0 | M3 | AC-DIAG-006 | C |
| FR-DIAG-004 | 87 | Sequence/ER/state/class/mind-map diagrams | P1 | **unplaced** | none | **G** |
| FR-DIAG-005 | 88 | SVG insertion and preview | P1 | M4 | AC-SVG-001, 002 | C |
| FR-DIAG-006 | 89 | Basic SVG editing (select, move, resize, text, shapes, connectors, grouping, alignment, layers) | P1 | M4 | AC-SVG-003 (connectors, layers absent), AC-SVG-004 | P |
| FR-DIAG-007 | 91 | Embed via standard Markdown image refs and Mermaid fences | P1 | M3/M4 | AC-DIAG-003, AC-SVG-005 | C |
| FR-DIAG-008 | 90 | Advanced vector tooling | P2 | — | — | D |
| FR-AI-001 | 94 | Provider abstraction, secure user-managed credentials | P0 | M5 | AC-AI-001, 002 | C |
| FR-AI-002 | 95 | Context-aware assistant (document/selection) | P0 | M5 | AC-AI-003 | C |
| FR-AI-003 | 96 | Typed tools and structured outputs | P0 | M5 | AC-AI-011 (rejects bad output; does not require typing) | P |
| FR-AI-004 | 97 | Preview/diff, accept/reject | P0 | M5 | AC-AI-007, 008, 009, 010 | C |
| FR-AI-005 | 98 | Clear indication of remote transmission | P0 | M5 | AC-AI-006, AC-SEC-004 | C |
| FR-AI-006 | 99 | Local model integration | P1 | M5 | AC-AI-004, 005 | C |
| FR-AI-007 | 100 | Agent and skill registry | P1 | M5 (Scope: R2) | none | **G** |
| FR-AI-008 | 101 | Generate outlines, sections, diagrams | P1 | M5 | none | **G** |
| FR-AI-009 | 102 | Review for clarity/consistency/gaps | P1 | M5 | none | **G** |
| FR-AI-010 | 103 | MCP, custom skills, multi-agent | P2 | — | — | D |
| FR-EXP-001 | 106 | Save as Markdown, Mermaid, SVG, assets | P0 | M1 | AC-IO-003, AC-DOC-006, AC-SVG-005 | C |
| FR-EXP-002 | 107 | GitHub-compatible Markdown profile and validation | P0 | M1 | AC-IO-003; AC-DIAG-004 (Mermaid only); no validation AC | P |
| FR-EXP-003 | 108 | PDF export | P1 | M7 | AC-IO-004 | C |
| FR-EXP-004 | 109 | DOCX export | P1 | M7 | AC-IO-005 ("documented fidelity" undefined) | P |
| FR-EXP-005 | 110 | Compatibility diagnostics | P1 | M7 | none (UX-16 unspecced) | **G** |
| FR-EXP-006 | 111 | Additional publishing targets | P2 | — | — | D |
| FR-TERM-001 | 184 | Real PTY-backed terminal | P0 | M6 | AC-TERM-001, 003 | C |
| FR-TERM-002 | 185 | Launch user's shell with environment and cwd | P0 | M6 | AC-TERM-001 | C |
| FR-TERM-003 | 186 | Session rooted at workspace; can change directory | P0 | M6 | AC-TERM-001 | C |
| FR-TERM-004 | 187 | Full-screen TUIs, keyboard, resize, colours, scrolling | P0 | M6 | AC-TERM-003, 004 | C |
| FR-TERM-005 | 188 | Multiple sessions, names/status, independent cwd | P0 | M6 | AC-TERM-005, 014 | C |
| FR-TERM-006 | 189 | Sessions survive panel hide / document switch | P0 | M6 | AC-TERM-006 | C |
| FR-TERM-007 | 190 | Terminal clearly distinct from built-in AI | P0 | M6 | none (UX-19:64 only) | **G** |
| FR-TERM-008 | 191 | Configurable launch profiles | P1 | M6 | AC-TERM-008 | C |
| FR-TERM-009 | 192 | Start in workspace root, document folder, or configured dir | P1 | M6 | AC-TERM-002 ("configured directory" absent) | P |
| FR-TERM-010 | 193 | Copy/paste, selection, scrollback search, clear, new session | P1 | M6 | AC-TERM-015 | C |
| FR-TERM-011 | 194 | Exit status; graceful termination; confirm for unsaved work | P1 | M6 | AC-TERM-014 (confirmation absent) | P |
| FR-TERM-012 | 195 | Placement: bottom panel, window, or tab | P1 | M6 | AC-TERM-007 (tab placement absent) | P |
| FR-TERM-013 | 196 | Env vars, startup commands, workspace profiles | P2 | — | — | D |

**Tally:** C 25, P 13, G 11, D 6 = 55.

## Appendix B — Cross-cutting requirements: proposed ID families and gaps

56 unprioritised normative bullets. Proposed ID families:

| Family | PRD source | Bullets |
|---|---|---|
| REL-001…005 | §7 Reliability, lines 117-121 | 5 |
| NFR-PERF-001…005 | §7 Performance, 124-128 | 5 |
| SEC-001…007 | §7 Security, 131-137 | 7 |
| A11Y-001…006 | §7 Accessibility, 140-145 | 6 |
| PORT-001…004 | §7 Portability, 148-151 | 4 |
| TSEC-001…008 | §6A Security and trust, 199-206 | 8 |
| TINT-001…004 | §6A Interoperability, 209-212 | 4 |
| ISO-001…009 | §7 Workspace cleanliness, 219-227 | 9 |
| QM-001…008 | §8 Quality metrics, 155-162 | 8 |

Gaps and partials identified. ISO-001…009 are fully covered by AC-WORK-008…015. Items not listed are covered or covered by an existing AC.

| Item | Source | Gap type | Notes |
|---|---|---|---|
| Migrations "explicit, tested, and reversible" | `PRD:121` | G | AC-REL-002 covers upgrade preservation only |
| Launch/workspace-open responsiveness | `PRD:124` | G | AC-NFR-001…003 cover typing, large docs and diagrams, not launch |
| Numeric budgets | `PRD:128`, AC-NFR-002/003 | P | By design TBD (HD-16) |
| Credentials absent from crash reports and agent prompts | `PRD:132` | P | AC-SEC-002 covers files, logs, telemetry, crash reports; not prompts |
| "Default to local processing" | `PRD:133` | P | Default policy undefined (PM-18) |
| Imported Markdown/HTML treated as untrusted | `PRD:135` | G | AC-SEC-001 covers SVG only. ADR-002 lists HTML blocks as fixtures. Needs an AC for raw HTML and link-scheme handling |
| Visible focus indicators | `PRD:142` | P | AC-UX-003 covers focus return/traps |
| Dynamic Type / text scaling | `PRD:143` | G | In `DESIGN_SYSTEM.md` and QA doc but no AC |
| Sufficient contrast | `PRD:144` | G | AC-UX-004 covers Light/Dark only; QA doc lists Increase Contrast |
| Meaning not by colour alone | `PRD:145` | G | |
| Workspace terminal profiles untrusted until approved | `PRD:204` | G | See PM-19 |
| No silent modification of shell startup files | `PRD:205` | G | |
| Show command, cwd, and "relevant environment context" | `PRD:201` | P | AC-TERM-010 shows command and cwd only |
| Inspect running processes owned by the app | `PRD:206` | P | AC-TERM-014 |
| Concurrent edits by editor, AI TUI, Git, other tools without silent loss | `PRD:212` | P | AC-TERM-013 covers one terminal writer |
| First-time user creates and saves document without docs | `PRD:155` | G | No protocol (PM-26) |
| First-time user inserts and edits a flowchart visually | `PRD:156` | G | Same |
| No Markdown/Mermaid/SVG knowledge needed for core tasks | `PRD:157` | G | AC-DOC-001 and AC-DIAG-001 cover parts |

**Tally:** 11 gaps, 7 partials (18 items above); everything else covered. This is a manual read. Iniya to verify in M0-07.
