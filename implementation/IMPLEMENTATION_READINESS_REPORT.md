# IYAL — Implementation Readiness Report (M0-08)

**Author:** Arul (team lead), synthesizing seven specialist audits and two reviewer reconciliations
**Date:** 2026-12-06
**Baseline inspected:** `main` at `6a7e07a` (documentation-only handoff; 68 files; no source code)
**Status:** For product-owner review at the **M0 approval checkpoint**. Nothing in this report changes an approved requirement, acceptance criterion or ADR.

## 0. Verdict

**This handoff is not ready for feature implementation, but it is ready for the M0 spikes once the Tier A decisions are made.**

The product invariants are strong, consistent and testable in principle:
- ordinary files
- no workspace pollution (ADR-004)
- reviewable typed AI changes
- a real PTY terminal
- acceptance-first development

What is missing is the **traceable, approved baseline** and the **enforcement machinery** the governance documents assume. Specifically:
- **No requirement IDs exist.** No acceptance criterion carries a requirement link, a milestone, or (with 8 exceptions) a priority.
- **The approval state is ambiguous.** The requirements are v0.2 ("baseline for discovery"), the acceptance spec is v0.1 with TBD thresholds, ADR-001 to ADR-003 are Proposed, and versions v0.5, v0.7, v0.9 and v1.0 are all cited.
- **The commit gate cannot run in cloud.** It must run in a cloud-first team, but cannot build with Xcode on Linux.
- **Governance is honour-based.** Hooks can be bypassed, reviewers have Bash, any agent can edit `acceptance/`, and the CI template fails open.
- **Three distribution and platform decisions are unmade.** Minimum OS, sandbox versus terminal, and bundle identity are all needed before an Xcode project can exist.

Both independent reviewers return **CHANGES REQUIRED**. They agree on one combined blocker list (§6).

## 1. Audit sources

| Task | Owner (model verified) | Report | Findings |
|---|---|---|---|
| M0-01 Product audit | Kaviya (claude-sonnet-5-5) | `implementation/audit/M0-01-PRODUCT-AUDIT.md` | 26 (9 P0) |
| M0-02 UX/HIG audit | Nila (claude-sonnet-5-5) | `…/M0-02-UX-HIG-AUDIT.md` | 48 |
| M0-03 Shell/editor spike plan | Aravind (claude-sonnet-5-5) | `…/M0-03-SHELL-EDITOR-SPIKE-PLAN.md` | 22 |
| M0-04 Core systems spike plan | Karthik (claude-sonnet-5-5) | `…/M0-04-CORE-SYSTEMS-SPIKE-PLAN.md` | 35 + 50-item data-integrity register |
| M0-05 Architecture review | Vignesh (claude-opus-5-5) | `…/M0-05-ARCHITECTURE-REVIEW.md` (+ `M0-05b` reconciliation) | 29 |
| M0-06 Security review | Yazhini (claude-opus-5-5) | Held privately; see `…/M0-06-SECURITY-REVIEW-HELD-PRIVATELY.md` | 28 |
| M0-07 Acceptance/traceability | Iniya (claude-sonnet-5-5) | `…/M0-07-ACCEPTANCE-TRACEABILITY-AUDIT.md` | 20 + M0-13 checklist |
| M0-08a Module contracts | Karthik draft, Aravind review | `…/M0-08a-MODULE-CONTRACT-AGREEMENT.md` | contracts C0–C18 |
| M0-16 Human decision pack | Kaviya (+ Nila UX review in `M0-16b`) | `…/M0-16-HUMAN-DECISION-PACK.md` | 47 decisions, 8 in Tier A |

Models were verified from session transcripts by checking the model field on every teammate turn. Every turn matched the mandated allocation.

## 2. Requirement completeness

