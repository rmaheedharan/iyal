# Implementation Task Plan — M0

**Owner:** Arul (team lead). Backlog proposal by Kaviya (M0-01 §7), adopted with the changes noted below.
**Date:** 2026-12-06
**Status:**
- M0-01 to M0-08 are complete as audit outputs; each is IN REVIEW (statuses in §1).
- All other tasks are **PROPOSED** and start only after the product owner answers the Tier A decisions (D-01…D-08) at this checkpoint.

**Environment key:**
- **C:** cloud/Linux
- **G:** GitHub-hosted macOS runner
- **M:** personal Mac. Needs a `project/MAC_RUNNER_QUEUE.md` entry and D-08 isolation first.

## 1. Work breakdown

The requirement IDs (FR-*, NFR-*, ISO-*) used here are the **proposed** register from M0-01 Appendix A. They are not yet approved (D-02).

| ID | Task | Owner | Contributors / reviewer | Requirement / AC / ENG IDs | Depends on | Done evidence | Env | Status |
|---|---|---|---|---|---|---|---|---|
| M0-01 | Product requirements and roadmap audit | Kaviya | — | all | — | `audit/M0-01-PRODUCT-AUDIT.md` | C | IN REVIEW |
| M0-02 | UX/HIG audit and missing-state inventory | Nila | Kaviya | AC-UX-*, AC-WORK-006, AC-DOC-010 | — | `audit/M0-02-UX-HIG-AUDIT.md` | C | IN REVIEW |
| M0-03 | Shell, editor and terminal UI spike plan | Aravind | Nila | AC-WORK-003, AC-DOC-001/005/009 | — | `audit/M0-03-…` | C | IN REVIEW |
| M0-04 | Core systems spike plan and data-integrity register | Karthik | Yazhini | AC-DOC-006/007/008, AC-WORK-008…015, AC-TERM-*, AC-AI-* | — | `audit/M0-04-…` | C | IN REVIEW |
| M0-05 | Independent architecture review | Vignesh | Yazhini (reconciled) | ENG-TEAM-003 | — | `audit/M0-05`, `M0-05b` | C | DONE (review delivered) |
| M0-06 | Independent security review | Yazhini | Vignesh (reconciled) | AC-SEC-*, AC-WORK-008…015 | — | `audit/M0-06`, `M0-06b` | C | DONE (review delivered) |
| M0-07 | Acceptance and traceability audit | Iniya | Kaviya | all AC/ENG | — | `audit/M0-07-…` | C | IN REVIEW |
| M0-08 | Consolidate readiness, spike plan, task plan, gate design, ADR proposals | Arul | all | — | M0-02…07 | This file; `IMPLEMENTATION_READINESS_REPORT.md`; `TECHNICAL_SPIKE_PLAN.md`; `QUALITY_GATE_DESIGN.md`; ADR-005…008 (Proposed) | C | REVIEW (owner checkpoint) |
| M0-08a | Module contract agreement C0–C18 | Karthik → Aravind | Vignesh | VG-10/11 | M0-03, M0-04 | `audit/M0-08a-…` signed by both | C | IN PROGRESS |
| M0-16 | Human decision pack D-01…D-47 | Kaviya | Nila (UX review) | — | M0-01…07 | `audit/M0-16-…`, `M0-16b` | C | REVIEW (owner) |
| M0-14 | Machine-readable requirement and AC catalogue (`spec/*.toml`) | Kaviya | Iniya | all; ENG-BOOT-003 | **D-02**, D-12, M0-07 | Validator passes with 0 orphans/duplicates; counts equal prose | C | PROPOSED |
| M0-09 | `scripts/quality-gate`, spec validator, report writer | **Arul** | Karthik (input); **reviewed by Vignesh** | ENG-BOOT-002/003/006/007/010 | **D-01, D-03, D-04**, M0-14 (spec mode) | ALLOW and BLOCK reports; every V-* code fails on its negative fixture | C | PROPOSED |
| M0-09T | Independent gate self-tests | **Iniya** | — | ENG-BOOT-002…004/006/007 | M0-09 | Tests in `Tests/Gate/` written without the implementer's help (VG-24/25) | C | PROPOSED |
| M0-17 | Xcode project and scheme; validate the hardened workflow on a throwaway branch | Aravind | Arul; Yazhini (workflow review) | ENG-BOOT-001, ENG-GHA-001…003/005…007 | **D-05, D-06, D-07**, SPK-TOOL-01 | Green run on exact SHA with xcresult; no secrets in the PR job | G | PROPOSED |
| M0-10 | Pre-commit hook installer; activate `quality.yml`; **human** configures ruleset, required `gate / decision` and CODEOWNERS | Arul (workflow/hook) + **human** (settings) | Iniya (demonstration); Yazhini | ENG-BOOT-004/005, ENG-GHA-004 | M0-09, M0-17, **D-09** | Local BLOCK/ALLOW demo; CI BLOCKED PR; ruleset JSON | C/G | PROPOSED |
| M0-18 | Fixture corpus: Markdown golden (incl. Tamil), Mermaid, hostile SVG, size ladder, deterministic TUI | Iniya | Karthik; Yazhini (hostile corpus) | AC-DOC-007, AC-SEC-001, AC-TERM-003, AC-NFR-002/003 | M0-07 | Versioned corpus with `fixtures.toml` hashes | C | PROPOSED |
| M0-19 | Hermetic workspace-cleanliness harness (snapshot incl. ignored files, xattrs, dotfiles; global excludes neutralized) | Karthik | Iniya; Yazhini | AC-WORK-008…015; YZ-01 | M0-09 | Harness fails on an injected marker file (E-13) | C/G | PROPOSED |
| M0-11a | SPK-TOOL-01 + SPK-SHELL-01 | Aravind | Nila, Iniya | TD-001/002/019 | D-05, D-07 | Spike report + ADR draft | G/M | PROPOSED |
| M0-11b | SPK-ED-01…03 (TD-003) | Aravind | Karthik (engine stub), Nila | AC-DOC-001/005/009, AC-NFR-001 | M0-11a, M0-08a, M0-18 | Scorecard, ADR draft | G/M | PROPOSED |
| M0-11c | SPK-MD-01…04 (TD-004) | Karthik | Iniya | AC-DOC-006/007/008, AC-IO-002 | M0-18 (can start on a seed corpus) | Invariant report INV-1…9 | C | PROPOSED (Wave 0) |
| M0-11d | SPK-MMD-01…03 + SPK-MMD-UI-01 (TD-006/007) | Karthik (model), Aravind (canvas) | Yazhini | AC-DIAG-001…007 | M0-18; D-18 (Mermaid dependency) | Compatibility profile, ADR draft | C/G | PROPOSED |
| M0-11e | SPK-SVG-01/02 (TD-008) | Karthik | **Yazhini co-owns corpus** | AC-SVG-001…005, AC-SEC-001 | M0-18 | Threat model, corpus report | C | PROPOSED (Wave 0) |
| M0-11f | SPK-TERM-01…03 + SPK-TERM-UI-01 (TD-010) | Karthik (PTY), Aravind (UI) | Yazhini | AC-TERM-001…015 | M0-18; D-18 (emulator) | Golden-grid results, ADR draft | G/M | PROPOSED |
| M0-11g | SPK-WS-01…06 + SPK-ISO-01/02 (TD-005, ADR-004) | Karthik | Yazhini, Vignesh | AC-WORK-006/007/008…015, AC-NFR-004 | M0-19; D-17 | Fault-injection report; ADR-006 evidence | G/M | PROPOSED |
| M0-11h | SPK-AI-01/02 (TD-013) | Karthik | Yazhini | AC-AI-001…013, AC-SEC-002/004 | D-20 (providers) for SPK-AI-02 only | Fixture results; no-fallback canary | C | PROPOSED (AI-01 in Wave 0) |
| M0-11i | SPK-SBX-01 (TD-015) | Aravind | Karthik, Yazhini | AC-TERM-001/009, AC-SEC-003 | D-06, D-07 (Team ID), D-08 | Trust-boundary table; ADR-005 evidence | M | PROPOSED |
| M0-15 | Normative definitions and Markdown/GitHub profile proposal | Kaviya | Karthik, Nila | AC-DOC-003/010 | M0-04 | Draft for owner approval | C | PROPOSED |
| M0-20 | Backlog crosswalk; M1 task backlog with file ownership | Kaviya | Arul, Aravind, Karthik | M1 AC scope | M0-08a, D-11, D-30 | M1 tasks with owners | C | PROPOSED |
| M0-12 | Independent review of M0 outputs | Vignesh + Yazhini | — | ENG-TEAM-003 | M0-09…11 | Two sign-offs | C | PROPOSED |
| M0-13 | Verify M0 exit (E-01…E-22) | Iniya | — | all ENG | M0-12 | M0 acceptance report | C/G | PROPOSED |
| M0-21 | M0 exit packet; human go/no-go | Arul | Kaviya | G1…G10 | M0-13 | Decision log entry | C | PROPOSED |
| M0-22 | Sweep stale names and versions | Kaviya | Arul | PM-10 | D-07 | Grep shows no stale refs | C | PROPOSED |

