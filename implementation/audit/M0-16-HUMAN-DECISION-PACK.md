# M0-16 — Consolidated Human Decision Pack

**Author:** Kaviya (Product Manager)
**Date:** 2026-12-06
**Status of every item below:** `AWAITING HUMAN APPROVAL`. Nothing here has been applied, and no existing file has been edited.
**Inputs consolidated:** M0-01 (HD-01…HD-16, PC-01…PC-13), M0-02 (H1…H8), M0-03 (AR-10, AR-22, Q1…Q7), M0-04 (DR-K1…K8), M0-05/05b (Vignesh PCH items), M0-06/06b (Yazhini PPC items and the 14 human-reserved defaults), M0-07 (IN-03, 08, 09, 14, 19, 20 and related), plus the public-repo, licensing and fork-PR points raised by Arul.

## Changelog

**Revision 2 (2026-12-06), applying Nila's review `M0-16b-UX-REVIEW-OF-DECISION-PACK.md` and two team-lead rulings.** Kaviya is the only editor. Changes:
- **D-42** moved from Tier D to Tier B (ID unchanged), with a spike assumption (Nila UXR-01).
- **D-24 / D-35** reconciled: "Ask each time" reworded to "ask before remote use", defined by D-35 (Nila UXR-02).
- **D-21** now reported as an M0-exit spike outcome, with options A, B, C separated (Nila UXR-03/04). It stays Tier C for the human question. D-19(b) lists it.
- **D-13 item 4:** Nila's dissent recorded. **Recommendation changed by Kaviya** from "view-only" to "drop column resize in v1" after her argument (a drag that resets is a data-trust failure and has no keyboard alternative).
- **D-15:** Nila's eight conditions added, plus the "autosave-off Settings option" as variant C+, and the team-lead technical rulings (below). Kaviya's recommendation (C) is unchanged.
- Smaller additions from Nila: D-02 (UX open list, reserved IDs), D-05, D-06, D-14, D-18/D-19, D-23, D-25, D-31, D-32, D-36, D-39.
- No other recommendation was changed.

**Team-lead technical rulings (Arul).** These are technical rulings by the team lead. They are **not human decisions**, and they do not pre-empt any item below:
1. TD-003 (editor surface) is to be resolved in M0. If it cannot be, the fallback is an editor-surface-only hold point, and M1 scope is unchanged.
2. Default: DocumentEngine owns the byte-exact undo history, and the editor groups transactions. This stays subject to the SPK-ED-02 result.

How to read this: 47 items, deduplicated, in four tiers. **Tier A is eight short questions. Please answer those first**; they gate M0 start, the Xcode project, and the first Mac connection. Each item lists its source IDs, so nothing from the individual reports is lost (Appendix: source-to-item index).

| Tier | Meaning | Items |
|---|---|---|
| A | Blocks M0 start, the Xcode project, or the first Mac connection | D-01…D-08 |
| B | Blocks M0 exit | D-09…D-20, D-42 (moved from D in revision 2) |
| C | Blocks M1 (planning or exit) | D-21…D-33 |
| D | Affects M2 and later | D-34…D-41, D-43…D-47 |

---

## Corrections to my earlier audit (M0-01)

- **Priorities on ACs.** M0-01 said no AC carries a priority. Iniya (IN-02) counts 84 of 92 without one. She is right: `TEST_MAPPING_AND_COVERAGE.md:126` states AC-WORK-008…015 "are P0 criteria", so 8 ACs have a priority. Everything else in M0-01 stands.
- **My autosave recommendation changed.** M0-01 PM-07 recommended explicit save plus an external recovery store. Nila, Karthik and Yazhini independently recommend a hybrid. I now support the hybrid (D-15), with one caveat that the owner should weigh.

---

# TIER A — Answer first (blocks M0 start / Xcode project / first Mac connection)

### D-01 — One approval checkpoint rule for M0 `AWAITING HUMAN APPROVAL`
- **Sources:** VG-22 (M0-05). Conflict: `CLAUDE_CODE_KICKOFF_PROMPT.md:152` (stop and request approval before scaffolding), `START_TEAM_PROMPT.md:77` ("proceed autonomously ... Do not wait for approval"), `IMPLEMENTATION_BLUEPRINT.md:169` (approval before M1 features).
- **Question:** When must the team stop for your approval during M0?
- **Options:** (1) Stop once after M0-08 for approval of M0 scope plus TD-001/002/015/022, work autonomously through M0, stop again at the M0 to M1 boundary. (2) No stop until the M0 to M1 boundary. (3) Stop before any scaffolding, as in the kickoff prompt.
- **Recommendation:** Option 1. Vignesh. Kaviya concurs.
- **If deferred:** Three documents give three rules, so the team either stalls or proceeds without a defined approval.