| Measure | Value | Source |
|---|---|---|
| Requirement IDs in the requirements doc | **0** | PM-01, IN-01, VG-06 |
| Prioritised requirement bullets | 55 (26 P0 / 23 P1 / 6 P2) | M0-01 §1 |
| Unprioritised normative bullets | 56 | M0-01 §1 |
| Acceptance criteria | 92 `AC-*` + 26 `ENG-*`; no duplicates or gaps | IN, M0-07 §1.2 |
| AC with priority | 8 of 92 (AC-WORK-008…015) | IN-02/03 |
| Requirement behaviours with no AC | ≥ 28, incl. multi-document tabs (P0) and terminal-vs-AI distinction (P0) | IN-04 |
| `qa/ACCEPTANCE_TESTS.md` bullets without an AC | 71 | M0-07 §1.6 |
| Screens specified | 7 of 19; 6 missing are P0 (UX-02, 05, 06, 08, 12, 17) | UX-F01, IN-11 |
| Numeric thresholds TBD | NFR-001/002/003/005, WORK-006, DOC-010 autosave, UX-006 window sizes, SEC-005 | IN-06 |

**Proposed resolution:**
1. Kaviya's Appendix A (M0-01) is a ready-made requirement-ID register.
2. Assign IDs as metadata in a sidecar catalogue, with no wording change (D-02, D-12).
3. Then derive AC priority from the highest linked requirement priority (IN-03, D-12).

## 3. Contradictions and ambiguous wording

The full logs are in M0-01 §3 (C1–C14) and M0-07 §2. The material items:

| # | Contradiction | Proposed handling |
|---|---|---|
| C1/C2 | The requirements say P1 is the first usable release, but the scope doc puts P1 items in Release 2. The P0 terminal appears in no release. | D-11 (human) |
| C7/C8/C12 | Product name ("Visual Documentation" vs IYAL) and handoff version (v0.5 / v0.7 / v0.9 / v1.0) disagree across docs | D-02, D-07; sweep in M0-22 after decisions |
| C9 | Requirements "workspace-specific profiles" vs ADR-004 ban on project config | Wording-only fix, needs human approval; ADR-004 already allows profiles in Application Support (Vignesh, M0-05b Q6) |
| C10 | Requirements say AI preview is only for "document-wide or multi-block" changes; AC-AI-007 and CLAUDE.md say all | Treat the stricter AC as authoritative; owner to confirm |
| VG-22 | The kickoff prompt says stop before scaffolding; START_TEAM_PROMPT says proceed autonomously; the blueprint says approval before M1 | **D-01 (Tier A)** |
| IN-13 | Gate modes differ: pipeline doc `fast` vs QE plan `static/unit/acceptance/pr` | `QUALITY_GATE_DESIGN.md` adopts the QE-plan superset |
| PM-07/UX-F07/VG-14 | AC-DOC-010 cites a "documented autosave policy" that does not exist | D-15 (human); team recommends the hybrid model |
| UX-F42/DR-K7 | AC-DIAG-007 "movement" cannot be persisted under ADR-004 without diagram-source changes | D-42 (human) |
| Repo visibility | `execution/CLOUD_SESSION_START.md:5` requires a **private** repository; `rmaheedharan/iyal` is **public** (HTTP 200 unauthenticated, 2026-12-06) | **D-09, answer early.** Handoff contents are already publicly readable. |
| Runner | Policy names `macos-26`; this Mac has Xcode 27.2 / SDK 27.2 | D-05 + TD-019 |

## 4. Acceptance criteria with missing or weak automation

M0-07 §3 classifies every criterion:
- **U:** unit
- **I:** portable integration
- **X:** hosted macOS XCTest/XCUITest
- **H:** human-judged
- **P:** personal Mac