**Changes from Kaviya's proposal:**
- Added M0-08a (contracts), M0-11i (separated SBX from shell) and SPK-MMD-UI-01 under M0-11d.
- M0-09 test independence is made explicit (M0-09T, Iniya).
- M0-10 now names the human as the actor for GitHub settings.
- M0-19 is upgraded to YZ-01's hermetic harness.

## 2. Dependency graph

```
                         ┌──────────── Product owner: Tier A (D-01…D-08), D-09, D-10 ─────────────┐
                         │                                                                         │
     D-02 ─► M0-14 catalogue ─► M0-09 gate+validator ─► M0-09T (Iniya) ─┐                          │
     D-01,D-03,D-04 ───────────────────┘                               │                          │
                                                                       ▼                          │
D-05,D-06,D-07 ─► M0-11a SPK-TOOL-01 ─► M0-17 Xcode+workflow ─► M0-10 hook+CI+ruleset(human,D-09) │
                                │                                                                  │
                                ├─► M0-11a SPK-SHELL-01 ─┐                                         │
M0-03+M0-04 ─► M0-08a contracts ─┴─► M0-11b SPK-ED (TD-003) ─► ADR(TD-003) ─┐                      │
M0-07 ─► M0-18 fixtures ─► M0-11c MD ─► ADR-007 ─────────────────────────────┤                      │
                       ├─► M0-11d MMD(+UI) ─► ADR(TD-006/007) ───────────────┤                      │
                       ├─► M0-11e SVG ─► ADR(TD-008) ────────────────────────┤                      │
                       ├─► M0-11f TERM ─► ADR(TD-010) ───────────────────────┤                      │
M0-09 ─► M0-19 harness ─► M0-11g WS/ISO ─► ADR-006 ──────────────────────────┤                      │
                       M0-11h AI ─► ADR(TD-013) ─────────────────────────────┤                      │
D-06,D-08 ─► M0-11i SBX ─► ADR-005 ──────────────────────────────────────────┤                      │
                                                                             ▼                      │
                                  M0-12 reviews ─► M0-13 Iniya exit verification ─► M0-21 go/no-go ◄┘
```