### D-02 — Approve the specification baseline `AWAITING HUMAN APPROVAL`
- **Sources:** HD-01, PM-02, PC-03 (M0-01); VG-06 (baseline part); IN-01/02 (ID mechanics).
- **Question:** Do you approve the current spec set as the frozen baseline (PRD v0.2 priorities and text, UX spec v0.1 with its 7 screen specs, AC spec v0.1, ADR-004), with the known-open items listed (TBD thresholds, ADR-001 to 003 still Proposed)? And may requirement IDs be added as metadata with no wording change?
- **Options:** (a) Approve now with the open list explicit. (b) Refine first (D-11, D-12, D-13, D-14), then approve. For the IDs: (i) a sidecar catalog, leaving the PRD untouched; (ii) inline IDs in the PRD.
- **Recommendation:** (a). Kaviya, because the gate must pin a baseline version and AC wording cannot be treated as immutable until it is approved. On IDs: sidecar (Kaviya). **Dissent:** Iniya (IN-01) notes assigning IDs edits `PRODUCT_REQUIREMENTS.md`, so wants it done under Kaviya with your acknowledgement. Either works if wording is unchanged.
- **Affects:** all requirement and AC IDs; ENG-BOOT-003, ENG-BOOT-010.
- **UX open list (added from Nila UXR-06):** approving the baseline does not approve content of screens not yet authored. Open: UX specs for UX-02, 05, 06, 08 and 11 to 18 are not written; the existing 7 specs must be revised to the template; D-22 to D-24 and D-42 are pending. Screen IDs UX-20 to UX-27 (Nila's proposed cross-cutting surfaces, M0-02 F02) are reserved in the register. Machine files reference screens as `SCR:UX-nn`.
- **If deferred:** The validator (M0-09) has no baseline to pin, and nobody can say what "immutable" covers.

### D-03 — What "the commit gate passed" means under cloud-first, and the bootstrap exception `AWAITING HUMAN APPROVAL`
- **Sources:** VG-01, VG-07 (M0-05); IN-14 (M0-07); Yazhini answer 4 (M0-06b).
- **Question:** Cloud sessions run on Linux and cannot build with Xcode, but `CLAUDE.md:26` says no commit without the full gate. How is that satisfied? Also, may the gate's own first commits (and the two existing commits) be recorded under a one-time exception?
- **Options:** (a) Environment-aware profiles. Cloud commits run the portable checks plus four mandatory security checks (secret scan of the staged diff, workflow policy lint, protected-path change detection, hook-installed check). Native build and test are reported `DEFERRED_TO_CI` or `NOT_RUN(env)`, never PASS or SKIP. The required macOS check on the exact head SHA is the authority and blocks merge. (b) Commits happen only where a Mac runs the full gate. For the exception: scoped to the M0-09/M0-10 commits, with a retroactive gate run and report attached.
- **Recommendation:** (a) plus the scoped exception. Vignesh, Iniya, Yazhini (all three converge).
- **Affects:** `CLAUDE.md`, `COMMIT_POLICY.md`, `ACCEPTANCE_GOVERNANCE.md` §4; ENG-BOOT-002/004/006; M0-09.
- **If deferred:** Option (a) cannot be implemented, and the team either deadlocks or quietly fails open.

### D-04 — Approve agent permission controls and the no-secrets rule `AWAITING HUMAN APPROVAL`
- **Sources:** YZ-05 (local part), YZ-06, Yazhini default #14 (M0-06/06b); VG-26, VG-02 (local part) (M0-05/05b).
- **Question:** Do you approve (1) deny rules in `.claude/settings.json` plus a PreToolUse hook that parses arguments and fails closed (blocks `--no-verify`, `-n`, `core.hooksPath` overrides), (2) a reviewer-only Bash allowlist, (3) write-blocking of `acceptance/`, the gate scripts and `.claude/` for agents, and (4) a written rule of **no repository or organization secrets**, with signing secrets only in a protected GitHub Environment?
- **Options:** Approve all; approve (1) to (3) only; defer.
- **Recommendation:** Approve all. Yazhini (controls), Vignesh (agrees; prefers the hook over glob deny rules, which `git -C . commit -n` or `sh -c` evade). Local controls are defence in depth; the server side (D-09) is the authority.
- **Affects:** ENG-BOOT-004/005/010, ENG-TEAM-003/005. This changes settings, so it needs your approval.
- **If deferred:** The gate's own commits can already be bypassed, and every non-reviewer agent has Write and Bash.

### D-05 — Minimum macOS, CPU architecture and audience `AWAITING HUMAN APPROVAL`
- **Sources:** HD-07 (part), TD-001/002/020 (M0-01); Aravind Q1, AR-12, SPK-TOOL-01 (M0-03); UX-F33 (M0-02); VG-15.
- **Question:** What is the oldest macOS you will support, and do you support Intel Macs?
- **Options:** Candidates named in the docs are macOS 26 only versus also macOS 15, and Apple Silicon only versus also Intel. The consequences are in `GITHUB_MACOS_RUNNER_STRATEGY.md:30-33`: `macos-26` (arm64) is the default runner; a `macos-15` job and Intel jobs are optional and only needed if you support them. A newer minimum gives modern system UI and local-model APIs; an older one widens the audience but adds a compatibility matrix.
- **Recommendation:** None from the team. Aravind: "I will not pick it." Kaviya: this needs your read of the audience; no coverage data exists in the repo.
- **UX note (Nila UXR-15, informational):** both are workable. A macOS 26-only baseline lets the shell use the current system sidebar, toolbar and inspector treatments directly. Supporting macOS 15 means documenting and testing a fallback appearance for those components. The Intel question has no UX impact.
- **Affects:** TD-001/002/019/020, M0-17, SPK-TOOL-01, D-06.
- **If deferred:** The Xcode project, the CI runner matrix and the first spike cannot start.

### D-06 — Distribution and trust boundary (sandbox versus real terminal) `AWAITING HUMAN APPROVAL`
- **Sources:** HD-07 (part), PC-11, PM-09 (M0-01); AR-09, AR-10 (M0-03); UX-F39, H2 (M0-02); DR-K3 (M0-04); YZ-25, Yazhini answer 2 (M0-06/06b); VG-15.
- **Question:** The full terminal runs your shell with your privileges, and child processes inherit an App Sandbox. So: do you ship direct (Developer ID, notarised, hardened runtime, **unsandboxed**) and accept that the Mac App Store is excluded for the full product?
- **Options:** (1) Developer ID only, unsandboxed, full terminal. (2) Two builds; a sandboxed App Store build without the full shell. (3) Sandboxed app plus an unsandboxed helper (viability and App Store review policy UNVERIFIED). Options 2 and 3 are product scope changes.
- **Recommendation:** Option 1 as the working assumption for spikes, with final approval after the SPK-SBX-01 spike. Aravind, Karthik, Yazhini, Vignesh. Nila: record it as an ADR and do not assume a sandbox. Compensating controls Yazhini requires before the Xcode project: hardened runtime with no `disable-library-validation`, `allow-dyld-environment-variables` or `allow-unsigned-executable-memory`; data-protection Keychain with an access group; path-escape policy in the workspace contract (no OS backstop); PTY spawn rules; never request Full Disk Access. Also raise TD-016 to P0 (PC-11), because TD-015 depends on it.
- **Affects:** TD-015/016, AC-SEC-003, AC-TERM-001/009, UX-01/02/19, Application Support location (ADR-004:22).
- **UX consequence (Nila UXR-09):** if option 1 holds, onboarding permission states become TCC-driven for protected folders (Documents, Desktop, Downloads, removable and network volumes), not picker-only. UX-01 "Folder access denied" wording and the relink flow (UX-02) need both models until the ADR lands. The AC-TERM-009 disclosure ("runs with your account's permissions") is accurate. Developer ID distribution is a normal Mac path.
- **If deferred:** It can invalidate the terminal plan later. Changing it after the project exists means a migration of storage, Keychain and TCC grants.

### D-07 — Project identity: names, bundle ID, Developer Team, spec location `AWAITING HUMAN APPROVAL`
- **Sources:** HD-09, PM-09/10/23 (M0-01); VG-15 and the new TD-022 (M0-05/05b); Aravind Q6; YZ-25(d).
- **Question:** What are the Xcode project and scheme name, the bundle identifier, the Apple Developer Team, and where do specs live (TD-017)?
- **Options:** Project and scheme use IYAL naming (not `VisualDocumentation`, which `REPOSITORY_STRUCTURE.md:26` proposes). Specs stay at the repo root versus moving to `product-spec/` (`REPOSITORY_STRUCTURE.md:14`).
- **Recommendation:** IYAL naming; keep specs at the repo root with configurable validator paths (Kaviya). Vignesh: decide the bundle ID and TD-015 before the Xcode project is created. The Team ID is needed for the Keychain access group.
- **If deferred:** A wrongly named project is costly to unwind, and a bundle ID change later forces a migration.

### D-08 — Mac runner isolation before the first Mac connection `AWAITING HUMAN APPROVAL`
- **Sources:** YZ-26, Yazhini default #13 (M0-06/06b).
- **Question:** Which account do Mac-runner tasks run in?
- **Options:** Your personal account; a dedicated macOS user; a VM.
- **Recommendation:** A dedicated macOS user with no signing identities, no personal Keychain items and no SSH keys beyond a read-only deploy key. Remote control enabled only while a queued task runs. Auto mode off for anything not read-only. Yazhini.
- **If deferred:** The first Mac connection exposes your login Keychain and any signing identity to prompt-injectable content.

> **Answer early (Tier B but time-sensitive): D-09 repository visibility.** The repo is currently public, which affects confidentiality now and decides the review model.

---

# TIER B — Blocks M0 exit

### D-09 — Repository visibility, plan, review model, branch protection, fork PRs `AWAITING HUMAN APPROVAL`
- **Sources:** VG-03, VG-02 (server part) (M0-05/05b); YZ-05 (server part), YZ-06 (M0-06/06b); Arul's finding that `rmaheedharan/iyal` answers an unauthenticated API call with 200 (public); ENG-GHA-004/005; `CLOUD_SESSION_START.md:5` mandates a private repository.
- **Facts that affect the choice:**
  - Public: branch protection and required checks are available on the free plan, and standard hosted macOS minutes carry no charge. The handoff (vision, brand, specs) is publicly readable, and fork pull requests are possible.
  - Private: protection on private repos needs a paid plan (VG-03: "to my knowledge ... verify against current GitHub documentation"), and macOS minutes are billed against a budget (ENG-GHA-008).
  - Still unverified: whether rulesets or branch protection are configured now, and whether admins are exempt. Needs `gh` or the web UI.
  - With one GitHub identity, a PR author cannot approve their own PR, and "no admin bypass" would stop you merging without another reviewer.
- **Questions:** (a) Public or private? (b) Review model? (c) Fork-PR policy?
- **Options (b):** The human is the required GitHub reviewer, and agent verdicts (Vignesh, Yazhini, Iniya) are posted as PR comments or a non-bypassable status check; CODEOWNERS with a code-owner ruleset and no bypass actors; you configure and audit protection and agents hold no admin-scoped token. Alternatives: a second identity, or an audited admin bypass for you.
- **Options (c):** `pull_request` only (never `pull_request_target`), read-only token, no secrets in PR jobs (ENG-GHA-005), require approval for all outside-contributor workflow runs, and no workflow gets signing or provider keys.
- **Recommendation:** The human-reviewer model and fork controls above (Vignesh, Yazhini). On visibility the team has no recommendation. Kaviya: it is your call, and it should be settled **before any workflow is added**. If private, confirm the plan supports protection.
- **If deferred:** The G3 gate (required macOS check) and ENG-BOOT-005 / ENG-GHA-004 evidence cannot be produced, and the handoff stays public by default.

### D-10 — Licensing: product license and dependency license policy `AWAITING HUMAN APPROVAL`
- **Sources:** HD-14, PM-17 #8 (M0-01); AC-SEC-005, ENG-BOOT-009; `REPOSITORY_STRUCTURE.md:11-13` (LICENSE, NOTICE).
- **Questions:** (a) Under what terms is the product and this repo licensed (open, source-available, proprietary)? (b) Which dependency licenses are allowed or denied?
- **Recommendation:** None on (a); it is yours. Kaviya: because the repo is public, this is **already live**. A public repo with no license is generally all-rights-reserved by default, and contributors and forkers have no stated terms. Team will not add a `LICENSE` file until you decide. For (b), a policy is needed before the first dependency is adopted in a spike (see D-18).
- **If deferred:** ENG-BOOT-009 and AC-SEC-005 cannot be evaluated.

### D-11 — First-release boundary and Scope-to-Roadmap mapping `AWAITING HUMAN APPROVAL`
- **Sources:** HD-02, PM-03, PM-04, PC-01, PC-02 (M0-01).
- **Question:** What ships first, and is the terminal part of it? Release 0–3, M0–M8 and P0–P2 are not mapped (`PRODUCT_REQUIREMENTS.md:59` says P1 is the first usable release, but `PRODUCT_SCOPE_AND_PRIORITIES.md:27-35` puts Git, PDF/DOCX, skills and other Mermaid types in Release 2).
- **Options:** A. One first release after M8 containing all P0 and P1; Scope "Release 2" shrinks to P2. B. Release 1 = M0 to M6 plus basic search; Release 2 = Git, PDF/DOCX, skills, other Mermaid types; PRD P1 split into P1a (R1) and P1b (R2); M7 splits into M7a (search) and M7b (Git/export). Either way, add the terminal to Release 1 scope (PRD §6A P0).
- **Recommendation:** B, and terminal in Release 1. Kaviya (it follows Scope's own prioritisation rule, line 47). **Cost:** B re-tiers PRD P1 items, which is a priority change only you can make.
- **If deferred:** M7, M8 and the release gates cannot be planned, and a P0 requirement has no scheduled release.

### D-12 — Requirement IDs, AC priority rule, and ACs with no PRD basis `AWAITING HUMAN APPROVAL`
- **Sources:** HD-04 (part), PM-01/05 (M0-01); IN-01/02/03/05, IN-10 (M0-07); VG-06.
- **Questions:** (a) Approve the requirement ID register (M0-01 Appendix A and B) as the catalog? (b) Approve the AC priority rule: an AC takes the highest priority of the requirements it links to, and security, privacy, data-loss and workspace-cleanliness ACs are P0 regardless? (c) At least 8 ACs have no PRD basis; approve them as engineering or release requirements, or assign requirements? (d) Keep screen IDs (`UX-04`) and reference them in machine files as `SCR:UX-04`, rather than renaming?
- **Recommendation:** Yes to all four. (b) and (d): Iniya. (a): Kaviya. Sidecar versus inline is D-02.
- **If deferred:** The "100% of P0 ACs automated" rule cannot be evaluated, and the validator has no schema.

### D-13 — New and tightened acceptance criteria `AWAITING HUMAN APPROVAL`
- **Sources:** PC-05, PM-06 (M0-01); IN-04, IN-08, IN-09, IN-20 (M0-07).
- **Questions:**
  1. Approve five draft ACs for P0 gaps: AC-WORK-016 (tabs keep state), AC-WORK-017 (visible save state), AC-AI-014 (AI changes are typed operations), AC-TERM-016 (terminal distinct from AI), AC-IO-006 (GitHub-profile validation report). Draft wording is in M0-01 PM-06.
  2. At least 28 PRD behaviours have no AC (IN-04). Approve drafting P1 gap ACs as each milestone is planned?
  3. Tighten the disjunctive criteria (AC-DIAG-008, SVG-004, AI-011, WORK-007, DOC-002) whose pass conditions are ambiguous; Iniya supplies the wording.
  4. AC-DOC-003 says "resize columns", but pipe tables cannot store widths. Options: (i) drop column resize from v1 (columns auto-fit; alignment left/center/right persists in standard GFM); (ii) keep resize as session-only state (app-owned, disposable), with a visible indication and a keyboard command ("Column Width...") so it works without a pointer; (iii) view-only, not persisted, with no further affordance.
  5. Add a release-blocker AC set from `qa/ACCEPTANCE_TESTS.md` §9 (data loss, silent lossy conversion, credential leakage, unapproved remote transmission, destructive AI action without review, inaccessible core workflow)?
- **Recommendation:** Yes to 1, 2, 3 and 5 (Kaviya drafts, Iniya tests). On 4: option (i), drop resize for v1. **Changed by Kaviya in revision 2** from option (iii), which was my original recommendation. Nila's review shows (iii) is a data-trust failure (a drag that works and then resets on reopen) and has no keyboard alternative, which AC-UX-001 requires. Nila recommends (i) and offers (ii) as the alternative. Iniya raised the conflict and gave no recommendation. Either way the same rule should apply to all "layout that does not live in the file" (see D-42). Items 1 to 3 and 5 are unchanged.
- **Dissent recorded:** Nila dissented from the original view-only proposal (UXR-05). Both choices (i) and (ii) interpret an acceptance criterion, so they need your approval.
- **Note on item 1 (Nila UXR-04):** AC-WORK-016 assumes a tabs model. It applies under native window tabbing (D-21 option A). If D-21 ends on option B (no tab bar), the AC is reworded to "switching documents keeps selection, scroll position and unsaved edits".
- **If deferred:** P0 requirements without ACs (tabs, terminal/AI distinction) cannot be accepted, and AC-DOC-003 cannot pass without breaking portability.

### D-14 — Companion definitions document and waiver policy `AWAITING HUMAN APPROVAL`
- **Sources:** PC-04, PM-16 (M0-01); IN-07, IN-19 (M0-07).
- **Questions:** (a) Approve a new companion document that defines terms used inside AC text without editing the AC wording ("core workflows", "supported providers", "declared Markdown profile", "documented lifecycle policy", "narrowly scoped policy", window sizes, fidelity level, and so on)? (b) Who may approve a waiver for a non-automatable AC?
- **Recommendation:** (a) approve. (b) Only you approve waivers, and waivers expire (Iniya). Kaviya concurs.
- **Addition (Nila UXR-07):** the companion document also carries the testable accessibility interpretations from M0-02 F22, F23 and F27: contrast ratios (4.5:1 for text, 3:1 for components), system text-size behaviour, Increase Contrast, Reduce Transparency, Differentiate Without Color, an accessibility audit with zero unwaived issues, a focus-trap test script, the window-size constants, and the privilege-disclosure surface for AC-TERM-009. This makes AC-UX-002/003/004/006/007 testable without changing AC text, and you approve it once.
- **If deferred:** Tests depending on undefined terms stay BLOCKED (IN-07).

### D-15 — Autosave and recovery model `AWAITING HUMAN APPROVAL`
- **Sources:** HD-05, PM-07 (M0-01); UX-F07 and H1 (M0-02); DR-K2 (M0-04); VG-14 (M0-05); Yazhini default #12; YZ-02/03/23.
- **Question:** `AC-DOC-010` cites a "documented autosave policy" that does not exist. What does autosave do?
- **Options:** A. Write the user's file in place on a timer. B. Explicit save plus an external draft and recovery journal. C. Hybrid: in-place autosave on a debounce through the same conflict-checked save path as manual save (never overwriting a conflicted file, which instead flips to a conflict state), plus a recovery buffer in Application Support, suspended during Git operations.
- **Recommendation:** C. Nila (C), Karthik (design is C), Yazhini (C). Vignesh gives no recommendation but ties it to the NSDocument choice (D-21). **Kaviya:** M0-01 originally recommended B; I now support C. **Caveat for you:** C writes the user's file continuously, so a Git working tree changes while the user types, unlike TextEdit-style explicit save. If you want the repository untouched until the user saves, choose B. Sub-decisions: debounce cadence, recovery-buffer retention (D-28).
- **Affects:** FR-WS-005, AC-DOC-010, AC-NFR-004, AC-WORK-006/009/013, UX-04 (status surface), UX-17, UX-22 (save-state surface, M0-02 F02), TD-005.
- **Variant C+ for your consideration (Nila, UXR section 4.3):** C with a Settings switch "Save changes automatically to the file", on by default. Off means the file is written only on Cmd+S and the recovery buffer still protects unsaved work. It answers the Git-noise caveat directly: with it off, the app behaves like B. Cost: one more state in the test matrix, and the "Save changes?" prompt returns in that mode. Karthik must confirm the buffer and conflict-checked save path work identically in both modes. `PROPOSED — HUMAN APPROVAL REQUIRED`. If the cost is judged too high, ship C alone (Nila: the variant is a recommendation, not a condition of her confirmation).
- **UX position (Nila):** confirms C, no dissent. Conditions for C (all technical recommendations unless noted):
  1. **Undo.** Autosave never resets, truncates or reorders the undo history. Undo and redo boundaries are independent of save boundaries. Reloading from disk after an external change clears history for that document with a visible notice; "Keep My Version" keeps it.
  2. **Visible state.** Show a text status ("Saved", "Saving...", "Edited", "Not saved: reason", "Autosave paused: Git operation") in the title or subtitle area, plus the native Edited indicator. Never a dot or color alone. VoiceOver announces only failures. (This is AC-WORK-017.)
  3. **Cmd+S** stays enabled and means "write now".
  4. **Versions and Revert.** The spike decides whether native Versions is kept (verify its store creates nothing in the workspace; D-17's allowlist must name any volume-root directory) or is disabled in favour of "Revert to Last Saved" from the recovery buffer. Nila has not verified this.
  5. **Git-noise mitigation (reduces the caveat, does not remove it):** write on idle after typing stops with a multi-second interval, and on window deactivate, document close and quit; never write if the serialised bytes equal the file on disk; no write on open or view-only actions; **no write during IME marked-text composition**; apply an accepted AI change set in one write; pause writes while a conflict is unresolved or Git holds index locks, with the pause visible.
  6. **Conflict:** a conflicted document shows a document-modal sheet (Reload from Disk, Keep My Version, Compare); other documents keep autosaving.
  7. **Failure states:** disk full, permission denied or volume offline show "Not saved: reason" with retry. On quit after a failed save, one document-modal sheet offers Save As, Keep in Recovery, Discard.
  8. **No close or quit prompts** for a clean autosaved document, except for save failures, unresolved conflicts and running terminal sessions.
- **Team-lead technical rulings relevant here (Arul; not human decisions):** (a) DocumentEngine owns the byte-exact undo history and the editor groups transactions, as a default subject to the SPK-ED-02 result. This is the basis for condition 1. (b) TD-003 is to be resolved in M0, with an editor-surface-only hold point as the fallback and M1 scope unchanged (see D-21).
- **Tie to D-28:** the status text and the quit sheet depend on the recovery retention numbers, so present D-28 together with this item.
- **Timing note:** The TD-005 ADR is an M0-exit item, so this is Tier B. Vignesh lists it as an M1 blocker. M1 cannot be scoped without it either way.
- **If deferred:** M1 scope and the UX-17 conflict/recovery spec cannot be written.

### D-16 — Markdown dialect, GitHub profile, and the SVG storage question `AWAITING HUMAN APPROVAL`
- **Sources:** HD-10, PM-17, PC-08 (M0-01); VG-08 (byte and encoding contract); TD-004.
- **Questions:** (a) Close PRD §9 question 2: SVG diagrams are stored as standalone `.svg` files referenced by relative Markdown image links (already treated as settled by ADR-002:15, AC-SVG-005 and the Blueprint). (b) Approve the process for the Markdown dialect: the spike produces a draft profile, you approve it at M0 exit (gate G6).
- **Recommendation:** (a) yes, now. (b) yes. Kaviya, Karthik (profile follows the spike), Vignesh (byte-identical no-op and an encoding model written into the spike criteria).
- **If deferred:** AC-DOC-003 and AC-DIAG-004 reference a profile that does not exist.

### D-17 — Are OS-created artifacts "application-managed"? `AWAITING HUMAN APPROVAL`
- **Sources:** DR-K1 (M0-04 §4.4); YZ-02 (M0-06).
- **Question:** Do the provenance extended attribute, `.DS_Store` and volume-root directories fall outside "application-managed" for AC-WORK-008/009/014? Approve the allowlist in M0-04 §4.4.
- **Options:** Allowlist (written, tested with a with-and-without-app A/B check) versus no allowlist.
- **Recommendation:** Allowlist. Karthik proposes; Yazhini co-approves. Iniya owns the allowlist file.
- **If deferred:** The isolation harness (M0-19, gate G7) will fail on OS behaviour or hide real violations.

### D-18 — Major dependency approvals needed for spikes `AWAITING HUMAN APPROVAL`
- **Sources:** DR-K8 (M0-04); Aravind Q5 and the Option B framework shortlist (M0-03); Karthik's list at M0-04 ~line 763.
- **Question:** Approve evaluating and, if the spike passes, bundling: Mermaid JS (pinned), xterm.js, a Markdown parser (e.g. swift-markdown / cmark-gfm), SwiftTerm, an Option B editor framework, and Node/npm in CI for Mermaid parse validation.
- **Recommendation:** Approve evaluation per spike, each with the dependency record that `TECHNOLOGY_STRATEGY.md:224` requires (license, maintenance, advisories, transitive graph). Node/npm in CI is the most sensitive item (supply chain); Karthik offers it as an option, Yazhini asks for advisory history per candidate. Needs D-10(b).
- **Evidence request (Nila UXR-13):** any editor-framework or terminal-renderer candidate must report the four hard accessibility gates from M0-02 F21 (VoiceOver read, navigate and edit; IME composition including Tamil; system text services; terminal text exposure or an accessible alternative). A candidate that fails a gate is not presented as an equal option.
- **If deferred:** SPK-MMD-01 is blocked.

### D-19 — ADR acceptance authority and scheduled spike-outcome approvals `AWAITING HUMAN APPROVAL`
- **Sources:** PM-24, PC-12 (M0-01); Aravind "Decision: Human" for TD-003 and TD-010 (M0-03); TD-004/005/006/007/008/013 (human or "architecture + human").
- **Question:** (a) Confirm who may accept ADRs for TDs labelled only "Architecture" (no such approver exists in the charter). (b) Acknowledge that you will be asked to approve TD-003 (editor), TD-004, TD-005, TD-006/007, TD-008, TD-010 and TD-013 after spike reports. Each request will carry the accessibility-gate results described in D-18. D-21 (document and window model) is also reported as an M0-exit spike outcome, from the M0 shell spike (workstream 4); you are asked only if the hybrid model fails its criteria. Team-lead technical ruling (Arul, not a human decision): TD-003 is to be resolved in M0, with an editor-surface-only hold point as the fallback and M1 scope unchanged. (c) Correct TD priorities: TD-018 to P1 (PRD export is P1); TD-016 to P0 (D-06); add TD-022 (bundle ID and Team).
- **Recommendation:** Until you define an approver, treat all such TDs as human-approved (Kaviya). No answer is needed on (b); it is for your calendar.
- **If deferred:** ADRs sit Proposed with no accepting authority, and M0 exit stalls.

### D-20 — Provider choices for the AI prototype `AWAITING HUMAN APPROVAL`
- **Sources:** HD-06 (part), AC-AI-001 "supported providers" (M0-01); TD-013 requires two provider prototypes.
- **Question:** Which two providers does the AI prototype (M0-11h) use, and which providers are in the launch list?
- **Recommendation:** None from the team. The launch list can wait until M5; the two prototype providers are needed at M0-11h.
- **If deferred:** M0-11h cannot start.

### D-42 — What "movement" means for Mermaid diagrams `AWAITING HUMAN APPROVAL`
- **Sources:** UX-F42, H3 (M0-02); DR-K7 (M0-04); VG-18 (M0-05). Concerns AC-DIAG-007 and the workspace-isolation rule.
- **Options:** (1) Semantic movement only (reorder, reconnect, subgraph membership), auto-layout, with an explicit conversion to SVG for freeform layout. (2) Also keep positions in app storage, which are lost on clone. (3) Store positions in the workspace (violates ADR-004).
- **Recommendation:** Option 1, with 2 as a later enhancement ("v1 uses auto-layout only"). Nila, Vignesh, Karthik. Users are told layouts are not persisted. Needed before M3, but moved to Tier B in revision 2 because the M0 Mermaid spike (workstream 7) tests interactive editing and would otherwise build the wrong affordance.
- **Spike assumption (Nila UXR-01):** until you answer, the M0 spike assumes option 1 and must not implement free-drag node positioning.
- **UX consequence of option 1:** the canvas must not offer a free-drag gesture that does not persist, because a drag that resets on reopen is a data-trust failure. Users can reorder, reconnect and regroup; layout is always automatic. "Users are told layouts are not persisted" is not enough on its own, because the affordance itself must not promise persistence. The same rule applies to table column resize (D-13 item 4).

---

# TIER C — Blocks M1

### D-21 — Document model and window/tab model `AWAITING HUMAN APPROVAL` (conditional)
- **Sources:** UX-F29, UX-F30, H7, H8 (M0-02); VG-14 (M0-05); PM-22(a).
- **Question:** Record the intended model: a workspace controller with one NSDocument subclass per Markdown file (hybrid), and a tab model. You are asked only if the team ends on a custom in-window tab bar or a fully custom document model, which would be a material departure from native conventions.
- **Tab options (Nila M0-02 F30; separated in revision 2):** **A** native window tabbing, each document its own window sharing the workspace (recommended). **B** one window where the sidebar selects the document and there is no tab bar (acceptable fallback, but it needs an interpretation of PRD "or an equivalent native-feeling model"; AC-WORK-016 would then be reworded, see D-13). **C** a custom in-window tab bar (the only option that needs your approval).
- **Tiering (revision 2):** the question stays Tier C. The *outcome* is an M0-exit spike result: the M0 shell spike (workstream 4) evaluates the hybrid model and native tabbing and reports at M0 exit, and D-15's variant C depends on it. Listed in D-19(b).
- **Related team-lead ruling (Arul, not a human decision):** TD-003 (editor surface) is to be resolved in M0, with an editor-surface-only hold point as the fallback and M1 scope unchanged. The default for undo is in D-15.
- **Recommendation:** Hybrid document model; option A (Nila prefers it if the workspace controller works across windows); defer option C. Spike must prove AC-WORK-006/013 and AC-WORK-008/009.
- **If deferred:** M1 shell work (Aravind) has no model to build.

### D-22 — Remove the five named layout modes from the M1 baseline `AWAITING HUMAN APPROVAL`
- **Sources:** UX-F32, H6 (M0-02).
- **Recommendation:** Approve removal; provide independent show/hide for sidebar, inspector, AI and terminal plus Focus mode. Presets can return later as saved layouts. Nila. Kaviya concurs.
- **Affects:** UX spec §4, UX-03. **If deferred:** UX-03 and UX-20 cannot be finalised.

### D-23 — Opt-in "Show Source" and a source-level repair path `AWAITING HUMAN APPROVAL`
- **Sources:** UX-F43, H4 (M0-02).
- **Question:** Approve a Show Source command (opt-in, read-only by default for unsupported constructs, editable for Mermaid and unsupported blocks after confirmation)? It adds an escape hatch to the "no markup knowledge needed" promise.
- **Options:** Approve; or reject and state that external editing is the repair path (then UX-17 conflict handling carries more weight).
- **Recommendation:** Approve. Nila.
- **One shared pattern (Nila UXR-10):** Show Source (D-23), non-UTF-8 read-only (D-29) and active SVG content (D-41) are three reasons something is not editable. They use one inline text banner naming the reason and the available action ("This file uses a different text encoding. Opened read-only."), never color alone, readable by VoiceOver, not modal.
- **If deferred:** invalid or unsupported blocks are dead ends.

### D-24 — Onboarding length and the remote-AI default `AWAITING HUMAN APPROVAL`
- **Sources:** UX-F44, H5 (M0-02); HD-06 (part), PM-18 (M0-01); YZ-10 (M0-06).
- **Question:** Approve a shortened first-run (create or open a workspace, land in a document) with AI and privacy deferred to first use, and the default that **no document content leaves the device until you choose**? First AI use shows a sheet: on-device, **ask before remote use** (recommended), or a configured provider. *(Reworded in revision 2 from "Ask each time", which implied a prompt per request. The exact behaviour of "ask before remote use" is defined by D-35: persistent consent per provider and workspace, re-prompting on provider change or wider scope. Approving D-24 therefore pre-answers part of D-35, so please read them together.)*
- **Accessibility condition (Nila UXR-02):** on the first-use sheet the default button is the non-remote choice, the remote choice is never pre-focused, and VoiceOver reads provider and scope before the buttons.
- **Recommendation:** Approve. Nila, Kaviya, Yazhini. **Affects:** UX-01, UX-12, AC-AI-006, AC-SEC-004. **If deferred:** UX-01 cannot be finalised for M1.

### D-25 — File operations: delete and rename semantics `AWAITING HUMAN APPROVAL`
- **Sources:** HD-12, PM-22(c)(d) (M0-01); YZ-28(c) (M0-06); AC-WORK-007.
- **Questions:** (a) Delete moves to the system Trash (`FileManager.trashItem`). On volumes without Trash, require a stronger confirmation. Never create an in-workspace trash folder. (b) Does rename or move rewrite links in other documents?
- **Options for (b):** warn only (identify affected references, as AC-WORK-007 allows); or rewrite with a preview and one journal for the multi-file apply.
- **Recommendation:** (a) yes. (b) M1 warns only; rewriting with preview comes in M2 (Kaviya). Vignesh and Yazhini: one journal mechanism under TD-005 for multi-file apply. Nila (UXR section 5): the warning is a sheet listing the affected documents, and Cmd+Z in the sidebar undoes file operations.
- **If deferred:** AC-WORK-007 cannot be tested.

### D-26 — Symlink policy `AWAITING HUMAN APPROVAL`
- **Sources:** Yazhini default #11, YZ-21 (M0-06/06b); VG-12 (M0-05); ADR-004:106 ("with a defined policy").
- **Options:** Follow everywhere; follow only when the target is inside the workspace root or a user-granted location; never follow.
- **Recommendation:** The middle option. Saves write to the target so the link survives; AI never writes through links. Yazhini; Vignesh agrees it is a joint security and integrity matter and needs your decision.
- **If deferred:** Rename-replace can destroy links, and writes can escape scope.

### D-27 — Workspace trust model and Git execution `AWAITING HUMAN APPROVAL`
- **Sources:** YZ-04, YZ-17, Yazhini default #7 (M0-06/06b); VG-20 (withdrawn into YZ-04).
- **Question:** Do untrusted repositories open in a restricted mode until you trust them (no Git config or hook execution, no remote content, no AI write tools, no workspace profiles; the terminal still works)? App-initiated read-only Git always uses hardened `-c` overrides and `--no-optional-locks`, because `git status` can execute `core.fsmonitor` from a repo config.
- **Recommendation:** Yes. Yazhini; Vignesh accepts. Hooks and config execution only on a user-initiated commit in a trusted workspace (Git commit ships in M7 with the trust model).
- **If deferred:** The first automatic Git call (for example sidebar status) can run code from a cloned repository.

### D-28 — Retention of app-held user content `AWAITING HUMAN APPROVAL`
- **Sources:** YZ-23, Yazhini default #9 (M0-06/06b); Karthik's note on recovery buffers (M0-04 ~line 249).
- **Recommendation:** Recovery buffers deleted on successful save; AI history capped (for example 30 days) with a Clear history command; all such files mode 0600; no document content in state restoration. The Clear derived data command must not delete unsaved user content without confirmation (Karthik). Needs your approval of the retention numbers.
- **If deferred:** Recovery storage (M1) has no retention rule.

### D-29 — Non-UTF-8 files `AWAITING HUMAN APPROVAL`
- **Sources:** DR-K4 (M0-04).
- **Options:** Refuse; open read-only; preserve the encoding on save.
- **Recommendation:** Karthik: detect and refuse or read-only until policy exists. Kaviya: open read-only with a clear banner for M1, and consider encoding-preserving save later. Vignesh (VG-08) owns the byte-level policy.
- **If deferred:** Risk of silent corruption on save (DI-06).

### D-30 — Staged application of AC-WORK-008…015 and the M1 AC scope `AWAITING HUMAN APPROVAL`
- **Sources:** VG-21 (M0-05); PM-14 (M0-01).
- **Question:** AC-WORK-009 lists AI, terminal and indexing, which do not exist in M1. Approve that these suites are parameterised by subsystem, re-run at M5, M6 and M7, and that M1 claims only what exists? And approve the M1 AC list in M0-01 PM-14?
- **Recommendation:** Yes. Kaviya, Vignesh, Iniya (no AC wording changes). Vignesh classes it PCH/DD; I class it a test-design interpretation. Please confirm.
- **If deferred:** M1 exit cannot be judged.

### D-31 — Priority and scope reconciliations `AWAITING HUMAN APPROVAL`
- **Sources:** PC-06, PC-07, PC-12, PM-13 (M0-01).
- **Items:** (a) Recents: split into "recent workspaces and relink" P0 and "pinned" P1 (UX-02 is P0, PRD says P1, M1 needs relink for AC-WORK-012). (b) UX-05 Outline: P1, aligned to PRD and M2. (c) UX-06 command palette has no PRD requirement; give it an ID and priority. (Nila UXR-12, on (a): keep File > Open Recent and the Dock menu as the primary route; Home is a welcome window shown only when no workspace window is open; pinned items must not duplicate the sidebar. No decision needed.) (d) SVG editing: committed (PRD P1) versus "if the spike succeeds" (Scope). (e) DOCX: mandatory (PRD, AC-IO-005) versus "if quality meets need" (Roadmap); TD-018 to P1. (f) Terminal ACs mapping to P1 requirements (AC-TERM-007/008/015) gate M6 strictly unless downgraded.
- **Recommendation:** Kaviya: (a), (b) as stated; (c) add as P1; (d) and (e) your call; (f) keep strict.
- **If deferred:** The inventories keep contradicting each other.

### D-32 — Workspace behaviours and states not yet specified `AWAITING HUMAN APPROVAL`
- **Sources:** PM-22 (a), (b), (g), (h), (i) (M0-01); UX-F09 (M0-02).
- **Questions:** One workspace per window? Which file types appear and open? Authored sample-workspace content? Which volumes are supported (iCloud Drive, network, external)? Case-insensitive collisions, very large and read-only files?
- **Recommendation (a proposal, not a team consensus; wording amended per Nila UXR-04):** One workspace per window, where several windows may show the same workspace as native tabs (D-21 option A); `.md` plus common image types; local APFS volumes supported and others best-effort with a warning. Kaviya.
- **If deferred:** Spec gaps surface mid-M1.

### D-33 — Telemetry, crash reporting and export metadata `AWAITING HUMAN APPROVAL`
- **Sources:** HD-13 (part), YZ-24, Yazhini default #10, YZ-28(e).
- **Recommendation:** Off by default, opt-in only, never any document content; minimal documented metadata in PDF/DOCX exports. Yazhini, Kaviya.
- **If deferred:** Logging design from M1 has no default.

---

# TIER D — Later milestones

### D-34 — Local-model fallback, Apple PCC, and local-model strategy `AWAITING HUMAN APPROVAL`
- **Sources:** Yazhini default #1; DR-K6; AC-AI-005; PRD §9 #6 and TD-014.
- **Question:** When the local model is unavailable: none, ask each time, or automatic remote? Is Apple Private Cloud Compute treated as remote for consent?
- **Recommendation:** No fallback, with a one-time explicit "run remotely" action (Yazhini); treat PCC as remote until a primary-source privacy statement is attached (Karthik, Yazhini). Needed by M5.

### D-35 — Remote-transmission consent model `AWAITING HUMAN APPROVAL`
- **Sources:** Yazhini default #2, YZ-10; UX-F45, H5.
- **Options:** Once globally; per provider; per provider and workspace; per request.
- **Recommendation:** Per provider and workspace, persistent and revocable, re-prompting when scope widens; a persistent "On device or Remote: provider, scope" chip; file names, paths and the tree count as content. Yazhini, Nila. Needed by M5. Note (revision 2): the first-use wording in D-24 ("ask before remote use") means this model, not a prompt per request. Nila accepts this matrix as the better statement and offers that D-35 could move to Tier C beside D-24 if you prefer to answer them together.

### D-36 — Remote resources in documents and AI previews `AWAITING HUMAN APPROVAL`
- **Sources:** Yazhini default #3, YZ-08.
- **Recommendation:** Blocked with a per-document allow; never loaded in AI previews. Yazhini. Needed by M2.
- **UX requirement (Nila UXR-11):** a blocked image shows a placeholder with its alt text and a keyboard-reachable "Load Remote Content" control; the per-document allow is visible and revocable. Without it, blocked images are blank gaps, which is also an accessibility defect.

### D-37 — Secret exclusion from AI context `AWAITING HUMAN APPROVAL`
- **Sources:** Yazhini default #4, YZ-11.
- **Recommendation:** A visible default exclusion list (`.git`, dotenv files, keys, Git-ignored files), overridable per file. Needed by M5.

### D-38 — Keychain sync and storage class `AWAITING HUMAN APPROVAL`
- **Sources:** Yazhini default #5, YZ-12.
- **Recommendation:** This device only; no iCloud Keychain sync. Needed by M5.

### D-39 — AI shell execution policy and terminal quit behaviour `AWAITING HUMAN APPROVAL`
- **Sources:** HD-11 (part), AC-TERM-006/010 (M0-01); YZ-15, Yazhini default #6.
- **Options (AI commands):** always ask; opt-in allowlist of exact arguments; disabled in v1. **Quit:** confirm when sessions run, or terminate silently.
- **Recommendation:** Always ask; allowlist opt-in only; commands run in a separate process; the AI cannot read terminal scrollback; confirm on quit with running sessions. Yazhini, Kaviya. Needed before M6. Approval surface (Nila UXR-14): a document-modal sheet attached to the active window, showing the exact command and working directory, with "Don't Run" as the default, reachable even when the AI panel is hidden.

### D-40 — Terminal launch-profile storage `AWAITING HUMAN APPROVAL`
- **Sources:** PC-10, PM-19 (M0-01); YZ-28(a); Vignesh answer 6 (M0-05b).
- **Question:** Profiles live only in application storage (keyed by workspace) and are never read from the repository?
- **Recommendation:** Yes. Kaviya, Yazhini. Vignesh: ADR-004 already allows it; only the PRD wording (lines 196, 204) and UX-19:40 need approval. Needed before M6.

### D-41 — SVG active content when saving after an edit `AWAITING HUMAN APPROVAL`
- **Sources:** DR-K5 (M0-04); YZ-19(c), Yazhini default #8; Vignesh answer 2.
- **Options:** Preserve on disk and flag; strip on save; refuse to edit.
- **Recommendation:** Preserve verbatim, flag as "active content, not rendered", with an explicit "Remove active content" command through the reviewable edit path. Sanitise only the render and export copy. The editor treats active nodes as opaque byte segments. Karthik, Yazhini, Vignesh. Stripping would conflict with AC-SVG-004. Needed by M4.

### D-43 — First Mermaid flowchart subset and next diagram types `AWAITING HUMAN APPROVAL`
- **Sources:** HD-15, PM-17 #3 and PM-15 (unplaced P1 diagram types).
- **Recommendation:** Decide after the TD-007 spike. Needed by M3.

### D-44 — Performance and reliability thresholds; usability metric protocol `AWAITING HUMAN APPROVAL`
- **Sources:** HD-16, PM-26 (M0-01); IN-06 (M0-07); YZ-27 (M0-06) with candidate numbers.
- **Recommendation:** Ratify after M0-18 benchmarks produce baselines; candidate numbers in YZ-27 are proposals only. Define the first-time-user study protocol before M8. Karthik and Aravind baseline; you approve the numbers.

### D-45 — Brand positioning versus product scope `AWAITING HUMAN APPROVAL`
- **Sources:** HD-08, PM-11, PC-09.
- **Question:** Does the brand ("writing and ideation at the centre") imply new scope, or is it positioning on the existing scope?
- **Recommendation:** Positioning only for M0 to M6, and re-align PRD §1 wording (suggested wording in M0-01 PM-11). Revisit before M3.

### D-46 — Localisation and Tamil script `AWAITING HUMAN APPROVAL`
- **Sources:** HD-13 (part); AR-22, Q7, AR-07 (M0-03); UX-F28 (M0-02).
- **Questions:** Is Tamil a supported UI language? Tamil typography defaults? Pronunciation hint for accessibility?
- **Recommendation:** Tamil fixtures in the corpus now (already a technical recommendation, no approval needed); UI localisation scope deferred; use string catalogues so it stays possible; set a pronunciation hint only after you confirm the pronunciation. Needed by M2.

### D-47 — Export fidelity, pagination and Git depth `AWAITING HUMAN APPROVAL`
- **Sources:** PM-17 #4/#5/#7 (PRD §9); TD-018, AC-IO-004/005.
- **Questions:** Continuous canvas only or a paginated print preview? PDF/DOCX fidelity level? Git depth (status only, or basic commit)?
- **Recommendation:** Decide after the M7 spike. Continuous canvas by default (UX spec §6). Git commit ships only with the workspace trust model (D-27).

---

## Appendix — Source-to-item index (nothing dropped)

| Source | Item(s) |
|---|---|
| **M0-01** HD-01 / HD-02 / HD-03 (reserved) / HD-04 | D-02 / D-11 / merged into D-11 / D-12, D-13 |
| HD-05 / HD-06 / HD-07 | D-15 / D-20, D-24 / D-05, D-06 |
| HD-08 / HD-09 / HD-10 | D-45 / D-07 / D-16 |
| HD-11 / HD-12 / HD-13 | D-39, D-40 / D-25 / D-33, D-46 |
| HD-14 / HD-15 / HD-16 | D-10 / D-43 / D-44 |
| PC-01, PC-02 / PC-03 / PC-04 | D-11 / D-02 / D-14 |
| PC-05 / PC-06, PC-07 / PC-08 | D-13 / D-31 / D-16 |
| PC-09 / PC-10 / PC-11 / PC-12 / PC-13 | D-45 / D-40 / D-06 / D-31 / within PM authority except G6 (D-16) and G10 (D-01) |
| PM-18 / PM-22 / PM-24 / PM-26 | D-24 / D-32 / D-19 / D-44 |
| **M0-02** H1 / H2 / H3 / H4 | D-15 / D-06 / D-42 / D-23 |
| H5 / H6 / H7, H8 | D-24, D-35 / D-22 / D-21 |
| **M0-03** AR-10 / AR-22 | D-06 / D-46 |
| Q1 / Q2 / Q5 / Q6 / Q7 | D-05 / D-06 / D-18 / D-07 / D-46 |
| TD-003 and TD-010 "Decision: Human" | D-19 |
| **M0-04** DR-K1 / K2 / K3 / K4 | D-17 / D-15 / D-06 / D-29 |
| DR-K5 / K6 / K7 / K8 | D-41 / D-34 / D-42 / D-18 |
| **M0-07** IN-03 / IN-08 / IN-09 | D-12 / D-13 / D-13 |
| IN-14 / IN-19 / IN-20 | D-03 / D-14 / D-13 |
| IN-01, 02, 04, 05, 06, 07, 10 (supporting) | D-12, D-13, D-44, D-14, D-12 |
| **M0-05/05b** VG-01 / VG-02 / VG-03 | D-03 / D-04 (local), D-09 (server) / D-09 |
| VG-06 / VG-07 / VG-14 | D-02, D-12 / D-03 / D-15, D-21 |
| VG-15 / VG-18 / VG-21 | D-05, D-06, D-07 / D-42 / D-30 |
| VG-22 / VG-26 / VG-12 (symlink) | D-01 / D-04 / D-26 |
| 05b answers 2 and 6 | D-41, D-40 |
| **M0-06/06b** YZ-04 / YZ-05 / YZ-06 | D-27 / D-04, D-09 / D-04, D-09 |
| YZ-08 / YZ-10 / YZ-11 / YZ-12 | D-36 / D-24, D-34, D-35 / D-37 / D-38 |
| YZ-15 / YZ-17 / YZ-19(c) / YZ-23 | D-39 / D-27 / D-41 / D-28 |
| YZ-24 / YZ-25 / YZ-26 / YZ-27 / YZ-28(a), (c), (e) | D-33 / D-06 / D-08 / D-44 / D-40, D-25, D-33 |
| Yazhini defaults #1 / #2 / #3 / #4 / #5 | D-34 / D-35 / D-36 / D-37 / D-38 |
| #6 / #7 / #8 / #9 / #10 | D-39 / D-27 / D-41 / D-28 / D-33 |
| #11 / #12 / #13 / #14 | D-26 / D-15 / D-08 / D-04 |
| Arul: public repo, fork PRs, confidentiality, licensing | D-09, D-10 |

**Not in this pack (no human decision needed):** pure technical recommendations in the reports (for example CI template hardening, test inventory, journal design, PTY child hygiene) go through M0-08 and the normal review path. Items my authority covers (backlog and exit-gate refinements) are in M0-01 §7 and PM-08.

**Limits:** I read the decision sections of each report and the evidence behind each recommendation, not every line of the 4,400 lines of audit material. If a report's body holds a human-reserved item missing from its own decision table, it may be missing here. Nila should review the UX items (D-15, D-21 to D-24, D-42) before this goes to the owner.