Key results:
- **17 criteria need the personal Mac**: 4 definitely and 13 provisionally, pending a hosted-runner capability spike (E-17). These cover VoiceOver, IME, perceived latency, Keychain prompts and signing.
- Criteria with **disjunctive or unprovable wording** are quoted, with suggested wording marked `PROPOSED — HUMAN APPROVAL REQUIRED`. Examples are "native", "fast" and "intuitive". These go to D-13 and D-14.
- **Cloud vs gate:** criteria in classes X/P/H can never be proven in a Linux commit. They must be reported `DEFERRED_TO_CI`/`NOT_RUN` and never `PASS` (IN-14 → D-03).
- **The release-blocker list** in `qa/ACCEPTANCE_TESTS.md` §9 is not a set of criteria. A release-blocker AC set is proposed (IN-20 → D-13).
- **ENG-TEAM-001…008 have no gate or test mapping** (IN-12).

## 5. Missing UX states and accessibility contracts

These come from Nila's M0-02 report.
- **Missing specs:** 12 screens are unspecified. UX-17 (recovery/conflict) and UX-02 (home/recent) block M1.
- **No menu or shortcut map exists**, although UX-19 cites an "approved shortcut map". The terminal creates Tab/Esc focus traps that conflict with AC-UX-003 (UX-F14/F15).
- **Missing states:** most specs lack:
  - empty, loading, permission-denied, external-change and conflict, large-file, read-only and offline states
  - explicit VoiceOver/rotor, Reduce Motion/Transparency, Increase Contrast and Full Keyboard Access contracts
- **Embedded-surface accessibility:** the WKWebView editor option and the terminal must have accessibility as a **hard gate** in their spikes (UX-F21). This is adopted in `TECHNICAL_SPIKE_PLAN.md` SPK-ED and SPK-TERM-UI-01.
- **Undecided native models:**
  - NSDocument vs a custom document model, and native window tabs vs a custom tab bar (UX-F29/F30, D-21).
  - NSDocument autosave/versions is also a workspace-pollution risk (YZ-02). SPK-SHELL-01 includes an NSDocument negative control.

## 6. Security, privacy and data-integrity risks: consolidated blocker list

This list was agreed by Vignesh and Yazhini (M0-05b/M0-06b). Items marked [H] need the product owner.

**Blocks M0 start**, before any gate or spike code is committed:
1. Single approval-checkpoint rule (VG-22) [H] → D-01
2. Requirement IDs and pinned spec baseline (VG-06) [H] → D-02
3. Environment-aware gate profiles; `DEFERRED_TO_CI` never counts as PASS (VG-01/IN-14) [H] → D-03
4. Bootstrap exception for the gate's own commits (VG-07) [H] → D-03
5. Agent deny rules, PreToolUse hook, reviewer Bash allowlist, write-blocking of protected paths (YZ-05 local part / VG-26) [H, settings change] → D-04
6. No repository or organization secrets; signing secrets only in a protected Environment (YZ-06) [H] → D-04
7. Mac runner account isolated before the first Mac connection (YZ-26) [H] → D-08. Yazhini rates this M0-start; Vignesh did not list it. **Arul's ruling: adopt it as a precondition of the first Mac connection, not of cloud work.**
8. Byte, encoding and offset model written into the TD-004 spike criteria (VG-08). Done in `TECHNICAL_SPIKE_PLAN.md` and proposed ADR-007.

**Blocks M0 exit:**
- CODEOWNERS and a ruleset with no bypass actors (VG-02/YZ-05 server part)
- GitHub plan, review model and visibility (VG-03) [H] → D-09
- CI fail-open fixes before activation (VG-04/YZ-07)
- Expected-vs-executed test inventory (VG-05)
- Named owners, with no self-verification of the gate (VG-24/25)
- TD-001, TD-002, TD-015, TD-022 and the bundle ID decided before the Xcode project (VG-15/YZ-25) [H] → D-05, D-06, D-07
- The TD-005 leak-path inventory and journal-based cleanup (YZ-02/03, VG-13), or an explicit hold point that blocks M1