**Critical path:** Tier A decisions → SPK-TOOL-01 → M0-17 → M0-10 (with the human ruleset) → M0-13 → M0-21.

**Wave 0** (cloud, can start right after D-01/D-03/D-04): M0-14, M0-18, M0-11c, M0-11e (threat model), M0-11h (AI-01) and the M0-11d model part.

## 3. Parallel-agent boundaries and file ownership

| Area | Single writer | Branch / worktree | Others may |
|---|---|---|---|
| `product/`, `spec/requirements.toml`, decision pack | Kaviya | `m0/catalogue` | Read; propose via Kaviya |
| `ux/`, `design-system/` | Nila | `m0/ux-specs` | Read |
| `spec/acceptance.toml`, `spec/tests.toml`, `Tests/Gate/`, `Tests/Fixtures/` | Iniya | `m0/fixtures`, `m0/gate-tests` | Read. Never edit expected values. |
| `acceptance/**` (prose criteria) | **Nobody** without human approval (D-02/D-13) | — | Propose only |
| `scripts/quality-gate*`, `tooling/spec/`, `.githooks/`, `.github/workflows/` | Arul | `m0/quality-gate` | Review. CODEOWNERS = human. |
| `*.xcodeproj`, `Apps/macOS/`, `SPK-TOOL/SHELL/ED/TERM-UI/SBX/MMD-UI` spike branches | Aravind | `spike/<id>`, `m0/xcode-project` | Read |
| `Packages/*` (core), `SPK-MD/WS/ISO/MMD/SVG/TERM/AI/GIT` spike branches | Karthik | `spike/<id>` | Read |
| `Packages/AppDomain` (shared contracts) | **Karthik writes; Aravind co-signs** each change (M0-08a) | `m0/contracts` | Serialized: one change at a time |
| `architecture/adrs/` | Arul (drafts); human (acceptance) | with the owning spike | Proposals via Arul |
| `project/*.md` | Arul | `main`, via PR | — |
| Review reports | Vignesh, Yazhini (read-only; Arul persists text) | — | — |

**Rules:**
- One implementation owner per task.
- Spike branches never merge into product modules.
- Shared contract changes are serialized through `m0/contracts`.
- Reviewers never edit what they review.
- Every merge to `main` passes `gate / decision`, once it exists, plus human code-owner review on protected paths.

## 4. Approval checkpoint

**Per the kickoff prompt §7, the team stops here.** No scaffolding, gate code or spike code starts until the owner:
1. answers D-01…D-08 (and ideally D-09 and D-10), and
2. approves the M0 scope in this plan, plus the toolchain and distribution assumptions in proposed ADR-005.