**Blocks M1:**
- Joint Editor↔DocumentEngine contract (VG-10)
- Re-parse invariant (VG-09)
- Concurrency/isolation map (VG-11)
- Save, identity and path policy, including symlinks (VG-12/YZ-21/YZ-13) [H for symlinks]
- Autosave model (VG-14) [H]
- Hermetic cleanliness harness (YZ-01; `git status --porcelain` alone cannot prove cleanliness)
- Hardened Git invocation before any automatic Git call (YZ-04: an untrusted `.git/config` can execute code)

**Milestone-entry items:**
- YZ-08…12, 15, 17 before M5 (AI): remote-resource exfiltration, local-model transport enforcement, consent defaults, secrets in AI context, Keychain class
- YZ-14/16 before M6 (terminal)
- YZ-18 before M3
- YZ-19 before M4

**Evidence from this Mac** (Karthik's read-only probes):
- `Data.write(.atomic)` creates a visible `<file>.sb-*` sibling inside the workspace during save. The common save idiom therefore violates ADR-004 as written, and is rejected as a save path.
- The OS attaches a `com.apple.provenance` xattr to written files. Whether this counts as app-managed state is human decision D-17.
- The SDK exposes `PrivateCloudComputeLanguageModel` alongside the on-device model. It is treated as remote (D-34).

## 7. Findings by classification

### 7.1 Confirmed by existing specifications (no approval needed; team proceeds)
- ADR-004 workspace isolation is accepted and binding. The save, recovery and cleanliness work makes it testable (YZ-01/02, KS-12/13).
- The typed, reviewable, reversible AI change-set model. A single journal shared with multi-file rename is the agreed mechanism (proposed ADR-006).
- The real PTY terminal, separate from AI. `openpty` + `posix_spawn(SETSID)` was verified working on this Mac.
- No silent local→remote fallback. A transport-layer locality check is required (YZ-09, SPK-AI-02 canary).
- Acceptance-first development with a fail-closed gate, and CI as the authority (pipeline doc §2).
- The GitHub-hosted macOS runner is primary; the personal Mac is used only for hosted-runner gaps.

### 7.2 Recommended technical choices (team authority; recorded as PROPOSED until spikes and review)
- **Shell:** SwiftUI `App` with an `NSApplicationDelegateAdaptor`, and a workspace-keyed `WindowGroup` rather than `DocumentGroup`. The split layout is decided by experiment (AR-01/02).
- **Source model:** a byte-exact span model with original bytes retained (proposed ADR-007). The parser sits behind an adapter.
- **Saving:** stage outside the workspace on the same volume, then `replaceItemAt`/`RENAME_SWAP` under coordination, with a single external journal (proposed ADR-006).
- **Terminal:** the view attaches to a session and does not own it (AR-08), so hide and detach work. The emulator is chosen by spike.
- **Concurrency:** `DocumentSession` is a `@MainActor` facade over a `Sendable` value core (M0-08a, VG-11).
- **Quality gate:** a bash dispatcher plus a stdlib-only Python validator over a TOML catalogue, with environment profiles and a single required check `gate / decision` (`QUALITY_GATE_DESIGN.md`, proposed ADR-008).
- **Git:** always use `--no-optional-locks` plus hardened `-c` overrides for app-initiated Git calls.
- **Mermaid and SVG:** keep source bytes on disk; sanitize only the render/export copy. Render in a WKWebView with network disabled and a content-rule list.

### 7.3 Decisions requiring human approval
There are 47 items in `implementation/audit/M0-16-HUMAN-DECISION-PACK.md`. **Tier A (answer first):**

| ID | Decision | Team recommendation |
|---|---|---|
| D-01 | When the team stops for approval during M0 | Stop once now (M0 scope plus Tier A), then work autonomously until the M0→M1 boundary |
| D-02 | Approve the spec baseline; requirement IDs as sidecar metadata | Approve with the open items listed; sidecar IDs |
| D-03 | Meaning of "gate passed" under cloud-first; bootstrap exception | Environment profiles + 4 non-deferrable security checks; scoped exception |
| D-04 | Agent permission controls; no-secrets rule | Approve all |
| D-05 | Minimum macOS and Intel support | **No team recommendation; owner's audience call** |
| D-06 | Distribution: Developer ID, unsandboxed, full terminal | Yes, as a working assumption pending SPK-SBX-01 (proposed ADR-005) |
| D-07 | Project and scheme name, bundle ID, Apple Team, spec location | IYAL naming; specs stay at repo root |
| D-08 | Mac runner isolation | Dedicated macOS user with no signing identities |
| D-09 *(answer early)* | Public vs private repo; review model; fork-PR policy | Repo is public but the handoff says private. Visibility is the owner's call; settle it before any workflow is added. |
| D-10 *(time-sensitive)* | Licence | Owner's call; a public repo has no stated licence today |

### 7.4 Deferred decisions (with revisit trigger)
- **TD-009 SVG editing surface (P1):** after SPK-SVG-02.
- **TD-011 index/FTS:** M7 planning.
- **TD-014 Foundation Models (P1):** Mac-only spike before M5.
- **TD-018 PDF/DOCX export (P2):** M7.
- **Additional Mermaid diagram types (D-43):** after the flowchart subset ships (M3).
- **Localisation and Tamil UI (D-46):** before M8. Tamil *content* fixtures are included from M0.
- **VG-16 pbxproj/single-package layout and VG-17 module homes:** recommendations, revisited at M0-17 and M7.

## 8. Prioritised resolutions (what happens next)

1. **Product owner** answers Tier A (D-01…D-08) and D-09/D-10.
2. **Kaviya** produces the requirement catalogue (M0-14) once D-02 is approved. **Iniya** verifies the counts.
3. **Arul** implements the gate on `m0/quality-gate` under the D-03 bootstrap exception (M0-09). **Iniya** writes the gate self-tests independently (M0-09T). Vignesh and Yazhini review.
4. **The product owner** applies the D-04 agent controls and, after D-09, the ruleset and CODEOWNERS. Agents propose; the human applies.
5. **Wave 0 spikes** start in cloud: SPK-MD, SPK-AI-01, SPK-SVG-01 threat model, SPK-MMD-03 model, TUI fixture.
6. After D-05/06/07: **Aravind** runs SPK-TOOL-01 and creates the Xcode project (M0-17). **Arul** activates the hardened CI workflow, and the human makes `gate / decision` required (M0-10).
7. **Wave 2 spikes** → ADRs → reviewer sign-off → human acceptance → **Iniya runs M0-13** (E-01…E-22) → M0 exit packet (M0-21).

See `implementation/IMPLEMENTATION_TASK_PLAN.md` for the task graph, and `implementation/TECHNICAL_SPIKE_PLAN.md` and `implementation/QUALITY_GATE_DESIGN.md` for detail. Proposed ADRs: ADR-005 (distribution/sandbox), ADR-006 (save + journal), ADR-007 (byte-span source model), ADR-008 (gate + enforcement). All are **Proposed**.

## 9. Process and tooling observations

- **Agent Teams works, with limitations.** All seven named teammates were spawned with `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1`. However:
  - Teammate tool lists do not include `SendMessage`, so teammates could not message each other. Arul relayed all cross-team exchanges.
  - No shared task-list tools were available, so `project/TEAM_BOARD.md` is the task list.
  - Long final replies from read-only reviewers were truncated in delivery. Full text was recovered verbatim from the session transcripts.
- **Model frontmatter was missing.** The `.claude/agents/*.md` files did not contain the mandated `model:` lines. Arul added them (5 × sonnet, 2 × opus) and also passed models explicitly at spawn. This change is uncommitted, pending the gate decision.
- **Environment.** This session ran on the owner's local Mac, not in cloud. Only documentation was produced. `gh` is not installed, so GitHub settings (rulesets, required checks) could not be read or changed from this session.
